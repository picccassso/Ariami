import '../models/api_models.dart';
import '../models/song_stats.dart';

class SongIdRemappingService {
  static final SongIdRemappingService _instance =
      SongIdRemappingService._internal();
  factory SongIdRemappingService() => _instance;
  SongIdRemappingService._internal();

  static const int _durationToleranceSeconds = 3;

  List<PlaylistModel> remapPlaylists(
    List<PlaylistModel> playlists,
    List<SongModel> librarySongs,
  ) {
    if (librarySongs.isEmpty) return playlists;
    final index = _SongLookupIndex(librarySongs);
    final byId = {for (final s in librarySongs) s.id: s};
    return [for (final p in playlists) _remapPlaylist(p, index, byId)];
  }

  PlaylistModel _remapPlaylist(
    PlaylistModel playlist,
    _SongLookupIndex index,
    Map<String, SongModel> byId,
  ) {
    final songIds = <String>[];
    final songAlbumIds = <String, String>{};
    final songTitles = <String, String>{};
    final songArtists = <String, String>{};
    final songDurations = <String, int>{};
    var anyChanged = false;

    void addSong(SongModel song) {
      songIds.add(song.id);
      if (song.albumId != null) songAlbumIds[song.id] = song.albumId!;
      songTitles[song.id] = song.title;
      songArtists[song.id] = song.artist;
      songDurations[song.id] = song.duration;
    }

    for (final oldId in playlist.songIds) {
      if (byId[oldId] case final existing?) {
        addSong(existing);
        continue;
      }
      final newId = index.findMatch(
        playlist.songTitles[oldId] ?? '',
        playlist.songArtists[oldId] ?? '',
        playlist.songDurations[oldId] ?? 0,
      );
      if (newId != null) {
        anyChanged = true;
        addSong(byId[newId]!);
      } else {
        songIds.add(oldId);
        if (playlist.songAlbumIds[oldId] case final v?) songAlbumIds[oldId] = v;
        if (playlist.songTitles[oldId] case final v?) songTitles[oldId] = v;
        if (playlist.songArtists[oldId] case final v?) songArtists[oldId] = v;
        if (playlist.songDurations[oldId] case final v?) {
          songDurations[oldId] = v;
        }
      }
    }

    if (!anyChanged) return playlist;
    return playlist.copyWith(
      songIds: songIds,
      songAlbumIds: songAlbumIds,
      songTitles: songTitles,
      songArtists: songArtists,
      songDurations: songDurations,
      modifiedAt: DateTime.now(),
    );
  }

  List<SongStats> remapStats(
    List<SongStats> stats,
    List<SongModel> librarySongs,
  ) {
    if (librarySongs.isEmpty) return stats;
    final index = _SongLookupIndex(librarySongs);
    final byId = {for (final s in librarySongs) s.id: s};

    final remapped = [
      for (final stat in stats)
        if (byId.containsKey(stat.songId))
          stat
        else if (index.findMatch(stat.songTitle ?? '', stat.songArtist ?? '', 0)
            case final newId?)
          stat.copyWith(
            songId: newId,
            songTitle: byId[newId]!.title,
            songArtist: byId[newId]!.artist,
            albumId: byId[newId]!.albumId,
          )
        else
          stat,
    ];
    return _mergeDuplicateStatsBySongId(remapped);
  }

  List<SongStats> _mergeDuplicateStatsBySongId(List<SongStats> stats) {
    if (stats.length <= 1) return stats;
    final seen = <String>{};
    if (stats.every((s) => seen.add(s.songId))) return stats;

    final merged = <String, SongStats>{};
    for (final stat in stats) {
      final existing = merged[stat.songId];
      merged[stat.songId] =
          existing == null ? stat : _mergeStats(existing, stat);
    }
    return merged.values.toList();
  }

  static SongStats _mergeStats(SongStats a, SongStats b) => SongStats(
        songId: a.songId,
        playCount: a.playCount + b.playCount,
        totalTime: Duration(
          seconds: a.totalTime.inSeconds + b.totalTime.inSeconds,
        ),
        firstPlayed: _pickDate(a.firstPlayed, b.firstPlayed, earlier: true),
        lastPlayed: _pickDate(a.lastPlayed, b.lastPlayed, earlier: false),
        songTitle: a.songTitle ?? b.songTitle,
        songArtist: a.songArtist ?? b.songArtist,
        albumId: a.albumId ?? b.albumId,
        album: a.album ?? b.album,
        albumArtist: a.albumArtist ?? b.albumArtist,
      );

  static DateTime? _pickDate(
    DateTime? a,
    DateTime? b, {
    required bool earlier,
  }) {
    if (a == null) return b;
    if (b == null) return a;
    return (earlier ? a.isBefore(b) : a.isAfter(b)) ? a : b;
  }
}

class _SongLookupIndex {
  final Map<String, List<SongModel>> _byTitleArtist = {};

  _SongLookupIndex(List<SongModel> songs) {
    for (final song in songs) {
      _byTitleArtist.putIfAbsent(_key(song.title, song.artist), () => []).add(song);
    }
  }

  String? findMatch(String title, String artist, int duration) {
    final candidates = _byTitleArtist[_key(title, artist)];
    if (candidates == null || candidates.isEmpty) return null;
    if (candidates.length == 1) return candidates.first.id;
    for (final c in candidates) {
      if ((c.duration - duration).abs() <=
          SongIdRemappingService._durationToleranceSeconds) {
        return c.id;
      }
    }
    return candidates.first.id;
  }

  static String _key(String title, String artist) =>
      '${title.toLowerCase().trim()}|||${artist.toLowerCase().trim()}';
}
