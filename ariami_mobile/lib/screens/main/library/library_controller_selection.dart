// ignore_for_file: avoid_print

part of 'library_controller.dart';

extension _LibraryControllerSelection on LibraryController {
  void _clearAllSets() {
    _selectedPlaylistIds.clear();
    _selectedAlbumIds.clear();
    _selectedSongIds.clear();
  }

  void _enterSelectionMode() {
    _isSelectionModeActive = true;
    _clearAllSets();
    _notifyListeners();
  }

  void _exitSelectionMode() {
    _isSelectionModeActive = false;
    _clearAllSets();
    _notifyListeners();
  }

  void _toggleIn(Set<String> set, String id) {
    if (!set.remove(id)) set.add(id);
    _notifyListeners();
  }

  void _selectAllVisible() {
    _selectedPlaylistIds.addAll(_playlistService.playlists.map((p) => p.id));
    _selectedAlbumIds.addAll(_state.albumsToShow.map((a) => a.id));
    _selectedSongIds.addAll(
      _state.isOfflineMode
          ? _state.offlineSongs.map((s) => s.id)
          : _state.onlineSongsToShow.map((s) => s.id),
    );
    _notifyListeners();
  }

  void _clearSelection() {
    _clearAllSets();
    _notifyListeners();
  }

  Set<String> _resolveSelectedSongIds() => {
        ..._selectedSongIds,
        for (final id in _selectedPlaylistIds)
          ...?_playlistService.getPlaylist(id)?.songIds,
        for (final id in _selectedAlbumIds)
          for (final s in _state.songs)
            if (s.albumId == id) s.id,
      };

  List<SongModel> _albumSongsFor(String albumId) =>
      _state.songs.where((s) => s.albumId == albumId).toList()
        ..sort((a, b) {
          final cmp =
              (a.trackNumber ?? 1 << 30).compareTo(b.trackNumber ?? 1 << 30);
          return cmp != 0 ? cmp : a.title.compareTo(b.title);
        });

  SongModel? _librarySongFor(String songId) {
    for (final s in _state.offlineSongs) {
      if (s.id == songId) {
        return SongModel(
          id: s.id,
          title: s.title,
          artist: s.artist,
          albumId: s.albumId,
          duration: s.duration.inSeconds,
          trackNumber: s.trackNumber,
        );
      }
    }
    for (final list in [_state.songs, _state.offlineCopySongs]) {
      for (final s in list) {
        if (s.id == songId) return s;
      }
    }
    return null;
  }

  List<SongModel> _resolveSelectedSongsInOrder() {
    final seen = <String>{};
    final resolved = <SongModel>[];
    void addById(String id) {
      if (!seen.add(id)) return;
      final song = _librarySongFor(id);
      if (song != null) resolved.add(song);
    }

    for (final p in _playlistService.playlists) {
      if (_selectedPlaylistIds.contains(p.id)) p.songIds.forEach(addById);
    }
    for (final a in _state.albums) {
      if (_selectedAlbumIds.contains(a.id)) {
        for (final track in _albumSongsFor(a.id)) {
          addById(track.id);
        }
      }
    }
    final visibleIds = _state.isOfflineMode
        ? _state.offlineSongs.map((s) => s.id)
        : _state.onlineSongsToShow.map((s) => s.id);
    for (final id in visibleIds) {
      if (_selectedSongIds.contains(id)) addById(id);
    }
    _selectedSongIds.forEach(addById);
    return resolved;
  }

  bool _isSongInDownloadQueue(String songId) =>
      _queuedSongIdsForTest?.contains(songId) ??
      _downloadManager.queue.any((t) => t.songId == songId);

  bool _isPlaylistFullyDownloaded(String playlistId) {
    final playlist = _playlistService.getPlaylist(playlistId);
    return playlist != null &&
        playlist.songIds.isNotEmpty &&
        playlist.songIds.every(_state.isSongDownloaded);
  }

  ({List<String> albumIds, List<String> playlistIds})
      _filteredContainersForEnqueue() => (
            albumIds: _selectedAlbumIds
                .where((id) => !_state.isAlbumFullyDownloaded(id))
                .toList(),
            playlistIds: _selectedPlaylistIds
                .where((id) =>
                    _playlistService.getPlaylist(id) == null &&
                    !_isPlaylistFullyDownloaded(id))
                .toList(),
          );

  BatchDownloadSummary _computeBatchDownloadSummary() {
    final resolvedSongIds = _resolveSelectedSongIds();
    var alreadySaved = 0;
    var inQueue = 0;
    var toDownload = 0;
    for (final id in resolvedSongIds) {
      if (_state.isSongDownloaded(id)) {
        alreadySaved++;
      } else if (_isSongInDownloadQueue(id)) {
        inQueue++;
      } else {
        toDownload++;
      }
    }

    final containers = _filteredContainersForEnqueue();
    return BatchDownloadSummary(
      containerCount: totalSelectedCount,
      resolvedSongCount: resolvedSongIds.length,
      alreadySavedCount: alreadySaved,
      inQueueCount: inQueue,
      toDownloadCount: toDownload,
      hasEnqueueTargets: toDownload > 0 ||
          containers.albumIds.isNotEmpty ||
          containers.playlistIds.isNotEmpty,
    );
  }

  List<String> _songIdsNeedingDownload(Iterable<String> songIds) => songIds
      .where((id) => !_state.isSongDownloaded(id) && !_isSongInDownloadQueue(id))
      .toList();

  Future<int> _downloadSelectedItems() async {
    if (totalSelectedCount == 0 || batchDownloadSummary.allSaved) return 0;

    final songIdsToEnqueue = _songIdsNeedingDownload(_resolveSelectedSongIds());
    final containers = _filteredContainersForEnqueue();
    final playlistIds = _selectedPlaylistIds.toList();
    exitSelectionMode();

    try {
      return await _downloadManager.enqueueDownloadJob(
        songIds: songIdsToEnqueue,
        albumIds: containers.albumIds,
        playlistIds: containers.playlistIds,
      );
    } catch (e, st) {
      print('enqueueDownloadJob failed, using fallback: $e\n$st');
      return _enqueueFallbackDownloads(
        songIdsToEnqueue: songIdsToEnqueue,
        albumIds: containers.albumIds,
        playlistIds: playlistIds,
      );
    }
  }

  Future<int> _enqueueFallbackDownloads({
    required List<String> songIdsToEnqueue,
    required List<String> albumIds,
    required List<String> playlistIds,
  }) async {
    final fallbackIds = <String>{
      ...songIdsToEnqueue,
      for (final albumId in albumIds)
        ..._songIdsNeedingDownload(
          _state.songs.where((s) => s.albumId == albumId).map((s) => s.id),
        ),
    };
    final songsById = {for (final s in _state.songs) s.id: s};
    final albumsById = {for (final a in _state.albums) a.id: a};
    final baseUrl = _connectionService.apiClient?.baseUrl;

    var count = 0;
    for (final songId in fallbackIds) {
      final song = songsById[songId];
      PlaylistModel? sourcePlaylist;
      if (song == null) {
        for (final pid in playlistIds) {
          final p = _playlistService.getPlaylist(pid);
          if (p != null && p.songIds.contains(songId)) {
            sourcePlaylist = p;
            break;
          }
        }
      }

      final albumId = song?.albumId ?? sourcePlaylist?.songAlbumIds[songId];
      final album = albumId != null ? albumsById[albumId] : null;
      try {
        await _downloadManager.downloadSong(
          songId: songId,
          title: song?.title ?? sourcePlaylist?.songTitles[songId] ?? 'Song $songId',
          artist: song?.artist ??
              sourcePlaylist?.songArtists[songId] ??
              'Unknown Artist',
          genre: song?.genre,
          albumId: albumId,
          albumName: album?.title,
          albumArtist: album?.artist,
          albumArt: (albumId != null && baseUrl != null)
              ? '$baseUrl/artwork/$albumId'
              : '',
          duration: song?.duration ?? sourcePlaylist?.songDurations[songId] ?? 0,
          trackNumber: song?.trackNumber,
          totalBytes: 0,
        );
        count++;
      } catch (err) {
        print('Failed fallback download for song $songId: $err');
      }
    }
    return count;
  }
}

class BatchDownloadSummary {
  const BatchDownloadSummary({
    required this.containerCount,
    required this.resolvedSongCount,
    required this.alreadySavedCount,
    required this.inQueueCount,
    required this.toDownloadCount,
    required this.hasEnqueueTargets,
  });

  final int containerCount;
  final int resolvedSongCount;
  final int alreadySavedCount;
  final int inQueueCount;
  final int toDownloadCount;
  final bool hasEnqueueTargets;

  bool get allSaved => !hasEnqueueTargets;
  bool get hasPartialSkip =>
      (alreadySavedCount + inQueueCount) > 0 && toDownloadCount > 0;
}
