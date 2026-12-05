import '../../../models/api_models.dart';
import '../../../models/download_task.dart';
import '../../../services/api/connection_service.dart';
import '../../../services/download/download_manager.dart';
import '../../../services/library/library_repository.dart';
import '../../../utils/downloaded_album_metadata.dart';
import '../../main/library/library_controller.dart';
import '../utils/playlist_helpers.dart';
import 'playlist_detail_body.dart';

class PlaylistSongResolver {
  static const missingTitle = 'Missing from library';

  final _connection = ConnectionService();
  final _downloads = DownloadManager();
  final _repo = LibraryRepository();
  final _library = LibraryController();

  bool needsLibraryMetadata(List<SongModel> songs) => songs.any((s) =>
      s.duration <= 0 ||
      s.title.isEmpty ||
      s.title == 'Unknown Song' ||
      s.title == missingTitle ||
      s.artist.isEmpty ||
      s.artist == 'Unknown Artist');

  Future<List<SongModel>> loadLibrarySongs() async {
    try {
      final local = await _repo.getSongs();
      if (local.isNotEmpty) return local;
    } catch (_) {}
    try {
      return await _connection.libraryReadFacade.getSongs();
    } catch (_) {
      return const [];
    }
  }

  Future<void> loadAlbumInfo(AlbumInfoMap albumInfoMap) async {
    await loadLibraryAlbumInfo(_connection, albumInfoMap);
    _populateDownloadedAlbumInfo(albumInfoMap, overwrite: false);
  }

  List<SongModel> buildFromStoredMetadata(
    List<String> songIds,
    PlaylistModel? playlist,
    AlbumInfoMap albumInfoMap, {
    Map<String, SongModel> preferred = const {},
    Map<String, int> fallbackDurations = const {},
  }) {
    final downloaded = _downloadedSongsMap(albumInfoMap);
    return [
      for (final id in songIds)
        downloaded[id] ?? _storedSong(id, playlist, preferred[id], fallbackDurations[id] ?? 0),
    ];
  }

  SongModel _storedSong(String id, PlaylistModel? p, SongModel? pref, int fallbackDuration) {
    final t = p?.songTitles[id];
    final a = p?.songArtists[id];
    final d = p?.songDurations[id] ?? 0;
    return SongModel(
      id: id,
      title: (t != null && t.isNotEmpty) ? t : (pref?.title ?? missingTitle),
      artist: (a != null && a.isNotEmpty) ? a : (pref?.artist ?? 'Unknown Artist'),
      albumId: p?.songAlbumIds[id] ?? pref?.albumId,
      duration: d > 0 ? d : (pref?.duration ?? fallbackDuration),
      trackNumber: pref?.trackNumber,
      hasLyrics: pref?.hasLyrics ?? false,
      isInstrumental: pref?.isInstrumental ?? false,
    );
  }

  Future<List<SongModel>> resolveSongs({
    required PlaylistModel? playlist,
    required List<String> songIds,
    required AlbumInfoMap albumInfoMap,
    required bool isOffline,
  }) async {
    if (songIds.isEmpty) return [];
    final librarySongs = await loadLibrarySongs();
    if (isOffline || _connection.apiClient == null) {
      return buildFromStoredMetadata(
        songIds,
        playlist,
        albumInfoMap,
        fallbackDurations: {for (final s in librarySongs) s.id: s.duration},
      );
    }
    if (playlist == null) return const [];
    final provisional = {
      for (final s in buildFromStoredMetadata(playlist.songIds, playlist, albumInfoMap)) s.id: s,
    };
    final library = {for (final s in librarySongs) s.id: s};
    return [for (final id in songIds) _merge(id, provisional[id], library[id])];
  }

  SongModel _merge(String id, SongModel? base, SongModel? lib) {
    if (base == null) {
      return lib ?? SongModel(id: id, title: missingTitle, artist: 'Unknown Artist', duration: 0);
    }
    if (lib == null) return base;
    final missing = base.title == 'Unknown Song' || base.title == missingTitle;
    return SongModel(
      id: id,
      title: missing ? lib.title : base.title,
      artist: base.artist == 'Unknown Artist' ? lib.artist : base.artist,
      albumId: base.albumId ?? lib.albumId,
      duration: base.duration > 0 ? base.duration : lib.duration,
      trackNumber: base.trackNumber ?? lib.trackNumber,
      hasLyrics: base.hasLyrics || lib.hasLyrics,
      isInstrumental: base.isInstrumental || lib.isInstrumental,
    );
  }

  List<SongModel> matchedSongs(List<SongModel> songs, Set<String> downloadedIds) {
    final librarySongs = _library.state.songs;
    if (librarySongs.isEmpty) return songs;
    final libraryIds = {for (final s in librarySongs) s.id};
    return [for (final s in songs) if (downloadedIds.contains(s.id) || libraryIds.contains(s.id)) s];
  }

  Map<String, SongModel> _downloadedSongsMap(AlbumInfoMap albumInfoMap) {
    final downloaded = {
      for (final t in _downloads.queue)
        if (t.status == DownloadStatus.completed)
          t.songId: SongModel(
            id: t.songId,
            title: t.title,
            artist: t.artist,
            albumId: t.albumId,
            duration: t.duration,
            trackNumber: t.trackNumber,
            hasLyrics: _downloads.hasDownloadedLyrics(t.songId),
          ),
    };
    _populateDownloadedAlbumInfo(albumInfoMap, overwrite: true);
    return downloaded;
  }

  void _populateDownloadedAlbumInfo(AlbumInfoMap map, {required bool overwrite}) {
    final byAlbum = <String, List<DownloadTask>>{};
    for (final t in _downloads.queue) {
      if (t.status == DownloadStatus.completed && t.albumId != null) {
        byAlbum.putIfAbsent(t.albumId!, () => []).add(t);
      }
    }
    for (final e in byAlbum.entries) {
      final name = e.value.first.albumName;
      if (name != null && (overwrite || !map.containsKey(e.key))) {
        map[e.key] = (name: name, artist: resolveDownloadedAlbumArtist(e.value));
      }
    }
  }
}
