import 'dart:async';

import 'package:ariami_core/ariami_core.dart'
    show ListeningEvent, ListeningEventTracker, ListeningTrackInfo;
import 'package:flutter/widgets.dart';

import '../../database/stats_database.dart';
import '../../models/album_stats.dart';
import '../../models/api_models.dart';
import '../../models/artist_stats.dart';
import '../../models/song.dart';
import '../../models/song_stats.dart';
import '../music_discovery_cache.dart';
import '../song_id_remapping_service.dart';

class StreamingStatsService extends ChangeNotifier with WidgetsBindingObserver {
  static final StreamingStatsService _instance =
      StreamingStatsService._internal();
  factory StreamingStatsService() => _instance;
  StreamingStatsService._internal();

  static const _checkpointIntervalMs = 15000;
  static const _dbFlushInterval = Duration(seconds: 5);
  static final _invisibleChars = RegExp(
    '[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028\u2029\u2060\ufeff]',
  );

  late StatsDatabase _database;
  bool _isInitialized = false;
  Future<void>? _initializationFuture;

  final Map<String, SongStats> _statsCache = {};
  Map<String, SongStats>? _accountOverlay;
  int? _accountActiveDays;
  void Function(ListeningEvent event)? onListeningEvent;
  Song? _currentSong;

  ListeningEventTracker? _engineInstance;
  ListeningEventTracker get _engine => _engineInstance ??= ListeningEventTracker(
        onEvent: _onEngineEvent,
        checkpointMs: _checkpointIntervalMs,
        trustPlayingForwardJumps: true,
        detectRestarts: false,
        clientKind: 'mobile',
      );

  Timer? _dbFlushTimer;
  final Map<String, SongStats> _dirtyStats = {};
  bool _isFlushing = false;

  late StreamController<List<SongStats>> _topSongsStreamController;
  late StreamController<List<ArtistStats>> _topArtistsStreamController;
  late StreamController<List<AlbumStats>> _topAlbumsStreamController;

  Stream<List<SongStats>> get topSongsStream =>
      _topSongsStreamController.stream;
  Stream<List<ArtistStats>> get topArtistsStream =>
      _topArtistsStreamController.stream;
  Stream<List<AlbumStats>> get topAlbumsStream =>
      _topAlbumsStreamController.stream;

  Future<void> initialize() {
    if (_isInitialized) return Future<void>.value();
    if (_initializationFuture != null) return _initializationFuture!;

    final future = _initialize();
    _initializationFuture = future;
    return future.whenComplete(() {
      if (!_isInitialized && identical(_initializationFuture, future)) {
        _initializationFuture = null;
      }
    });
  }

  Future<void> _initialize() async {
    _topSongsStreamController = StreamController<List<SongStats>>.broadcast(
      onListen: () => scheduleMicrotask(_emitTopSongs),
    );
    _topArtistsStreamController = StreamController<List<ArtistStats>>.broadcast(
      onListen: () => scheduleMicrotask(_emitTopArtists),
    );
    _topAlbumsStreamController = StreamController<List<AlbumStats>>.broadcast(
      onListen: () => scheduleMicrotask(_emitTopAlbums),
    );

    _database = await StatsDatabase.create();
    await _loadCacheFromDatabase();
    WidgetsBinding.instance.addObserver(this);
    _emitTopSongs();
    _isInitialized = true;
  }

  Future<void> _loadCacheFromDatabase() async {
    _statsCache.clear();
    for (final stat in await _database.getAllStats()) {
      _statsCache[stat.songId] = stat;
    }
  }

  void onSongStarted(Song song, {bool isResume = false}) {
    if (!isResume) _engine.stop();
    _engine.onTrackChanged(ListeningTrackInfo(
      songId: song.id,
      title: song.title,
      artist: song.artist,
      albumId: song.albumId,
      album: song.album,
      albumArtist: song.albumArtist,
      durationMs: song.duration.inMilliseconds,
    ));
    _engine.onPlayingChanged(true);
    _currentSong = song;
    _scheduleDbFlush();
  }

  Future<void> onSongStopped({bool completedNaturally = false}) async {
    if (_currentSong == null) return;
    if (completedNaturally) _engine.onTrackCompleted();
    _engine.onPlayingChanged(false);
    _currentSong = null;
    await _flushPendingStats();
  }

  void updatePosition(Duration position) {
    if (_currentSong != null) _engine.onPositionTick(position.inMilliseconds);
  }

  void setPlaybackActive(bool isActive) {
    _engine.onPlayingChanged(isActive);
    if (!isActive) unawaited(_flushPendingStats());
  }

  void markPositionDiscontinuity() => _engine.onSeek();

  void _onEngineEvent(ListeningEvent event) {
    _applyEventToLocalStats(event);
    onListeningEvent?.call(event);
  }

  void _applyEventToLocalStats(ListeningEvent event) {
    final existing = _statsCache[event.songId] ??
        SongStats(
          songId: event.songId,
          playCount: 0,
          totalTime: Duration.zero,
          firstPlayed: DateTime.now(),
        );

    final updated = existing.copyWith(
      playCount: existing.playCount + event.plays,
      totalTime: Duration(
        seconds: existing.totalTime.inSeconds + event.listenedMs ~/ 1000,
      ),
      lastPlayed: DateTime.now(),
      songTitle: event.songTitle,
      songArtist: event.songArtist,
      albumId: event.albumId,
      album: event.album,
      albumArtist: event.albumArtist,
    );

    _statsCache[event.songId] = updated;
    _dirtyStats[event.songId] = updated;
    _scheduleDbFlush();
    _emitTopSongs();
  }

  void _scheduleDbFlush() {
    _dbFlushTimer?.cancel();
    _dbFlushTimer = Timer(_dbFlushInterval, () => unawaited(_flushPendingStats()));
  }

  Future<void> _flushPendingStats() async {
    if (_isFlushing) return;
    _isFlushing = true;
    _dbFlushTimer?.cancel();
    try {
      if (_dirtyStats.isNotEmpty) {
        await _database.saveAllStats(_dirtyStats.values.toList());
        _dirtyStats.clear();
      }
    } catch (e) {
      debugPrint('[StreamingStatsService] Error flushing stats: $e');
    } finally {
      _isFlushing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.inactive) {
      if (_currentSong != null) _engine.flush();
      unawaited(_flushPendingStats());
    }
  }

  List<SongStats> getAllStats() =>
      (_accountOverlay ?? _statsCache).values.where((s) => s.playCount > 0).toList();

  List<SongStats> getLocalDeviceStats() =>
      _statsCache.values.where((s) => s.playCount > 0).toList();

  bool get isShowingAccountStats => _accountOverlay != null;

  void setAccountStatsOverlay(List<SongStats>? stats, {int? activeDays}) {
    if (stats == null) {
      if (_accountOverlay == null) return;
      _accountOverlay = null;
      _accountActiveDays = null;
    } else {
      _accountOverlay = {for (final s in stats) s.songId: s};
      _accountActiveDays = activeDays;
    }
    _emitTopSongs();
  }

  List<SongStats> getTopSongs({int? limit}) {
    final all = getAllStats()
      ..sort((a, b) => b.playCount.compareTo(a.playCount));
    return limit == null ? all : all.take(limit).toList();
  }

  List<ArtistStats> getTopArtists({int? limit}) {
    final artistMap = <String, ArtistStats>{};
    final bestNamePlays = <String, int>{};

    for (final s in getAllStats()) {
      final rawName =
          (s.albumArtist ?? s.songArtist ?? 'Unknown Artist')
              .replaceAll(_invisibleChars, '')
              .trim();
      final key = _normalizeArtistKey(rawName);
      final existing = artistMap[key];

      if (existing == null) {
        bestNamePlays[key] = s.playCount;
        artistMap[key] = ArtistStats(
          artistName: rawName,
          playCount: s.playCount,
          totalTime: s.totalTime,
          firstPlayed: s.firstPlayed,
          lastPlayed: s.lastPlayed,
          randomAlbumId: s.albumId,
          randomSongId: s.albumId == null ? s.songId : null,
          uniqueSongsCount: 1,
        );
      } else {
        final keepName = s.playCount > (bestNamePlays[key] ?? 0)
            ? rawName
            : existing.artistName;
        if (s.playCount > (bestNamePlays[key] ?? 0)) {
          bestNamePlays[key] = s.playCount;
        }
        artistMap[key] = existing.copyWith(
          artistName: keepName,
          playCount: existing.playCount + s.playCount,
          totalTime: Duration(
            seconds: existing.totalTime.inSeconds + s.totalTime.inSeconds,
          ),
          lastPlayed: _laterDate(existing.lastPlayed, s.lastPlayed),
          firstPlayed: _earlierDate(existing.firstPlayed, s.firstPlayed),
          randomAlbumId: existing.randomAlbumId ?? s.albumId,
          randomSongId:
              existing.randomSongId ?? (s.albumId == null ? s.songId : null),
          uniqueSongsCount: existing.uniqueSongsCount + 1,
        );
      }
    }

    final list = artistMap.values.toList()
      ..sort((a, b) => b.totalTime.compareTo(a.totalTime));
    return limit == null ? list : list.take(limit).toList();
  }

  String _normalizeArtistKey(String name) => name
      .replaceAll(_invisibleChars, '')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[\u2010-\u2015\u2212]'), '-')
      .replaceAll(RegExp(r'\s+'), ' ');

  List<AlbumStats> getTopAlbums({int? limit}) {
    final albumMap = <String, AlbumStats>{};

    for (final s in getAllStats()) {
      final albumId = s.albumId;
      if (albumId == null || albumId.isEmpty) continue;
      final existing = albumMap[albumId];

      albumMap[albumId] = existing == null
          ? AlbumStats(
              albumId: albumId,
              albumName: s.album,
              albumArtist: s.albumArtist ?? s.songArtist,
              playCount: s.playCount,
              totalTime: s.totalTime,
              firstPlayed: s.firstPlayed,
              lastPlayed: s.lastPlayed,
              uniqueSongsCount: 1,
            )
          : existing.copyWith(
              albumArtist: existing.albumArtist ?? s.albumArtist ?? s.songArtist,
              playCount: existing.playCount + s.playCount,
              totalTime: Duration(
                seconds: existing.totalTime.inSeconds + s.totalTime.inSeconds,
              ),
              lastPlayed: _laterDate(existing.lastPlayed, s.lastPlayed),
              firstPlayed: _earlierDate(existing.firstPlayed, s.firstPlayed),
              uniqueSongsCount: existing.uniqueSongsCount + 1,
            );
    }

    final list = albumMap.values.toList()
      ..sort((a, b) => b.totalTime.compareTo(a.totalTime));
    return limit == null ? list : list.take(limit).toList();
  }

  DateTime? _laterDate(DateTime? a, DateTime? b) =>
      a == null ? b : (b == null || a.isAfter(b) ? a : b);

  DateTime? _earlierDate(DateTime? a, DateTime? b) =>
      a == null ? b : (b == null || a.isBefore(b) ? a : b);

  ({int totalSongsPlayed, Duration totalTimeStreamed}) getTotalStats() {
    final all = getAllStats();
    final total = all.fold(Duration.zero, (sum, s) => sum + s.totalTime);
    return (totalSongsPlayed: all.length, totalTimeStreamed: total);
  }

  ({Duration perCalendarDay, Duration perActiveDay, int activeDays})
      getAverageDailyTime() {
    const empty = (
      perCalendarDay: Duration.zero,
      perActiveDay: Duration.zero,
      activeDays: 0,
    );
    final all = getAllStats();
    if (all.isEmpty) return empty;

    DateTime? firstPlayed;
    DateTime? lastPlayed;
    var totalSeconds = 0;
    final uniqueDates = <String>{};

    for (final s in all) {
      totalSeconds += s.totalTime.inSeconds;
      firstPlayed = _earlierDate(firstPlayed, s.firstPlayed);
      if (s.lastPlayed != null) {
        lastPlayed = _laterDate(lastPlayed, s.lastPlayed);
        final d = s.lastPlayed!;
        uniqueDates.add('${d.year}-${d.month}-${d.day}');
      }
    }
    if (firstPlayed == null || lastPlayed == null) return empty;

    final days = lastPlayed.difference(firstPlayed).inDays + 1;
    final perCalendarDay = Duration(
      seconds: days > 0 ? (totalSeconds / days).round() : totalSeconds,
    );
    final activeDays = (_accountOverlay != null && (_accountActiveDays ?? 0) > 0)
        ? _accountActiveDays!
        : uniqueDates.length;
    final perActiveDay = activeDays > 0
        ? Duration(seconds: (totalSeconds / activeDays).round())
        : Duration.zero;

    return (
      perCalendarDay: perCalendarDay,
      perActiveDay: perActiveDay,
      activeDays: activeDays,
    );
  }

  Future<void> resetAllStats() async {
    _statsCache.clear();
    _dirtyStats.clear();
    await _database.resetAllStats();
    await MusicDiscoveryCache.clearAll();
    _emitTopSongs();
  }

  Future<int> remapStaleStatIdsFromLibrary(
    List<SongModel> librarySongs, {
    List<AlbumModel> libraryAlbums = const <AlbumModel>[],
  }) async {
    if (!_isInitialized || librarySongs.isEmpty || _statsCache.isEmpty) return 0;

    final original = _statsCache.values.toList();
    await _flushPendingStats();

    final remapped = SongIdRemappingService().remapStats(original, librarySongs);
    final repaired = _repairAlbumMetadata(
      remapped,
      librarySongs: librarySongs,
      libraryAlbums: libraryAlbums,
    );
    if (identical(remapped, original) && identical(repaired, remapped)) {
      return 0;
    }

    _statsCache
      ..clear()
      ..addEntries(repaired.map((s) => MapEntry(s.songId, s)));
    _dirtyStats.clear();
    await _database.resetAllStats();
    if (repaired.isNotEmpty) await _database.saveAllStats(repaired);
    _emitTopSongs();
    return original.length - repaired.length;
  }

  List<SongStats> _repairAlbumMetadata(
    List<SongStats> stats, {
    required List<SongModel> librarySongs,
    required List<AlbumModel> libraryAlbums,
  }) {
    if (libraryAlbums.isEmpty) return stats;
    final albumsById = {for (final a in libraryAlbums) a.id: a};
    final songAlbumIds = {
      for (final s in librarySongs)
        if (s.albumId != null) s.id: s.albumId!,
    };
    List<SongStats>? repaired;

    for (var i = 0; i < stats.length; i++) {
      final stat = stats[i];
      final albumId = stat.albumId ?? songAlbumIds[stat.songId];
      final album = albumId == null ? null : albumsById[albumId];
      if (album == null) continue;

      final next = stat.copyWith(
        albumId: albumId,
        album: stat.album?.trim().isNotEmpty == true ? stat.album : album.title,
        albumArtist: stat.albumArtist?.trim().isNotEmpty == true
            ? stat.albumArtist
            : album.artist,
      );
      if (next.albumId == stat.albumId &&
          next.album == stat.album &&
          next.albumArtist == stat.albumArtist) {
        continue;
      }
      repaired ??= List<SongStats>.from(stats);
      repaired[i] = next;
    }
    return repaired ?? stats;
  }

  Future<void> reloadFromDatabase() async {
    _dirtyStats.clear();
    await _loadCacheFromDatabase();
    _emitTopSongs();
  }

  SongStats? getSongStats(String songId) =>
      _accountOverlay?[songId] ?? _statsCache[songId];

  void _emitTopSongs() {
    if (_topSongsStreamController.isClosed) return;
    _topSongsStreamController.add(getTopSongs());
    _emitTopArtists();
    _emitTopAlbums();
    notifyListeners();
  }

  void _emitTopArtists() {
    if (!_topArtistsStreamController.isClosed) {
      _topArtistsStreamController.add(getTopArtists());
    }
  }

  void _emitTopAlbums() {
    if (!_topAlbumsStreamController.isClosed) {
      _topAlbumsStreamController.add(getTopAlbums());
    }
  }

  void refreshTopSongs() => _emitTopSongs();

  @visibleForTesting
  void resetForTests() {
    _dbFlushTimer?.cancel();
    _currentSong = null;
    _engineInstance = null;
    _dirtyStats.clear();
    _isFlushing = false;
    _statsCache.clear();
    _accountOverlay = null;
    onListeningEvent = null;
  }

  @visibleForTesting
  Future<void> flushForTests() => _flushPendingStats();

  @override
  void dispose() {
    _dbFlushTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _topSongsStreamController.close();
    _topArtistsStreamController.close();
    _topAlbumsStreamController.close();
    super.dispose();
  }
}
