import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../models/api_models.dart' show PlaylistModel;
import '../../../models/download_task.dart';
import '../../../models/quality_settings.dart';
import '../../../models/websocket_models.dart';
import '../../../services/api/connection_service.dart';
import '../../../services/cache/cache_manager.dart'
    show CacheManager, CacheUpdateEvent;
import '../../../services/download/download_helpers.dart';
import '../../../services/download/download_manager.dart';
import '../../../services/library/library_read_facade.dart';
import '../../../services/playlist_service.dart';
import '../../../services/quality/quality_settings_service.dart';
import 'downloads_state.dart';

class DownloadsController extends ChangeNotifier {
  DownloadsController({
    ConnectionService? connectionService,
    DownloadManager? downloadManager,
    CacheManager? cacheManager,
    QualitySettingsService? qualityService,
  })  : _connectionService = connectionService ?? ConnectionService(),
        _downloadManager = downloadManager ?? DownloadManager(),
        _cacheManager = cacheManager ?? CacheManager(),
        _qualityService = qualityService ?? QualitySettingsService();

  static const _flushInterval = Duration(milliseconds: 200);

  final ConnectionService _connectionService;
  final DownloadManager _downloadManager;
  final CacheManager _cacheManager;
  final QualitySettingsService _qualityService;

  DownloadsState _state = const DownloadsState();
  DownloadsState get state => _state;
  DownloadManager get downloadManager => _downloadManager;

  Set<String> _librarySongIds = {};
  Map<String, int> _albumSongCounts = {};
  Set<String> _playlistSongIds = {};
  int _libraryAlbumCount = 0;
  bool _hasLibraryReferenceData = false;
  bool _libraryReferenceDataIsPartial = false;
  String _lastQueueViewSignature = '';
  bool _disposed = false;

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _cacheStatsTimer;
  Timer? _countRefreshTimer;
  Timer? _flushTimer;

  final Map<String, ValueNotifier<DownloadProgress>> _taskNotifiers = {};
  final Map<String, ValueNotifier<AlbumProgressSnapshot>> _albumNotifiers = {};
  final ValueNotifier<OverallProgressSummary> _overallNotifier =
      ValueNotifier(OverallProgressSummary.empty);
  final Map<String, DownloadProgress> _latestProgress = {};
  final Map<String, String> _taskIdToAlbumKey = {};
  final Set<String> _dirtyTaskIds = {};
  final Set<String> _dirtyAlbumKeys = {};
  bool _overallDirty = false;

  late final Future<void> initializeFuture = _initialize();

  @visibleForTesting
  static Set<String> resolveLocalPlaylistSongIds(
    Iterable<PlaylistModel> playlists, {
    Set<String>? validSongIds,
  }) {
    final ids = {for (final p in playlists) ...p.songIds};
    if (validSongIds != null) ids.removeWhere((id) => !validSongIds.contains(id));
    return ids;
  }

  ValueListenable<OverallProgressSummary> get overallProgress => _overallNotifier;

  ValueListenable<DownloadProgress> taskProgressFor(DownloadTask task) =>
      _taskNotifiers.putIfAbsent(
        task.id,
        () => ValueNotifier(
          _latestProgress[task.id] ??
              DownloadProgress(
                taskId: task.id,
                progress: task.progress,
                bytesDownloaded: task.bytesDownloaded,
                totalBytes: task.totalBytes,
              ),
        ),
      );

  ValueListenable<AlbumProgressSnapshot> albumProgressFor(String key) =>
      _albumNotifiers.putIfAbsent(key, () => ValueNotifier(_albumSnapshot(key)));

  void _emit(DownloadsState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  Future<void> _initialize() async {
    await _downloadManager.initialize();
    await _cacheManager.initialize();
    await _qualityService.initialize();
    await _loadCacheStats();
    _state = _state.copyWith(
      effectiveDownloadQuality: _qualityService.settings.effectiveDownloadQuality,
      autoResumeInterruptedOnLaunch:
          _downloadManager.getAutoResumeInterruptedOnLaunch(),
      coolerDownloads: _downloadManager.getCoolerDownloads(),
      interruptedDownloadCount:
          _downloadManager.queue.where(isInterruptedDownloadTask).length,
    );

    _subscriptions.addAll([
      _qualityService.settingsStream.listen((settings) {
        final next = settings.effectiveDownloadQuality;
        if (_state.effectiveDownloadQuality != next) {
          _emit(_state.copyWith(effectiveDownloadQuality: next));
        }
      }),
      _cacheManager.cacheUpdateStream.listen((CacheUpdateEvent event) {
        if (!event.affectsSongCache) return;
        _cacheStatsTimer?.cancel();
        _cacheStatsTimer =
            Timer(const Duration(milliseconds: 250), _loadCacheStats);
      }),
      _downloadManager.progressStream.listen(_onProgressEvent),
      _downloadManager.queueStream.listen((queue) {
        final interrupted = queue.where(isInterruptedDownloadTask).length;
        if (_state.interruptedDownloadCount != interrupted) {
          _emit(_state.copyWith(interruptedDownloadCount: interrupted));
        }
        _scheduleCountRefresh(refreshLibrary: false);
      }),
      _connectionService.webSocketMessages.listen((WsMessage msg) {
        if (msg.type == WsMessageType.syncTokenAdvanced ||
            msg.type == WsMessageType.libraryUpdated) {
          _scheduleCountRefresh(refreshLibrary: true);
        }
      }),
    ]);

    final playlistService = PlaylistService();
    if (!playlistService.isLoaded) await playlistService.loadPlaylists();
    await _refreshLibraryReferenceData();
    _recomputeDownloadAllCounts();
  }

  void _scheduleCountRefresh({required bool refreshLibrary}) {
    _countRefreshTimer?.cancel();
    _countRefreshTimer = Timer(const Duration(milliseconds: 300), () async {
      if (refreshLibrary) await _refreshLibraryReferenceData();
      _recomputeDownloadAllCounts();
    });
  }

  void _onProgressEvent(DownloadProgress event) {
    _latestProgress[event.taskId] = event;
    _dirtyTaskIds.add(event.taskId);
    final albumKey = _taskIdToAlbumKey[event.taskId];
    if (albumKey != null) _dirtyAlbumKeys.add(albumKey);
    _overallDirty = true;
    if (!(_flushTimer?.isActive ?? false)) {
      _flushTimer = Timer(_flushInterval, _flushProgress);
    }
  }

  void _flushProgress() {
    _flushTimer = null;
    if (_disposed) return;
    for (final id in _dirtyTaskIds) {
      final p = _latestProgress[id];
      if (p != null) _taskNotifiers[id]?.value = p;
    }
    _dirtyTaskIds.clear();
    for (final key in _dirtyAlbumKeys) {
      _albumNotifiers[key]?.value = _albumSnapshot(key);
    }
    _dirtyAlbumKeys.clear();
    if (_overallDirty) {
      _recomputeOverallProgress();
      _overallDirty = false;
    }
  }

  AlbumGroup? _findAlbum(List<AlbumGroup> list, String key) {
    for (final album in list) {
      if (album.key == key) return album;
    }
    return null;
  }

  AlbumProgressSnapshot _sumBytes(Iterable<DownloadTask> songs) {
    var done = 0, total = 0;
    for (final s in songs) {
      final p = _latestProgress[s.id];
      done += p?.bytesDownloaded ?? s.bytesDownloaded;
      total += p?.totalBytes ?? s.totalBytes;
    }
    return (bytesDone: done, bytesTotal: total);
  }

  AlbumProgressSnapshot _albumSnapshot(String key) {
    final album = _findAlbum(_state.inProgressAlbums, key);
    return album == null ? emptyAlbumProgress : _sumBytes(album.songs);
  }

  void _recomputeOverallProgress() {
    final sessionIds = _downloadManager.sessionTaskIds;
    final hasActive = _state.inProgressAlbums.any((a) => a.hasRunningOrQueued);
    final bytes = _sumBytes(
      _state.inProgressAlbums
          .expand((a) => a.songs)
          .where((s) => sessionIds.contains(s.id)),
    );
    final counts = computeSessionDownloadCounts(
      queue: _downloadManager.queue,
      sessionTaskIds: sessionIds,
      expectedTaskCount: _downloadManager.sessionExpectedTaskCount,
    );
    _overallNotifier.value = OverallProgressSummary(
      totalSongs: counts.totalSongs,
      completedSongs: counts.completedSongs,
      inProgressSongs: counts.inProgressSongs,
      bytesDone: bytes.bytesDone,
      bytesTotal: bytes.bytesTotal,
      isPaused: counts.inProgressSongs > 0 && !hasActive,
    );
  }

  Future<void> _refreshLibraryReferenceData() async {
    final playlistService = PlaylistService();
    if (!_downloadManager.isInitialized) await _downloadManager.initialize();

    try {
      final library =
          await _connectionService.libraryReadFacade.getLibraryBundle();
      if (library.isPartialRead) {
        _libraryReferenceDataIsPartial = true;
        return;
      }
      await _reconcileDownloadsWithLibrary(library);
      playlistService.updateServerPlaylists(library.serverPlaylists);

      final songIds = {for (final s in library.songs) s.id};
      final albumCounts = <String, int>{};
      for (final s in library.songs) {
        if (s.albumId != null) {
          albumCounts[s.albumId!] = (albumCounts[s.albumId!] ?? 0) + 1;
        }
      }

      _librarySongIds = songIds;
      _albumSongCounts = albumCounts;
      _playlistSongIds = resolveLocalPlaylistSongIds(
        playlistService.playlists,
        validSongIds: songIds,
      );
      _libraryAlbumCount = library.albums.length;
      _hasLibraryReferenceData = true;
      _libraryReferenceDataIsPartial = false;
    } catch (_) {
      if (!_hasLibraryReferenceData) _libraryReferenceDataIsPartial = true;
    }
  }

  void _recomputeDownloadAllCounts() {
    final completed = _downloadManager.queue
        .where((t) => t.status == DownloadStatus.completed)
        .toList();
    final downloadedSongIds = {for (final t in completed) t.songId};

    final LibraryDownloadCounts nextCounts;
    if (!_hasLibraryReferenceData) {
      if (_libraryReferenceDataIsPartial) {
        final prev = _state.counts;
        nextCounts = (
          songs: prev.songs,
          albums: prev.albums,
          playlists: prev.playlists,
          isLoading: true,
        );
      } else {
        final albums = {
          for (final t in completed)
            if (t.albumId != null) t.albumId!,
        }.length;
        final playlist =
            resolveLocalPlaylistSongIds(PlaylistService().playlists)
                .where(downloadedSongIds.contains)
                .length;
        nextCounts = (
          songs: (downloaded: completed.length, total: completed.length),
          albums: (downloaded: albums, total: albums),
          playlists: (downloaded: playlist, total: playlist),
          isLoading: false,
        );
      }
    } else {
      final byAlbum = <String, Set<String>>{};
      for (final t in completed) {
        if (t.albumId != null) {
          byAlbum.putIfAbsent(t.albumId!, () => {}).add(t.songId);
        }
      }
      final albums = _albumSongCounts.entries
          .where((e) => e.value > 0 && (byAlbum[e.key]?.length ?? 0) >= e.value)
          .length;
      nextCounts = (
        songs: (
          downloaded: downloadedSongIds.where(_librarySongIds.contains).length,
          total: _librarySongIds.length,
        ),
        albums: (downloaded: albums, total: _libraryAlbumCount),
        playlists: (
          downloaded: downloadedSongIds.where(_playlistSongIds.contains).length,
          total: _playlistSongIds.length,
        ),
        isLoading: false,
      );
    }

    _emit(_state.copyWith(counts: nextCounts));
  }

  Future<bool> downloadAll(BulkDownloadKind kind) async {
    if (_connectionService.apiClient == null) return false;
    _emit(_state.copyWith(
      activeBulkDownloads: {..._state.activeBulkDownloads, kind},
    ));

    try {
      final playlistService = PlaylistService();
      if (kind == BulkDownloadKind.playlists && !playlistService.isLoaded) {
        await playlistService.loadPlaylists();
      }
      final library = await _authoritativeLibraryBundle();
      if (library == null) return false;

      if (kind == BulkDownloadKind.playlists) {
        playlistService.updateServerPlaylists(library.serverPlaylists);
      }
      await _downloadManager.enqueueDownloadJob(
        songIds: switch (kind) {
          BulkDownloadKind.songs => [for (final s in library.songs) s.id],
          BulkDownloadKind.playlists => resolveLocalPlaylistSongIds(
              playlistService.playlists,
              validSongIds: {for (final s in library.songs) s.id},
            ).toList(),
          BulkDownloadKind.albums => const [],
        },
        albumIds: kind == BulkDownloadKind.albums
            ? [for (final a in library.albums) a.id]
            : const [],
        downloadQuality: _qualityService.getDownloadQuality(),
        downloadOriginal: _qualityService.getDownloadOriginal(),
      );
      return true;
    } catch (e) {
      debugPrint('[DownloadsController] Download all ${kind.name} failed: $e');
      return false;
    } finally {
      _emit(_state.copyWith(
        activeBulkDownloads: {..._state.activeBulkDownloads}..remove(kind),
      ));
    }
  }

  Future<LibraryReadBundle?> _authoritativeLibraryBundle() async {
    try {
      await _connectionService.librarySyncEngine.syncNow();
      final library =
          await _connectionService.libraryReadFacade.getLibraryBundle();
      if (library.syncHealth?.hasSyncFailure == true || library.isPartialRead) {
        return null;
      }
      await _reconcileDownloadsWithLibrary(library);
      return library;
    } catch (e) {
      debugPrint('[DownloadsController] Library sync before download failed: $e');
      return null;
    }
  }

  Future<void> _reconcileDownloadsWithLibrary(LibraryReadBundle library) async {
    await _downloadManager.pruneOrphanedIncompleteDownloads(
      {for (final s in library.songs) s.id},
      isAuthoritativeLibrary: true,
    );
    await _downloadManager.relinkOrphanedCompletedDownloads(
      librarySongs: library.songs,
      libraryAlbums: library.albums,
    );
    await _downloadManager.migrateDownloadAlbumIds(
      librarySongs: library.songs,
      libraryAlbums: library.albums,
    );
    await _downloadManager.refreshDownloadAlbumMetadata(
      libraryAlbums: library.albums,
      librarySongs: library.songs,
    );
  }

  Future<void> _loadCacheStats() async {
    final sizeMB = await _cacheManager.getSongCacheSize() / (1024 * 1024);
    final songCount = await _cacheManager.getSongCacheCount();
    _emit(_state.copyWith(
      cache: (
        sizeMB: sizeMB,
        songCount: songCount,
        limitMB: _cacheManager.getCacheLimit(),
      ),
    ));
  }

  Map<K, List<DownloadTask>> _groupTasks<K>(
    Iterable<DownloadTask> tasks,
    K Function(DownloadTask) keyOf,
  ) {
    final grouped = <K, List<DownloadTask>>{};
    for (final t in tasks) {
      grouped.putIfAbsent(keyOf(t), () => []).add(t);
    }
    for (final songs in grouped.values) {
      songs.sort((a, b) => (a.trackNumber ?? 0).compareTo(b.trackNumber ?? 0));
    }
    return grouped;
  }

  void syncVisibleQueueState(List<DownloadTask> queue) {
    final signature =
        '${queue.length}#${queue.map((t) => '${t.id}:${t.status.index}').join('|')}';
    if (signature == _lastQueueViewSignature) return;

    final completed = <DownloadTask>[];
    final failed = <DownloadTask>[];
    final inProgress = <DownloadTask>[];
    for (final task in queue) {
      switch (task.status) {
        case DownloadStatus.downloading ||
            DownloadStatus.paused ||
            DownloadStatus.pending:
          inProgress.add(task);
        case DownloadStatus.completed:
          completed.add(task);
        case DownloadStatus.failed:
          failed.add(task);
        case DownloadStatus.cancelled:
          break;
      }
    }

    _downloadManager.seedDownloadSession(inProgress.map((t) => t.id));
    final inProgressAlbums =
        _buildAlbumGroups(inProgress, queue, sortByActivity: true);
    final failedAlbums =
        _buildAlbumGroups(failed, queue, sortByActivity: false);
    final completedGroups = [
      for (final e in _groupTasks(completed, (t) => t.albumId).entries)
        (albumId: e.key, songs: e.value),
    ]..sort((a, b) {
        if (a.albumId == null && b.albumId == null) return 0;
        if (a.albumId == null) return 1;
        if (b.albumId == null) return -1;
        return (a.songs.first.albumName ?? '')
            .compareTo(b.songs.first.albumName ?? '');
      });

    _taskIdToAlbumKey
      ..clear()
      ..addEntries([
        for (final album in inProgressAlbums)
          for (final song in album.songs) MapEntry(song.id, album.key),
      ]);

    _lastQueueViewSignature = signature;
    _state = _state.copyWith(
      inProgressAlbums: inProgressAlbums,
      failedAlbums: failedAlbums,
      completedGroups: completedGroups,
      interruptedDownloadCount: queue.where(isInterruptedDownloadTask).length,
    );

    final liveKeys = {for (final a in inProgressAlbums) a.key};
    _albumNotifiers.removeWhere((key, notifier) {
      if (liveKeys.contains(key)) return false;
      notifier.dispose();
      return true;
    });
    for (final album in inProgressAlbums) {
      _albumNotifiers[album.key]?.value = _albumSnapshot(album.key);
    }

    _overallDirty = true;
    _flushProgress();
  }

  List<AlbumGroup> _buildAlbumGroups(
    List<DownloadTask> tasks,
    List<DownloadTask> orderingSource, {
    required bool sortByActivity,
  }) {
    if (tasks.isEmpty) return const [];
    final orderHint = <String, int>{};
    for (var i = 0; i < orderingSource.length; i++) {
      orderHint.putIfAbsent(
        orderingSource[i].albumId ?? AlbumGroup.singlesKey,
        () => i,
      );
    }
    final byKey = _groupTasks(tasks, (t) => t.albumId ?? AlbumGroup.singlesKey);
    return [
      for (final MapEntry(:key, value: songs) in byKey.entries)
        AlbumGroup(
          albumId: songs.first.albumId,
          albumName: songs.first.albumName ?? 'Singles',
          albumArtist: songs.first.albumArtist ?? songs.first.artist,
          albumArt: songs.first.albumArt,
          songs: songs,
          orderHint: orderHint[key] ?? 0,
        ),
    ]..sort((a, b) {
        if (sortByActivity) {
          final diff = (a.downloadingCount > 0 ? 0 : 1) -
              (b.downloadingCount > 0 ? 0 : 1);
          if (diff != 0) return diff;
        }
        return a.orderHint.compareTo(b.orderHint);
      });
  }

  Future<void> redownload(DownloadTask task) => _downloadManager.downloadSong(
        songId: task.songId,
        title: task.title,
        artist: task.artist,
        genre: task.genre,
        albumId: task.albumId,
        albumName: task.albumName,
        albumArtist: task.albumArtist,
        albumArt: task.albumArt,
        downloadQuality: task.downloadQuality,
        downloadOriginal: task.downloadOriginal,
        duration: task.duration,
        trackNumber: task.trackNumber,
        totalBytes: task.totalBytes,
      );

  void retryAlbum(String? albumId) {
    final album =
        _findAlbum(_state.failedAlbums, albumId ?? AlbumGroup.singlesKey);
    if (album == null) return;
    for (final s in album.songs) {
      if (s.status == DownloadStatus.failed && s.canRetry()) {
        _downloadManager.retryDownload(s.id);
      }
    }
  }

  Future<void> clearCache() async {
    await _cacheManager.clearSongCache();
    await _loadCacheStats();
  }

  Future<void> setDownloadQuality(DownloadQuality quality) async {
    await _qualityService.setDownloadQualityOption(quality);
    _emit(_state.copyWith(effectiveDownloadQuality: quality));
  }

  Future<void> setAutoResumeInterruptedOnLaunch(bool enabled) async {
    await _downloadManager.setAutoResumeInterruptedOnLaunch(enabled);
    _emit(_state.copyWith(autoResumeInterruptedOnLaunch: enabled));
  }

  Future<void> setCoolerDownloads(bool enabled) async {
    await _downloadManager.setCoolerDownloads(enabled);
    _emit(_state.copyWith(coolerDownloads: enabled));
  }

  void setCacheLimitDuringDrag(int limitMB) => _emit(_state.copyWith(
        cache: (
          sizeMB: _state.cache.sizeMB,
          songCount: _state.cache.songCount,
          limitMB: limitMB,
        ),
      ));

  Future<void> commitCacheLimit(int limitMB) =>
      _cacheManager.setCacheLimit(limitMB);

  void toggleAlbumExpanded(String key) {
    final next = Set<String>.from(_state.expandedAlbums);
    if (!next.remove(key)) next.add(key);
    _emit(_state.copyWith(expandedAlbums: next));
  }

  @override
  void dispose() {
    _disposed = true;
    for (final t in [_flushTimer, _cacheStatsTimer, _countRefreshTimer]) {
      t?.cancel();
    }
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    for (final n in [..._taskNotifiers.values, ..._albumNotifiers.values]) {
      n.dispose();
    }
    _taskNotifiers.clear();
    _albumNotifiers.clear();
    _overallNotifier.dispose();
    super.dispose();
  }
}
