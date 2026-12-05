part of 'playlist_service.dart';

typedef _PlaylistSongMetadata = ({
  Map<String, String> songAlbumIds,
  Map<String, String> songTitles,
  Map<String, String> songArtists,
  Map<String, int> songDurations,
});

extension _PlaylistServiceMetadataImpl on PlaylistService {
  Future<_PlaylistSongMetadata> _buildPlaylistSongMetadata(
    List<String> songIds, {
    required List<SongModel> allSongs,
  }) async =>
      _buildPlaylistSongMetadataFromIndex(
        songIds,
        await _buildCanonicalSongIndex(allSongs),
      );

  Future<Map<String, SongModel>> _buildCanonicalSongIndex(
    List<SongModel> allSongs,
  ) async {
    final songsById = <String, SongModel>{};

    void merge(SongModel song) {
      final existing = songsById[song.id];
      if (existing == null ||
          _songMetadataScore(song) >= _songMetadataScore(existing)) {
        songsById[song.id] = song;
      }
    }

    for (final song in allSongs) {
      merge(song);
    }
    try {
      for (final song in await _loadCanonicalLibrarySongs()) {
        merge(song);
      }
    } catch (e) {
      debugPrint('[PlaylistService] Error loading canonical library songs: $e');
    }
    return songsById;
  }

  Future<List<SongModel>> _loadCanonicalLibrarySongs() async {
    try {
      return await _libraryRepository.getSongs();
    } catch (error) {
      if (!error.toString().contains('database has already been closed')) {
        rethrow;
      }
      _libraryRepository = LibraryRepository();
      return _libraryRepository.getSongs();
    }
  }

  _PlaylistSongMetadata _buildPlaylistSongMetadataFromIndex(
    List<String> songIds,
    Map<String, SongModel> songsById,
  ) {
    final albumIds = <String, String>{};
    final titles = <String, String>{};
    final artists = <String, String>{};
    final durations = <String, int>{};

    for (final id in songIds) {
      final song = songsById[id];
      if (song == null) continue;
      if (song.albumId != null) albumIds[id] = song.albumId!;
      titles[id] = song.title;
      artists[id] = song.artist;
      durations[id] = song.duration;
    }
    return (
      songAlbumIds: albumIds,
      songTitles: titles,
      songArtists: artists,
      songDurations: durations,
    );
  }

  int _songMetadataScore(SongModel s) =>
      (s.duration > 0 ? 4 : 0) +
      ((s.albumId != null && s.albumId!.isNotEmpty) ? 2 : 0) +
      ((s.title.isNotEmpty && s.title != 'Unknown Song') ? 1 : 0) +
      ((s.artist.isNotEmpty && s.artist != 'Unknown Artist') ? 1 : 0);

  Future<int> _remapPlaylistSongIdsImpl(List<SongModel> librarySongs) async {
    if (!_isLoaded) await loadPlaylists();
    if (_playlists.isEmpty || librarySongs.isEmpty) return 0;

    final remapped =
        SongIdRemappingService().remapPlaylists(_playlists, librarySongs);
    var changedCount = 0;
    for (var i = 0; i < _playlists.length; i++) {
      if (!identical(_playlists[i], remapped[i])) changedCount++;
    }
    if (changedCount > 0) {
      _playlists = remapped;
      await _savePlaylists();
      _notifyListeners();
    }
    return changedCount;
  }

  Future<UnavailableSongCleanupReport> _cleanupUnavailableSongsImpl({
    required List<SongModel> librarySongs,
    required Set<String> downloadedSongIds,
    required bool apply,
  }) async {
    if (!_isLoaded) await loadPlaylists();
    if (librarySongs.isEmpty) {
      return const UnavailableSongCleanupReport(playlistCount: 0, songCount: 0);
    }

    await _remapPlaylistSongIdsImpl(librarySongs);

    final libraryIds = {for (final s in librarySongs) s.id};
    final changedIds = <String>[];
    var songCount = 0;

    for (var i = 0; i < _playlists.length; i++) {
      final playlist = _playlists[i];
      final removable = {
        for (final id in playlist.songIds)
          if (!libraryIds.contains(id) && !downloadedSongIds.contains(id)) id,
      };
      if (removable.isEmpty) continue;
      if (apply) {
        _playlists[i] = playlist.copyWith(
          songIds: [
            for (final id in playlist.songIds)
              if (!removable.contains(id)) id,
          ],
          modifiedAt: DateTime.now(),
        );
      }
      changedIds.add(playlist.id);
      songCount += removable.length;
    }

    if (apply && changedIds.isNotEmpty) {
      await _savePlaylists();
      _notifyListeners();
      for (final id in changedIds) {
        unawaited(_pushImportedPlaylistEditImpl(id));
      }
    }

    return UnavailableSongCleanupReport(
      playlistCount: changedIds.length,
      songCount: songCount,
    );
  }

  Future<int> _rehydrateSongMetadataFromLibraryImpl(
    List<SongModel> librarySongs,
  ) async {
    if (!_isLoaded) await loadPlaylists();
    if (librarySongs.isEmpty || _playlists.isEmpty) return 0;

    final songsById = {for (final s in librarySongs) s.id: s};
    var updatedCount = 0;
    final updatedPlaylists = <PlaylistModel>[];

    for (final playlist in _playlists) {
      var changed = false;
      final albumIds = Map<String, String>.from(playlist.songAlbumIds);
      final titles = Map<String, String>.from(playlist.songTitles);
      final artists = Map<String, String>.from(playlist.songArtists);
      final durations = Map<String, int>.from(playlist.songDurations);

      for (final songId in playlist.songIds) {
        final song = songsById[songId];
        if (song == null) continue;

        final albumId = song.albumId;
        if (albumId != null && albumId.isNotEmpty) {
          if (albumIds[songId] != albumId) {
            albumIds[songId] = albumId;
            changed = true;
          }
        } else if (albumIds.remove(songId) != null) {
          changed = true;
        }

        if (song.title.isNotEmpty && titles[songId] != song.title) {
          titles[songId] = song.title;
          changed = true;
        }
        if (song.artist.isNotEmpty && artists[songId] != song.artist) {
          artists[songId] = song.artist;
          changed = true;
        }
        if (song.duration > 0 && durations[songId] != song.duration) {
          durations[songId] = song.duration;
          changed = true;
        }
      }

      if (changed) {
        updatedCount++;
        updatedPlaylists.add(
          playlist.copyWith(
            songAlbumIds: albumIds,
            songTitles: titles,
            songArtists: artists,
            songDurations: durations,
            modifiedAt: DateTime.now(),
          ),
        );
      } else {
        updatedPlaylists.add(playlist);
      }
    }

    if (updatedCount > 0) {
      _playlists = updatedPlaylists;
      await _savePlaylists();
      _notifyListeners();
    }
    return updatedCount;
  }
}
