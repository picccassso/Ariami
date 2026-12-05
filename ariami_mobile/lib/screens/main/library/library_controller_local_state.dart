part of 'library_controller.dart';

extension _LibraryControllerLocalState on LibraryController {
  void _scheduleDownloadedSongsRefresh(List<DownloadTask> tasks) {
    final signature = _buildCompletedDownloadsSignature(tasks);
    if (signature == _lastCompletedDownloadsSignature) return;
    _lastCompletedDownloadsSignature = signature;
    _downloadStateRefreshTimer?.cancel();
    _downloadStateRefreshTimer = Timer(
      const Duration(milliseconds: 150),
      () => unawaited(_refreshDownloadedLibraryState()),
    );
  }

  Future<void> _refreshDownloadedLibraryState([
    List<DownloadTask>? queueSnapshot,
  ]) async {
    await _loadDownloadedSongs(queueSnapshot);
    if (!_offlineService.isOfflineModeEnabled) return;
    _buildLibraryFromDownloads(queueSnapshot);
    await _loadDownloadedSongs(queueSnapshot);
  }

  void _scheduleCachedSongsRefresh() {
    _cacheRefreshTimer?.cancel();
    _cacheRefreshTimer = Timer(
      const Duration(milliseconds: 250),
      _loadCachedSongs,
    );
  }

  String _buildCompletedDownloadsSignature(List<DownloadTask> queue) {
    final buffer = StringBuffer();
    var count = 0;
    for (final t in queue) {
      if (t.status != DownloadStatus.completed) continue;
      count++;
      buffer.write('${t.id}:${t.albumId ?? ''}:${t.genre ?? ''}|');
    }
    return '$count#$buffer';
  }

  Future<void> _loadDownloadedSongs([List<DownloadTask>? queueSnapshot]) async {
    final queue = queueSnapshot ?? _downloadManager.queue;
    final downloadedIds = <String>{};
    final albumsWithDownloads = <String>{};
    final albumCounts = <String, int>{};

    for (final t in queue) {
      if (t.status != DownloadStatus.completed) continue;
      downloadedIds.add(t.songId);
      if (t.albumId != null) {
        albumsWithDownloads.add(t.albumId!);
        albumCounts[t.albumId!] = (albumCounts[t.albumId!] ?? 0) + 1;
      }
    }

    final fullyDownloaded = {
      for (final a in _state.albums)
        if (a.songCount > 0 && (albumCounts[a.id] ?? 0) >= a.songCount) a.id,
    };
    final playlistsWithDownloads = {
      for (final p in _playlistService.playlists)
        if (p.songIds.any(downloadedIds.contains)) p.id,
    };

    if (_hasLoadedOnlineLibrary) {
      await _offlineCopyService.reconcilePlaylists({
        for (final p in _playlistService.playlists)
          if (playlistsWithDownloads.contains(p.id) &&
              _playlistService.isImportedServerPlaylistMissing(p.id))
            p.id,
      });
    }
    final offlineCopyPlaylistIds = _offlineCopyService.retainedPlaylistIds
        .where(playlistsWithDownloads.contains)
        .toSet();

    _lastCompletedDownloadsSignature = _buildCompletedDownloadsSignature(queue);

    if (setEquals(_state.downloadedSongIds, downloadedIds) &&
        setEquals(_state.albumsWithDownloads, albumsWithDownloads) &&
        setEquals(_state.fullyDownloadedAlbumIds, fullyDownloaded) &&
        setEquals(_state.playlistsWithDownloads, playlistsWithDownloads) &&
        setEquals(_state.offlineCopyPlaylistIds, offlineCopyPlaylistIds)) {
      return;
    }

    _updateState(_state.copyWith(
      downloadedSongIds: downloadedIds,
      albumsWithDownloads: albumsWithDownloads,
      fullyDownloadedAlbumIds: fullyDownloaded,
      playlistsWithDownloads: playlistsWithDownloads,
      offlineCopyPlaylistIds: offlineCopyPlaylistIds,
    ));
  }

  Future<void> _loadCachedSongs() async {
    final allCachedIds = await _cacheManager.getCachedSongIds();
    if (setEquals(_state.cachedSongIds, allCachedIds)) return;
    _updateState(_state.copyWith(cachedSongIds: allCachedIds));
  }

  void _buildLibraryFromDownloads([List<DownloadTask>? queueSnapshot]) {
    final completed = (queueSnapshot ?? _downloadManager.queue)
        .where((t) => t.status == DownloadStatus.completed)
        .toList();

    final songs = <Song>[];
    final albumMap = <String, List<DownloadTask>>{};
    for (final t in completed) {
      if (t.albumId != null) {
        albumMap.putIfAbsent(t.albumId!, () => []).add(t);
      } else {
        songs.add(Song(
          id: t.songId,
          title: t.title,
          artist: t.artist,
          album: t.albumName,
          albumId: t.albumId,
          albumArtist: t.albumArtist,
          trackNumber: t.trackNumber,
          discNumber: null,
          year: null,
          genre: t.genre,
          duration: Duration(seconds: t.duration),
          filePath: t.songId,
          fileSize: t.bytesDownloaded,
          modifiedTime: DateTime.now(),
          hasLyrics: _downloadManager.hasDownloadedLyrics(t.songId),
        ));
      }
    }

    final genreIndex = _buildDownloadGenreIndex(completed);
    final keepGenre = _state.genreFilter != null &&
        genreIndex.genreAlbums.containsKey(_state.genreFilter);
    songs.sort((a, b) => a.title.compareTo(b.title));

    _updateState(_state.copyWith(
      offlineSongs: songs,
      offlineTracks: completed.map(_songModelFromTask).toList(),
      offlineCopySongs: const [],
      albums: _buildAlbumsFromDownloadGroups(albumMap),
      genreIndex: genreIndex,
      clearGenreFilter: !keepGenre,
      offlineCopyAlbumIds: _offlineCopyService.retainedAlbumIds,
      offlineCopyPlaylistIds: _offlineCopyService.retainedPlaylistIds,
      isOfflineMode: true,
    ));
  }

  List<AlbumModel> _buildRetainedOfflineAlbums() {
    final albumMap = <String, List<DownloadTask>>{};
    for (final t in _downloadManager.queue) {
      if (t.status == DownloadStatus.completed &&
          t.albumId != null &&
          _offlineCopyService.isRetainedAlbum(t.albumId!)) {
        albumMap.putIfAbsent(t.albumId!, () => []).add(t);
      }
    }
    return _buildAlbumsFromDownloadGroups(albumMap);
  }

  List<SongModel> _buildRetainedOfflineSongs() => _downloadManager.queue
      .where((t) =>
          t.status == DownloadStatus.completed &&
          t.albumId == null &&
          _offlineCopyService.isRetainedSong(t.songId))
      .map(_songModelFromTask)
      .toList()
    ..sort((a, b) => a.title.compareTo(b.title));

  SongModel _songModelFromTask(DownloadTask t) => SongModel(
        id: t.songId,
        title: t.title,
        artist: t.artist,
        genre: t.genre,
        albumId: t.albumId,
        duration: t.duration,
        trackNumber: t.trackNumber,
      );

  List<AlbumModel> _buildAlbumsFromDownloadGroups(
    Map<String, List<DownloadTask>> albumMap,
  ) =>
      [
        for (final e in albumMap.entries)
          AlbumModel(
            id: e.key,
            title: e.value.first.albumName ?? '${e.value.first.artist} Album',
            artist: resolveDownloadedAlbumArtist(e.value),
            coverArt: resolveAlbumArtworkUrl(albumId: e.key),
            songCount: e.value.length,
            duration: e.value.fold<int>(0, (sum, t) => sum + t.duration),
          ),
      ]..sort((a, b) => a.title.compareTo(b.title));

  LibraryGenreIndex _buildDownloadGenreIndex(Iterable<DownloadTask> tasks) =>
      LibraryGenreIndex.build(
        tasks.where((t) => t.albumId != null).map(
              (t) => LibraryGenreSource(albumId: t.albumId!, genre: t.genre),
            ),
      );
}
