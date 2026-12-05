import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ariami_core/models/lyrics_models.dart';
import '../../database/download_database.dart';
import '../../models/api_models.dart';
import '../../models/download_task.dart';
import '../../models/quality_settings.dart';
import '../api/api_client.dart';
import '../api/connection_service.dart';
import '../cache/cache_manager.dart';
import '../library/album_metadata_resolver.dart';
import '../library/library_repository.dart';
import '../quality/quality_settings_service.dart';
import 'download_helpers.dart';
import 'download_queue.dart';
import 'local_artwork_extractor.dart';
import 'native_download_service.dart';

part 'download_manager_initialization_impl.dart';
part 'download_manager_operations_impl.dart';
part 'download_manager_transfer_impl.dart';
part 'download_manager_maintenance_impl.dart';

const int coolerModeMaxConcurrentDownloads = 2;
const Duration coolerModeSlotRefillRest = Duration(milliseconds: 1500);

class DownloadManager {
  static final DownloadManager _instance = DownloadManager._internal();
  factory DownloadManager() => _instance;
  DownloadManager._internal();

  late DownloadDatabase _database;
  late Dio _dio;

  final _queue = DownloadQueue();
  final Map<String, CancelToken> _activeDownloads = {};
  final Set<String> _slotHolders = <String>{};
  final Set<String> _downloadedLyricsIds = <String>{};
  final _progressController = StreamController<DownloadProgress>.broadcast();
  final _queueController = StreamController<List<DownloadTask>>.broadcast();
  final _retryRandom = math.Random();
  final Map<String, String> _persistedTaskSignatures = {};
  final _qualityService = QualitySettingsService();
  final _nativeDownloadService = NativeDownloadService();

  int _maxConcurrentDownloads = 10;
  List<DownloadTask>? _pendingPersistenceSnapshot;
  bool _persistenceInFlight = false;
  Completer<void>? _persistenceIdleCompleter;
  List<DownloadTask>? _scopedQueueCache;
  String? _scopedQueueCacheServerId;
  String? _scopedQueueCacheUserId;
  StreamSubscription<bool>? _connectionStateSubscription;

  bool _initialized = false;
  Future<void>? _initFuture;
  String? _downloadPath;
  bool _isAppInForeground = true;
  bool _coolerDownloadsEnabled = false;
  Future<void> _artworkWorkTail = Future.value();
  Future<void> _lyricsSyncTail = Future.value();
  Future<void>? _startupWork;

  final Set<String> sessionTaskIds = <String>{};
  int? sessionExpectedTaskCount;

  String get _preferredDownloadFormat =>
      Platform.isIOS || Platform.isMacOS ? 'm4a' : 'opus';

  Stream<DownloadProgress> get progressStream => _progressController.stream;
  Stream<List<DownloadTask>> get queueStream => _queueController.stream;
  List<DownloadTask> get queue => _getScopedQueue();
  int get activeDownloadCount => _slotHolders.length;
  bool get isInitialized => _initialized;

  bool get hasActiveOrPendingDownloads =>
      _initialized &&
      _getScopedQueue().any((t) =>
          t.status == DownloadStatus.downloading ||
          t.status == DownloadStatus.pending);

  void refreshScopedQueueBroadcast() {
    if (!_initialized) return;
    _invalidateScopedQueueCache();
    _queueController.add(_getScopedQueue());
  }

  void beginDownloadSession({required int expectedTaskCount}) {
    sessionTaskIds.clear();
    sessionExpectedTaskCount = expectedTaskCount < 0 ? 0 : expectedTaskCount;
  }

  void clearDownloadSession() {
    sessionTaskIds.clear();
    sessionExpectedTaskCount = null;
  }

  void seedDownloadSession(Iterable<String> taskIds) {
    if (sessionTaskIds.isNotEmpty) return;
    sessionTaskIds.addAll(taskIds);
    sessionExpectedTaskCount = sessionTaskIds.length;
  }

  Future<void> initialize() => _initFuture ??= _initializeImpl();

  void setMaxConcurrentDownloads(int maxConcurrent) {
    final clamped = math.max(1, maxConcurrent);
    if (_maxConcurrentDownloads == clamped) return;
    _maxConcurrentDownloads = clamped;
    if (_initialized) _fillDownloadSlots();
  }

  void setAppInForeground(bool isForeground) {
    if (_isAppInForeground == isForeground) return;
    _isAppInForeground = isForeground;
    if (isForeground && _initialized) _fillDownloadSlots();
  }

  Future<int> enqueueDownloadJob({
    List<String> songIds = const <String>[],
    List<String> albumIds = const <String>[],
    List<String> playlistIds = const <String>[],
    StreamingQuality? downloadQuality,
    bool? downloadOriginal,
  }) async {
    final ctx = await _prepareDownload(downloadQuality, downloadOriginal);
    if (ctx == null) return 0;

    final normSongs = _normalizeIds(songIds);
    final normAlbums = _normalizeIds(albumIds);
    final normPlaylists = _normalizeIds(playlistIds);
    if (normSongs.isEmpty && normAlbums.isEmpty && normPlaylists.isEmpty) {
      return 0;
    }

    var localSongsById = const <String, SongModel>{};
    try {
      localSongsById = {
        for (final s in await ConnectionService().libraryReadFacade.getSongs())
          s.id: s,
      };
    } catch (_) {}

    final createResponse = await ctx.apiClient.createV2DownloadJob(
      DownloadJobCreateRequest(
        songIds: normSongs,
        albumIds: normAlbums,
        playlistIds: normPlaylists,
        quality:
            (ctx.original ? StreamingQuality.high : ctx.quality).toApiParam(),
        downloadOriginal: ctx.original,
      ),
    );
    beginDownloadSession(expectedTaskCount: createResponse.itemCount);

    final jobQuality = StreamingQuality.fromString(createResponse.quality);
    String? cursor;
    var hasMore = true;
    var queuedCount = 0;

    while (hasMore) {
      final page = await ctx.apiClient.getV2DownloadJobItems(
        createResponse.jobId,
        cursor: cursor,
        limit: 100,
      );
      final batch = <DownloadTask>[];
      final existingTasks = <DownloadTask>[];

      for (final item in page.items) {
        if (item.status.toLowerCase() != 'pending') continue;
        final taskId = 'song_${item.songId}';
        sessionTaskIds.add(taskId);
        var existing = _getScopedTask(taskId);
        if (existing != null) {
          final genre = localSongsById[item.songId]?.genre;
          if (genre != null && genre != existing.genre) {
            final replacement = _copyTask(existing, genre: genre);
            if (_queue.replaceTask(existing.id, replacement)) {
              existing = replacement;
            }
          }
          existingTasks.add(existing);
          continue;
        }
        batch.add(_createPendingTask(
          apiClient: ctx.apiClient,
          songId: item.songId,
          title: _resolveDownloadTitle(item),
          artist: _resolveDownloadArtist(item),
          genre: localSongsById[item.songId]?.genre,
          albumId: item.albumId,
          albumName: item.albumName,
          albumArtist: item.albumArtist,
          albumArt: item.albumId != null
              ? '${ctx.apiClient.baseUrl}/artwork/${item.albumId}'
              : '',
          downloadQuality: jobQuality,
          downloadOriginal: createResponse.downloadOriginal,
          duration: item.durationSeconds,
          trackNumber: item.trackNumber,
          totalBytes: item.fileSizeBytes ?? 0,
        ));
      }

      final requeued = await _requeueExistingTasksForDownload(existingTasks);
      if (batch.isNotEmpty) {
        sessionTaskIds.addAll(batch.map((t) => t.id));
        _queue.enqueueBatch(batch);
      }
      queuedCount += batch.length + requeued;
      if (batch.isNotEmpty || requeued > 0) _fillDownloadSlots();

      hasMore = page.pageInfo.hasMore;
      cursor = page.pageInfo.nextCursor;
      if (hasMore && (cursor == null || cursor.isEmpty)) break;
    }

    sessionExpectedTaskCount = sessionTaskIds.length;
    _fillDownloadSlots();
    try {
      await ctx.apiClient.cancelV2DownloadJob(createResponse.jobId);
    } catch (e) {
      debugPrint('[DownloadManager] Failed to cancel download job: $e');
    }
    return queuedCount;
  }

  Future<void> downloadSong({
    required String songId,
    required String title,
    required String artist,
    String? genre,
    String? albumId,
    String? albumName,
    String? albumArtist,
    required String albumArt,
    StreamingQuality? downloadQuality,
    bool? downloadOriginal,
    int duration = 0,
    int? trackNumber,
    required int totalBytes,
  }) async {
    final ctx = await _prepareDownload(downloadQuality, downloadOriginal);
    if (ctx == null) return;

    final resolvedAlbum = await AlbumMetadataResolver().resolve(albumId);
    if (albumName?.trim().isEmpty ?? true) albumName = resolvedAlbum?.title;
    if (albumArtist?.trim().isEmpty ?? true) {
      albumArtist = resolvedAlbum?.artist;
    }

    var existing = _getScopedTask('song_$songId');
    if (existing != null) {
      final albumMissing = resolvedAlbum != null &&
          ((existing.albumName?.trim().isEmpty ?? true) ||
              (existing.albumArtist?.trim().isEmpty ?? true));
      if (albumMissing || (genre != null && genre != existing.genre)) {
        final replacement = _copyTask(
          existing,
          albumName: resolvedAlbum?.title,
          albumArtist: resolvedAlbum?.artist,
          albumArt: resolvedAlbum?.coverArt,
          genre: genre,
        );
        if (_queue.replaceTask(existing.id, replacement)) existing = replacement;
      }
      if (await _requeueExistingTasksForDownload([existing]) > 0) {
        _fillDownloadSlots();
      }
      return;
    }

    final task = _createPendingTask(
      apiClient: ctx.apiClient,
      songId: songId,
      title: title,
      artist: artist,
      genre: genre,
      albumId: albumId,
      albumName: albumName,
      albumArtist: albumArtist,
      albumArt: albumArt,
      downloadQuality: ctx.quality,
      downloadOriginal: ctx.original,
      duration: duration,
      trackNumber: trackNumber,
      totalBytes: totalBytes,
    );
    sessionTaskIds.add(task.id);
    _queue.enqueue(task);
    _fillDownloadSlots();
  }

  Future<void> downloadAlbum({
    required List<Map<String, dynamic>> songs,
    String? albumId,
    String? albumName,
    String? albumArtist,
    StreamingQuality? downloadQuality,
    bool? downloadOriginal,
  }) async {
    final ctx = await _prepareDownload(downloadQuality, downloadOriginal);
    if (ctx == null) return;

    final newTasks = <DownloadTask>[];
    final existingTasks = <DownloadTask>[];
    for (final song in songs) {
      final songId = song['id'] as String;
      final existing = _getScopedTask('song_$songId');
      if (existing != null) {
        existingTasks.add(existing);
        continue;
      }
      newTasks.add(_createPendingTask(
        apiClient: ctx.apiClient,
        songId: songId,
        title: song['title'] as String,
        artist: song['artist'] as String,
        genre: song['genre'] as String?,
        albumId: albumId ?? song['albumId'] as String?,
        albumName: albumName ?? song['albumName'] as String?,
        albumArtist: albumArtist ?? song['albumArtist'] as String?,
        albumArt: song['albumArt'] as String,
        downloadQuality: ctx.quality,
        downloadOriginal: ctx.original,
        duration: song['duration'] as int? ?? 0,
        trackNumber: song['trackNumber'] as int?,
        totalBytes: song['fileSize'] as int,
      ));
    }

    final requeued = await _requeueExistingTasksForDownload(existingTasks);
    if (newTasks.isNotEmpty) {
      sessionTaskIds.addAll(newTasks.map((t) => t.id));
      _queue.enqueueBatch(newTasks);
    }
    if (newTasks.isNotEmpty || requeued > 0) _fillDownloadSlots();
  }

  void pauseDownload(String taskId) => _pauseDownloadImpl(taskId);
  Future<void> resumeDownload(String taskId) => _resumeDownloadImpl(taskId);
  Future<void> retryDownload(String taskId) => _retryDownloadImpl(taskId);
  void cancelDownload(String taskId) => _cancelDownloadImpl(taskId);

  Future<int> resumeInterruptedDownloads() async {
    await _ensureInitialized();
    return _resumeInterruptedDownloadsWhere(isInterruptedDownloadTask);
  }

  Future<int> resumeLifecycleInterruptedDownloads() async {
    await _ensureInitialized();
    return _resumeInterruptedDownloadsWhere(
      (t) =>
          t.status == DownloadStatus.paused &&
          t.errorMessage == lifecycleDownloadPauseMessage,
    );
  }

  Future<int> cancelInterruptedDownloads() async {
    await _ensureInitialized();
    final tasks = _getScopedQueue().where(isInterruptedDownloadTask).toList();
    await _cancelTasks(tasks);
    return tasks.length;
  }

  int getInterruptedDownloadCount() =>
      _getScopedQueue().where(isInterruptedDownloadTask).length;

  Future<int> continueDownloadsInBackground() =>
      _continueDownloadsInBackgroundImpl();

  Future<void> pauseDownloadsForAppClosure() =>
      _pauseAndFlushFor(appClosedDownloadPauseMessage);

  Future<void> pauseDownloadsForLifecycleInterruption() =>
      _pauseAndFlushFor(lifecycleDownloadPauseMessage);

  Future<void> _pauseAndFlushFor(String reason) async {
    if (!_initialized) return;
    _pauseScopedDownloadsForInterruption(reasonMessage: reason);
    await _waitForQueuePersistence();
  }

  Future<bool> isSongDownloaded(String songId) async {
    await _ensureInitialized();
    return _getScopedTask('song_$songId')?.status == DownloadStatus.completed;
  }

  String? getDownloadedSongPath(String songId) {
    final task = _getScopedTask('song_$songId');
    return task?.status == DownloadStatus.completed
        ? _getSongFilePath(songId, fileExtension: task!.downloadFileExtension)
        : null;
  }

  String? getAnyDownloadedSongPathForAlbum(String albumId) {
    final normalized = albumId.trim();
    if (normalized.isEmpty) return null;
    for (final task in _getScopedQueue()) {
      if (task.status == DownloadStatus.completed &&
          task.albumId == normalized) {
        return _getSongFilePath(
          task.songId,
          fileExtension: task.downloadFileExtension,
        );
      }
    }
    return null;
  }

  bool hasDownloadedLyrics(String songId) =>
      _downloadedLyricsIds.contains(songId);

  Future<SongLyrics?> getDownloadedLyrics(String songId) =>
      _getDownloadedLyricsImpl(songId);

  Future<int> syncDownloadedLyrics({bool refreshAll = false}) {
    final run = _lyricsSyncTail
        .then((_) => _syncDownloadedLyricsImpl(refreshAll: refreshAll))
        .catchError((Object e) {
      debugPrint('[DownloadManager] Lyrics sync failed: $e');
      return 0;
    });
    _lyricsSyncTail = run;
    return run;
  }

  double getTotalDownloadedSizeMB() {
    var totalBytes = 0;
    for (final task in _getScopedQueue()) {
      if (task.status == DownloadStatus.completed) {
        totalBytes += task.bytesDownloaded;
      }
    }
    return totalBytes / (1024 * 1024);
  }

  int getCompletedDownloadCount() => _getScopedQueue()
      .where((t) => t.status == DownloadStatus.completed)
      .length;

  QueueStats getQueueStats() => _buildQueueStats(_getScopedQueue());

  Future<int> pruneOrphanedDownloads(Set<String> validSongIds) async {
    await _ensureInitialized();
    final tasks = _getScopedQueue()
        .where((t) => !validSongIds.contains(t.songId))
        .toList();
    await _cancelTasks(tasks);
    return tasks.length;
  }

  Future<int> pruneOrphanedIncompleteDownloads(
    Set<String> validSongIds, {
    required bool isAuthoritativeLibrary,
  }) async {
    if (!isAuthoritativeLibrary) return 0;
    await _ensureInitialized();
    final tasks = _getScopedQueue()
        .where((t) =>
            t.status != DownloadStatus.completed &&
            !validSongIds.contains(t.songId))
        .toList();
    await _cancelTasks(tasks);
    return tasks.length;
  }

  Future<int> relinkOrphanedCompletedDownloads({
    required List<SongModel> librarySongs,
    required List<AlbumModel> libraryAlbums,
  }) =>
      _relinkOrphanedCompletedDownloadsImpl(
        librarySongs: librarySongs,
        libraryAlbums: libraryAlbums,
      );

  Future<Map<String, String>> migrateDownloadAlbumIds({
    required List<SongModel> librarySongs,
    required List<AlbumModel> libraryAlbums,
  }) =>
      _migrateDownloadAlbumIdsImpl(
        librarySongs: librarySongs,
        libraryAlbums: libraryAlbums,
      );

  Future<int> refreshDownloadAlbumMetadata({
    required List<AlbumModel> libraryAlbums,
    List<SongModel> librarySongs = const <SongModel>[],
  }) =>
      _refreshDownloadAlbumMetadataImpl(
        libraryAlbums: libraryAlbums,
        librarySongs: librarySongs,
      );

  Future<void> clearAllDownloads() => _clearAllDownloadsImpl();

  Future<void> deleteAlbumDownloads(String? albumId) async {
    await _ensureInitialized();
    final tasks =
        _getScopedQueue().where((t) => t.albumId == albumId).toList();
    await _cancelTasks(tasks, deleteFiles: true);
  }

  Future<void> deleteSongDownloads(Iterable<String> songIds) async {
    await _ensureInitialized();
    final ids = songIds.toSet();
    final tasks =
        _getScopedQueue().where((t) => ids.contains(t.songId)).toList();
    await _cancelTasks(tasks, deleteFiles: true);
  }

  bool getWifiOnly() => _database.getWifiOnly();
  bool getAutoDownloadFavorites() => _database.getAutoDownloadFavorites();
  int? getStorageLimit() => _database.getStorageLimit();
  bool getAutoResumeInterruptedOnLaunch() =>
      _database.getAutoResumeInterruptedOnLaunch();
  bool getCoolerDownloads() => _coolerDownloadsEnabled;

  Future<void> setWifiOnly(bool wifiOnly) => _database.setWifiOnly(wifiOnly);
  Future<void> setAutoDownloadFavorites(bool auto) =>
      _database.setAutoDownloadFavorites(auto);
  Future<void> setStorageLimit(int? limitMB) =>
      _database.setStorageLimit(limitMB);
  Future<void> setAutoResumeInterruptedOnLaunch(bool enabled) =>
      _database.setAutoResumeInterruptedOnLaunch(enabled);

  Future<void> setCoolerDownloads(bool enabled) async {
    if (_coolerDownloadsEnabled == enabled) return;
    _coolerDownloadsEnabled = enabled;
    await _database.setCoolerDownloads(enabled);
    if (_initialized && !enabled) _fillDownloadSlots();
  }

  @visibleForTesting
  Future<void> settleBackgroundWork() async {
    await _startupWork;
    await _artworkWorkTail;
    await _waitForQueuePersistence();
  }

  @visibleForTesting
  void enqueueTasksForTesting(List<DownloadTask> tasks) =>
      _queue.enqueueBatch(tasks);

  @visibleForTesting
  Future<int> cleanupStaleDownloadFiles() => _cleanupStaleDownloadFiles();

  @visibleForTesting
  Future<bool> recoverCompletedFinalFile(DownloadTask task) =>
      _recoverCompletedFinalFile(task);

  @visibleForTesting
  Future<void> persistCompletedTaskDurablyForTest(DownloadTask task) =>
      _persistCompletedTaskDurably(task);

  @visibleForTesting
  Future<bool> cacheDownloadedArtwork(DownloadTask task) =>
      _cacheArtworkForDownloadedSong(
        songId: task.songId,
        albumId: task.albumId,
        artworkUrl: task.albumArt,
        downloadOriginal: task.downloadOriginal,
        fileExtension: task.downloadFileExtension,
      );

  void dispose() {
    _connectionStateSubscription?.cancel();
    _progressController.close();
    _queueController.close();
    _queue.dispose();
  }
}

class DownloadProgress {
  final String taskId;
  final double progress;
  final int bytesDownloaded;
  final int totalBytes;

  DownloadProgress({
    required this.taskId,
    required this.progress,
    required this.bytesDownloaded,
    required this.totalBytes,
  });

  int get percentage => (progress * 100).toInt();
}
