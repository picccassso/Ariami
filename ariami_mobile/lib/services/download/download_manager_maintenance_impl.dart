part of 'download_manager.dart';

extension _DownloadManagerMaintenanceImpl on DownloadManager {
  static final _validExtRegExp = RegExp(r'^[a-z0-9]{1,8}$');

  void _queueArtworkCaching(DownloadTask task) {
    _artworkWorkTail = _artworkWorkTail.then(
      (_) => _cacheArtworkForDownloadedSong(
        songId: task.songId,
        albumId: task.albumId,
        artworkUrl: task.albumArt,
        downloadOriginal: task.downloadOriginal,
        fileExtension: task.downloadFileExtension,
      ),
    );
  }

  void _queueLyricsDownloading(DownloadTask task) =>
      unawaited(_downloadLyricsForSong(task.songId));

  Future<bool> _downloadLyricsForSong(String songId) async {
    try {
      final client = ConnectionService().apiClient;
      if (client == null) return false;
      final song = await LibraryRepository().getSongById(songId);
      if (song != null && !song.hasLyrics) return false;
      final lyrics = await client.getLyrics(songId);
      if (lyrics == null) return false;

      final file = File(_getLyricsFilePath(songId));
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(lyrics.toJson()));
      _downloadedLyricsIds.add(songId);
      return true;
    } catch (e) {
      debugPrint('[DownloadManager] Failed to download lyrics for $songId: $e');
      return false;
    }
  }

  Future<int> _syncDownloadedLyricsImpl({required bool refreshAll}) async {
    await _ensureInitialized();
    if (ConnectionService().apiClient == null) return 0;

    final downloadedIds = _getScopedQueue()
        .where((t) => t.status == DownloadStatus.completed)
        .map((t) => t.songId)
        .toSet();
    if (downloadedIds.isEmpty) return 0;

    final songIds = (await LibraryRepository().getSongs())
        .where((s) =>
            s.hasLyrics &&
            downloadedIds.contains(s.id) &&
            (refreshAll || !_downloadedLyricsIds.contains(s.id)))
        .map((s) => s.id)
        .toList();

    var saved = 0;
    for (var i = 0; i < songIds.length; i += 8) {
      final results =
          await Future.wait(songIds.skip(i).take(8).map(_downloadLyricsForSong));
      saved += results.where((ok) => ok).length;
    }
    return saved;
  }

  String _getLyricsFilePath(String songId) =>
      (_downloadPath == null || _downloadPath!.isEmpty)
          ? 'downloads/songs/$songId.lyrics.json'
          : '$_downloadPath/songs/$songId.lyrics.json';

  Future<void> _loadDownloadedLyricsIds() async {
    final songsDir = Directory('$_downloadPath/songs');
    if (!await songsDir.exists()) return;
    const suffix = '.lyrics.json';
    await for (final entity in songsDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      if (name.endsWith(suffix)) {
        _downloadedLyricsIds
            .add(name.substring(0, name.length - suffix.length));
      }
    }
  }

  Future<SongLyrics?> _getDownloadedLyricsImpl(String songId) async {
    if (!_downloadedLyricsIds.contains(songId)) return null;
    try {
      final file = File(_getLyricsFilePath(songId));
      if (!await file.exists()) return null;
      return SongLyrics.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  void _queueArtworkBackfill() {
    _artworkWorkTail =
        _artworkWorkTail.then((_) => _backfillArtworkForExistingDownloads());
  }

  Future<bool> _cacheArtworkForDownloadedSong({
    required String songId,
    required String? albumId,
    required String artworkUrl,
    required bool downloadOriginal,
    String? fileExtension,
  }) async {
    final cacheManager = CacheManager();
    final localPath = _getSongFilePath(songId, fileExtension: fileExtension);
    if (!await File(localPath).exists()) return true;

    try {
      final primaryKey = albumId ?? 'song_$songId';
      if (await cacheManager.isArtworkCached(primaryKey)) return true;

      final resolvedUrl = _resolveFullArtworkUrl(
        artworkUrl: artworkUrl,
        albumId: albumId,
        songId: songId,
      );
      if (!downloadOriginal &&
          resolvedUrl != null &&
          await cacheManager.cacheArtwork(primaryKey, resolvedUrl) != null) {
        return true;
      }

      final bytes = await Isolate.run(
        () => LocalArtworkExtractor.extractArtwork(localPath),
      );
      if (bytes != null && bytes.isNotEmpty) {
        final keys = [
          primaryKey,
          if (albumId != null &&
              !await cacheManager.isArtworkCached('${albumId}_thumb'))
            '${albumId}_thumb',
        ];
        for (final key in keys) {
          await cacheManager.cacheArtworkFromBytes(key, bytes);
        }
        return true;
      }

      if (resolvedUrl != null &&
          await cacheManager.cacheArtwork(primaryKey, resolvedUrl) != null) {
        return true;
      }
      return resolvedUrl == null;
    } catch (e) {
      debugPrint('[DownloadManager] Failed to cache artwork: $e');
      return false;
    }
  }

  String? _resolveFullArtworkUrl({
    required String artworkUrl,
    required String? albumId,
    required String songId,
  }) {
    final baseUrl = ConnectionService().apiClient?.baseUrl;
    if (baseUrl != null && baseUrl.isNotEmpty) {
      final normBase = baseUrl.endsWith('/')
          ? baseUrl.substring(0, baseUrl.length - 1)
          : baseUrl;
      final normAlbum = albumId?.trim();
      final endpoint = normAlbum != null && normAlbum.isNotEmpty
          ? 'artwork/${Uri.encodeComponent(normAlbum)}'
          : 'song-artwork/${Uri.encodeComponent(songId)}';
      return '$normBase/$endpoint';
    }

    final trimmed = artworkUrl.trim();
    if (trimmed.isEmpty) return null;
    final resolved = ConnectionService().resolveServerUrl(trimmed);
    if (resolved == null || resolved.isEmpty) return null;

    final uri = Uri.tryParse(resolved);
    if (uri == null) return resolved;
    final query = Map<String, String>.of(uri.queryParameters)..remove('size');
    return uri.replace(queryParameters: query).toString();
  }

  Future<void> _backfillArtworkForExistingDownloads() async {
    const backfillKey = 'artwork_backfill_v5_full_resolution';
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(backfillKey) == true) return;

    final uniqueTasks = <String, DownloadTask>{};
    for (final task in _queue.queue) {
      if (task.status == DownloadStatus.completed) {
        uniqueTasks.putIfAbsent(task.albumId ?? 'song_${task.songId}', () => task);
      }
    }
    if (uniqueTasks.isEmpty) {
      await prefs.setBool(backfillKey, true);
      return;
    }

    var retryNeeded = false;
    for (final task in uniqueTasks.values) {
      final cached = await _cacheArtworkForDownloadedSong(
        songId: task.songId,
        albumId: task.albumId,
        artworkUrl: task.albumArt,
        downloadOriginal: task.downloadOriginal,
        fileExtension: task.downloadFileExtension,
      );
      retryNeeded |= !cached;
    }
    if (!retryNeeded) await prefs.setBool(backfillKey, true);
  }

  String _getSongFilePath(String songId, {String? fileExtension}) {
    var ext = fileExtension ?? 'mp3';
    if (fileExtension == null) {
      for (final task in _queue.queue) {
        if (task.songId == songId) {
          ext = task.downloadFileExtension;
          break;
        }
      }
    }
    return (_downloadPath == null || _downloadPath!.isEmpty)
        ? 'downloads/songs/$songId.$ext'
        : '$_downloadPath/songs/$songId.$ext';
  }

  String _getPartialSongFilePath(String songId, {String? fileExtension}) =>
      '${_getSongFilePath(songId, fileExtension: fileExtension)}.partial';

  Future<int?> _getPartialSongFileSize(
    String songId, {
    String? fileExtension,
  }) async {
    final partial =
        File(_getPartialSongFilePath(songId, fileExtension: fileExtension));
    return await partial.exists() ? partial.length() : null;
  }

  Future<bool> _deleteFileWithRetry(File file) async {
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        if (!await file.exists()) return true;
        await file.delete();
        return true;
      } catch (_) {
        if (!await file.exists()) return true;
        if (attempt == 3) return false;
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    }
    return false;
  }

  Future<bool> _deleteDownloadFiles(
    String songId, {
    String? fileExtension,
    bool partial = false,
    bool force = false,
  }) async {
    final normalizedId = songId.trim();
    if (normalizedId.isEmpty) return false;
    if (!force && _queue.queue.any((t) => t.songId == normalizedId)) {
      return false;
    }

    var deleted = false;
    if (fileExtension != null && fileExtension.isNotEmpty) {
      final path = partial
          ? _getPartialSongFilePath(normalizedId, fileExtension: fileExtension)
          : _getSongFilePath(normalizedId, fileExtension: fileExtension);
      final file = File(path);
      if (await file.exists()) deleted = await _deleteFileWithRetry(file);
    }

    if (!deleted && _downloadPath != null && _downloadPath!.isNotEmpty) {
      final songsDir = Directory('$_downloadPath/songs');
      if (await songsDir.exists()) {
        await for (final entity in songsDir.list(followLinks: false)) {
          if (entity is! File) continue;
          final name = entity.path.split(Platform.pathSeparator).last;
          final parsed = partial
              ? _songIdFromPartialFileName(name)
              : _songIdFromDownloadFileName(name);
          if (parsed == normalizedId && await _deleteFileWithRetry(entity)) {
            deleted = true;
          }
        }
      }
    }

    if (!partial) {
      final lyricsFile = File(_getLyricsFilePath(normalizedId));
      if (await lyricsFile.exists()) await _deleteFileWithRetry(lyricsFile);
      _downloadedLyricsIds.remove(normalizedId);
    }
    return deleted;
  }

  Future<void> _cancelTasks(
    List<DownloadTask> tasks, {
    bool deleteFiles = false,
  }) async {
    if (tasks.isEmpty) return;
    _queue.batch(() {
      for (final task in tasks) {
        cancelDownload(task.id);
      }
    });
    if (!deleteFiles) return;
    for (final task in tasks) {
      await _deleteDownloadFiles(
        task.songId,
        fileExtension: task.downloadFileExtension,
      );
      await _deleteDownloadFiles(
        task.songId,
        partial: true,
        force: true,
        fileExtension: task.downloadFileExtension,
      );
    }
  }

  Future<void> _clearAllDownloadFilesFromDisk() async {
    final downloadPath = _downloadPath;
    if (downloadPath == null || downloadPath.isEmpty) return;

    final dir = Directory(downloadPath);
    if (!await dir.exists()) return;

    try {
      await dir.delete(recursive: true);
    } catch (_) {
      if (await dir.exists()) {
        await for (final entity in dir.list(recursive: true, followLinks: false)) {
          try {
            await entity.delete(recursive: true);
          } catch (_) {}
        }
      }
    }

    _downloadedLyricsIds.clear();
    await Directory('$downloadPath/songs').create(recursive: true);
  }

  Future<int> _cleanupStaleDownloadFiles() async {
    final downloadPath = _downloadPath;
    if (downloadPath == null || downloadPath.isEmpty) return 0;

    final songsDir = Directory('$downloadPath/songs');
    if (!await songsDir.exists()) return 0;

    final tasksBySongId = <String, List<DownloadTask>>{};
    for (final task in _queue.queue) {
      final id = task.songId.trim();
      if (id.isNotEmpty) tasksBySongId.putIfAbsent(id, () => []).add(task);
    }

    var removedCount = 0;
    await for (final entity in songsDir.list(followLinks: false)) {
      if (entity is! File) continue;

      final fileName = entity.path.split(Platform.pathSeparator).last;
      final partialSongId = _songIdFromPartialFileName(fileName);
      if (partialSongId == null) continue;

      final tasks = tasksBySongId[partialSongId];
      if (tasks == null) continue;

      final keepPartial = tasks.any((t) {
        if (t.status == DownloadStatus.completed) return false;
        final ext = t.downloadFileExtension.trim().toLowerCase();
        return fileName == '$partialSongId.$ext.partial' ||
            fileName == '$partialSongId.partial';
      });
      if (keepPartial) continue;

      final hasFinal = tasks.any((t) =>
          t.status == DownloadStatus.completed &&
          File('$downloadPath/songs/$partialSongId.${t.downloadFileExtension.trim().toLowerCase()}')
              .existsSync());
      if (!hasFinal) continue;

      try {
        await entity.delete();
        removedCount++;
      } catch (_) {}
    }
    return removedCount;
  }

  String? _songIdFromDownloadFileName(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.startsWith('.') || lower.endsWith('.partial')) return null;
    final dot = fileName.lastIndexOf('.');
    if (dot <= 0 || dot == fileName.length - 1) return null;
    if (!_validExtRegExp.hasMatch(lower.substring(dot + 1))) return null;
    final id = fileName.substring(0, dot).trim();
    return id.isEmpty ? null : id;
  }

  String? _songIdFromPartialFileName(String fileName) {
    const suffix = '.partial';
    if (fileName.length <= suffix.length ||
        !fileName.toLowerCase().endsWith(suffix)) {
      return null;
    }
    final base = fileName.substring(0, fileName.length - suffix.length).trim();
    if (base.isEmpty || base.startsWith('.')) return null;

    final dot = base.lastIndexOf('.');
    if (dot > 0 &&
        dot < base.length - 1 &&
        _validExtRegExp.hasMatch(base.substring(dot + 1).toLowerCase())) {
      final candidate = base.substring(0, dot).trim();
      if (candidate.isNotEmpty) return candidate;
    }
    return base;
  }

  Future<int> _relinkOrphanedCompletedDownloadsImpl({
    required List<SongModel> librarySongs,
    required List<AlbumModel> libraryAlbums,
  }) async {
    await _ensureInitialized();
    if (librarySongs.isEmpty) return 0;

    final librarySongIds = librarySongs.map((s) => s.id).toSet();
    final albumsById = {for (final a in libraryAlbums) a.id: a};
    final orphanedTasks = _getScopedQueue()
        .where((t) =>
            t.status == DownloadStatus.completed &&
            !librarySongIds.contains(t.songId))
        .toList();

    var relinked = 0;
    for (final task in orphanedTasks) {
      final matches = librarySongs
          .where((s) =>
              _downloadTaskMatchesSong(task, s, albumsById) &&
              !_queue.queue.any((q) => q.songId == s.id))
          .toList();
      if (matches.length != 1) continue;

      final song = matches.single;
      if (!await _renameCompletedSongFile(
        task.songId,
        song.id,
        fileExtension: task.downloadFileExtension,
      )) {
        continue;
      }

      final album = song.albumId == null ? null : albumsById[song.albumId];
      final apiClient = ConnectionService().apiClient;
      final replacement = _copyTask(
        task,
        id: 'song_${song.id}',
        songId: song.id,
        title: song.title,
        artist: song.artist,
        genre: song.genre,
        albumId: song.albumId,
        clearAlbumId: song.albumId == null,
        albumName: album?.title,
        albumArtist: album?.artist,
        downloadUrl: apiClient == null
            ? null
            : _buildLegacyDownloadUrl(
                apiClient: apiClient,
                songId: song.id,
                downloadQuality: task.downloadQuality,
                downloadOriginal: task.downloadOriginal,
              ),
        duration: song.duration,
        trackNumber: song.trackNumber,
        clearTrackNumber: song.trackNumber == null,
        status: DownloadStatus.completed,
      );
      if (!_queue.replaceTask(task.id, replacement)) {
        await _renameCompletedSongFile(
          song.id,
          task.songId,
          fileExtension: task.downloadFileExtension,
        );
        continue;
      }
      _invalidateScopedQueueCache();
      if (sessionTaskIds.remove(task.id)) sessionTaskIds.add(replacement.id);
      _queueArtworkCaching(replacement);
      relinked++;
    }
    return relinked;
  }

  Future<Map<String, String>> _migrateDownloadAlbumIdsImpl({
    required List<SongModel> librarySongs,
    required List<AlbumModel> libraryAlbums,
  }) async {
    await _ensureInitialized();
    if (librarySongs.isEmpty) return const {};

    final songsById = {for (final s in librarySongs) s.id: s};
    final albumsById = {for (final a in libraryAlbums) a.id: a};
    final tasks = _getScopedQueue()
        .where((t) => t.status == DownloadStatus.completed)
        .toList();
    final remap = <String, String>{};
    var migrated = 0;

    _queue.batch(() {
      for (final task in tasks) {
        final song = songsById[task.songId];
        if (song == null || song.albumId == task.albumId) continue;
        final album = song.albumId == null ? null : albumsById[song.albumId];
        final replacement = _copyTask(
          task,
          albumId: song.albumId,
          clearAlbumId: song.albumId == null,
          albumName: album?.title,
          albumArtist: album?.artist,
          albumArt: album?.coverArt,
        );
        if (_queue.replaceTask(task.id, replacement)) {
          migrated++;
          if (task.albumId != null && song.albumId != null) {
            remap[task.albumId!] = song.albumId!;
          }
        }
      }
    });

    if (migrated > 0) _invalidateScopedQueueCache();
    return remap;
  }

  Future<int> _refreshDownloadAlbumMetadataImpl({
    required List<AlbumModel> libraryAlbums,
    List<SongModel> librarySongs = const <SongModel>[],
  }) async {
    await _ensureInitialized();
    if (libraryAlbums.isEmpty && librarySongs.isEmpty) return 0;

    final albumsById = {for (final a in libraryAlbums) a.id: a};
    final songsById = {for (final s in librarySongs) s.id: s};
    final tasks = _getScopedQueue().toList();
    var refreshed = 0;

    _queue.batch(() {
      for (final task in tasks) {
        final song = songsById[task.songId];
        final albumId = task.albumId ?? song?.albumId;
        final album = albumId == null ? null : albumsById[albumId];
        final genreChanged = song?.genre != null && task.genre != song!.genre;
        final albumChanged = album != null &&
            !(task.albumId == album.id &&
                task.albumName == album.title &&
                task.albumArtist == album.artist &&
                (album.coverArt == null || task.albumArt == album.coverArt));
        if (!genreChanged && !albumChanged) continue;

        final replacement = _copyTask(
          task,
          albumId: album?.id,
          albumName: album?.title,
          albumArtist: album?.artist,
          albumArt: album?.coverArt,
          genre: song?.genre,
        );
        if (_queue.replaceTask(task.id, replacement)) refreshed++;
      }
    });

    if (refreshed > 0) _invalidateScopedQueueCache();
    return refreshed;
  }

  bool _downloadTaskMatchesSong(
    DownloadTask task,
    SongModel song,
    Map<String, AlbumModel> albumsById,
  ) {
    String norm(String v) => v.trim().toLowerCase();
    bool optMatch(String? expected, String? actual) {
      if (expected == null || expected.trim().isEmpty) return true;
      if (actual == null || actual.trim().isEmpty) return false;
      return norm(expected) == norm(actual);
    }

    if (norm(task.title) != norm(song.title) ||
        norm(task.artist) != norm(song.artist)) {
      return false;
    }
    final hasDuration = task.duration > 0 && song.duration > 0;
    if (hasDuration && (task.duration - song.duration).abs() > 3) return false;
    if (task.trackNumber != null && task.trackNumber != song.trackNumber) {
      return false;
    }
    if ((task.albumId == null) != (song.albumId == null)) return false;

    final album = song.albumId == null ? null : albumsById[song.albumId];
    final albumArtistOk = task.albumArtist == null ||
        task.albumArtist!.trim().isEmpty ||
        norm(task.albumArtist!) == 'various artists' ||
        optMatch(task.albumArtist, album?.artist);
    if (!optMatch(task.albumName, album?.title) || !albumArtistOk) return false;

    return hasDuration ||
        task.trackNumber != null ||
        (task.albumName?.trim().isNotEmpty ?? false) ||
        (task.albumArtist?.trim().isNotEmpty ?? false);
  }

  Future<bool> _renameCompletedSongFile(
    String oldSongId,
    String newSongId, {
    String? fileExtension,
  }) async {
    if (oldSongId == newSongId) return true;
    final oldFile =
        File(_getSongFilePath(oldSongId, fileExtension: fileExtension));
    final newFile =
        File(_getSongFilePath(newSongId, fileExtension: fileExtension));
    if (!await oldFile.exists() || await newFile.exists()) return false;
    try {
      await oldFile.rename(newFile.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  DownloadTask _copyTask(
    DownloadTask task, {
    String? id,
    String? songId,
    String? title,
    String? artist,
    String? genre,
    String? albumId,
    bool clearAlbumId = false,
    String? albumName,
    String? albumArtist,
    String? albumArt,
    String? downloadUrl,
    int? duration,
    int? trackNumber,
    bool clearTrackNumber = false,
    DownloadStatus? status,
  }) =>
      DownloadTask(
        id: id ?? task.id,
        songId: songId ?? task.songId,
        serverId: task.serverId,
        userId: task.userId,
        title: title ?? task.title,
        artist: artist ?? task.artist,
        genre: genre ?? task.genre,
        albumId: clearAlbumId ? null : (albumId ?? task.albumId),
        albumName: albumName ?? task.albumName,
        albumArtist: albumArtist ?? task.albumArtist,
        albumArt: albumArt ?? task.albumArt,
        downloadUrl: downloadUrl ?? task.downloadUrl,
        downloadQuality: task.downloadQuality,
        downloadOriginal: task.downloadOriginal,
        downloadFileExtension: task.downloadFileExtension,
        duration: duration ?? task.duration,
        trackNumber: clearTrackNumber ? null : (trackNumber ?? task.trackNumber),
        status: status ?? task.status,
        progress: task.progress,
        bytesDownloaded: task.bytesDownloaded,
        totalBytes: task.totalBytes,
        errorMessage: task.errorMessage,
        retryCount: task.retryCount,
        nativeBackend: task.nativeBackend,
        nativeTaskId: task.nativeTaskId,
        downloadEtag: task.downloadEtag,
      );

  Future<void> _clearAllDownloadsImpl() async {
    await _ensureInitialized();
    for (final token in _activeDownloads.values) {
      token.cancel();
    }
    _activeDownloads.clear();
    _slotHolders.clear();
    await _clearAllDownloadFilesFromDisk();
    _queue.clear();
    await _database.clearAllDownloads();
    _persistedTaskSignatures.clear();
    clearDownloadSession();
  }
}
