import 'package:ariami_core/ariami_core.dart'
    show
        ListeningAlbumRollup,
        ListeningArtistRollup,
        ListeningPeriodStats,
        ListeningSongRollup,
        StatsRange;

import '../../models/album_stats.dart';
import '../../models/artist_stats.dart';
import '../../models/song_stats.dart';

export 'package:ariami_core/ariami_core.dart' show StatsRange, StatsRangeKind;

typedef DayStatsFetch = Future<Map<String, dynamic>> Function(
  String date,
  int limit,
);
typedef PeriodStatsFetch = Future<Map<String, dynamic>> Function(
  String from,
  String to,
  int limit,
);
typedef ArtistsFetch = Future<Map<String, dynamic>> Function(int limit);
typedef PeriodStatsCacheRead = Future<Map<String, dynamic>?> Function(
  String from,
  String to,
);
typedef PeriodStatsCacheWrite = Future<void> Function(
  String from,
  String to,
  Map<String, dynamic> stats,
);

class PeriodStatsLoader {
  PeriodStatsLoader({
    required this.fetchDay,
    required this.fetchPeriod,
    required this.fetchArtists,
    this.readCached,
    this.writeCached,
  });

  final DayStatsFetch fetchDay;
  final PeriodStatsFetch fetchPeriod;
  final ArtistsFetch fetchArtists;
  final PeriodStatsCacheRead? readCached;
  final PeriodStatsCacheWrite? writeCached;

  Future<ListeningPeriodStats?> load(
    StatsRange range, {
    DateTime? now,
    int limit = 0,
  }) async {
    final bounds = range.bounds(now: now);
    if (bounds == null) return null;
    final today = StatsRange.formatLocalDay(now ?? DateTime.now());
    final queryTo =
        bounds.from.compareTo(today) <= 0 && bounds.to.compareTo(today) > 0
            ? today
            : bounds.to;

    try {
      final json = await _fetchWithZeroFallback(
        (n) => range.isSingleDay
            ? fetchDay(bounds.from, n)
            : fetchPeriod(bounds.from, queryTo, n),
        limit: limit,
        fallbackLimit: 50,
      );
      final stats = _parse(json);
      try {
        await writeCached?.call(bounds.from, bounds.to, stats.toJson());
      } catch (_) {}
      return stats;
    } catch (_) {
      return loadCached(range, now: now);
    }
  }

  Future<ListeningPeriodStats?> loadCached(
    StatsRange range, {
    DateTime? now,
  }) async {
    final bounds = range.bounds(now: now);
    if (bounds == null) return null;
    try {
      final json = await readCached?.call(bounds.from, bounds.to);
      return json == null ? null : _parse(json);
    } catch (_) {
      return null;
    }
  }

  Future<List<ListeningArtistRollup>?> loadAllTimeArtists({
    int limit = 0,
  }) async {
    try {
      final json = await _fetchWithZeroFallback(
        fetchArtists,
        limit: limit,
        fallbackLimit: 200,
      );
      return (json['artists'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ListeningArtistRollup.fromJson)
          .where((r) => r.artistKey.isNotEmpty)
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _fetchWithZeroFallback(
    Future<Map<String, dynamic>> Function(int limit) fetch, {
    required int limit,
    required int fallbackLimit,
  }) async {
    try {
      return await fetch(limit);
    } catch (_) {
      if (limit != 0) rethrow;
      return fetch(fallbackLimit);
    }
  }

  ListeningPeriodStats _parse(Map<String, dynamic> json) {
    final s = ListeningPeriodStats.fromJson(json);
    return ListeningPeriodStats(
      fromDay: s.fromDay,
      toDay: s.toDay,
      totalPlays: s.totalPlays,
      totalListenedMs: s.totalListenedMs,
      songs: s.songs.where((r) => r.playCount > 0).toList(),
      artists: s.artists.where((r) => r.playCount > 0).toList(),
      albums: s.albums.where((r) => r.playCount > 0).toList(),
      days: s.days,
    );
  }
}

DateTime? _msToDateTime(int? ms) =>
    ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);

List<SongStats> songStatsFromRollups(Iterable<ListeningSongRollup> rollups) => [
      for (final r in rollups)
        if (r.playCount > 0)
          SongStats(
            songId: r.songId,
            playCount: r.playCount,
            totalTime: Duration(milliseconds: r.listenedMs),
            firstPlayed: _msToDateTime(r.firstPlayedMs),
            lastPlayed: _msToDateTime(r.lastPlayedMs),
            songTitle: r.songTitle,
            songArtist: r.songArtist,
            albumId: r.albumId,
            album: r.album,
            albumArtist: r.albumArtist,
          ),
    ];

List<ArtistStats> artistStatsFromCredited(
  Iterable<ListeningArtistRollup> artists,
  Iterable<SongStats> songs,
) {
  final songList = songs.toList();
  final haystacks = List<String>.generate(
    songList.length,
    (i) => '${songList[i].songArtist ?? ''}\n${songList[i].albumArtist ?? ''}'
        .toLowerCase(),
    growable: false,
  );

  final result = <ArtistStats>[];
  for (final r in artists) {
    if (r.playCount <= 0) continue;
    final display = r.artistDisplay ?? r.artistKey;
    final needle = display.toLowerCase();
    String? artworkAlbumId;
    String? artworkSongId;
    var matchedSongs = 0;

    for (var i = 0; i < songList.length; i++) {
      if (!haystacks[i].contains(needle)) continue;
      final song = songList[i];
      matchedSongs++;
      artworkAlbumId ??= song.albumId;
      if (song.albumId == null || song.albumId!.isEmpty) {
        artworkSongId ??= song.songId;
      }
    }

    result.add(ArtistStats(
      artistName: display,
      playCount: r.playCount,
      totalTime: Duration(milliseconds: r.listenedMs),
      firstPlayed: _msToDateTime(r.firstPlayedMs),
      lastPlayed: _msToDateTime(r.lastPlayedMs),
      randomAlbumId: artworkAlbumId,
      randomSongId: artworkSongId,
      uniqueSongsCount: matchedSongs,
    ));
  }
  return result;
}

List<AlbumStats> albumStatsFromRollups(
  Iterable<ListeningAlbumRollup> rollups,
) =>
    [
      for (final r in rollups)
        if (r.playCount > 0)
          AlbumStats(
            albumId: r.albumId ?? '',
            albumName: r.album,
            albumArtist: r.albumArtist,
            playCount: r.playCount,
            totalTime: Duration(milliseconds: r.listenedMs),
            firstPlayed: _msToDateTime(r.firstPlayedMs),
            lastPlayed: _msToDateTime(r.lastPlayedMs),
            uniqueSongsCount: 0,
          ),
    ];
