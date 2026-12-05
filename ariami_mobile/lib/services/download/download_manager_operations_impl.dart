part of 'download_manager.dart';

extension _DownloadManagerOperationsImpl on DownloadManager {
  bool _isCorruptPartialError(String? errorMessage) {
    final msg = errorMessage ?? '';
    return msg.contains('mismatch') || msg.contains('Range not satisfiable');
  }

  Future<({ApiClient apiClient, StreamingQuality quality, bool original})?>
      _prepareDownload(StreamingQuality? quality, bool? original) async {
    await _ensureInitialized();
    final apiClient = ConnectionService().apiClient;
    if (apiClient == null) return null;
    return (
      apiClient: apiClient,
      quality: quality ?? _qualityService.getDownloadQuality(),
      original: original ?? _qualityService.getDownloadOriginal(),
    );
  }

  Future<int> _requeueExistingTasksForDownload(
    List<DownloadTask> existingTasks,
  ) async {
    final discardPartials = <({String songId, String fileExtension})>[];
    var requeuedCount = 0;

    _queue.batch(() {
      for (final task in existingTasks) {
        if (task.status != DownloadStatus.paused &&
            task.status != DownloadStatus.failed) {
          continue;
        }
        if (task.status == DownloadStatus.failed &&
            _isCorruptPartialError(task.errorMessage)) {
          discardPartials.add(
            (songId: task.songId, fileExtension: task.downloadFileExtension),
          );
          task.bytesDownloaded = 0;
          task.progress = 0;
        }
        task.status = DownloadStatus.pending;
        task.errorMessage = null;
        task.retryCount = 0;
        _queue.updateTask(task);
        sessionTaskIds.add(task.id);
        requeuedCount++;
      }
    });

    for (final item in discardPartials) {
      await _deleteDownloadFiles(
        item.songId,
        partial: true,
        force: true,
        fileExtension: item.fileExtension,
      );
    }
    return requeuedCount;
  }

  DownloadTask _createPendingTask({
    required ApiClient apiClient,
    required String songId,
    required String title,
    required String artist,
    String? genre,
    String? albumId,
    String? albumName,
    String? albumArtist,
    required String albumArt,
    required StreamingQuality downloadQuality,
    required bool downloadOriginal,
    required int duration,
    int? trackNumber,
    required int totalBytes,
  }) =>
      DownloadTask(
        id: 'song_$songId',
        songId: songId,
        serverId: _getCurrentServerId(),
        userId: _getCurrentUserId(),
        title: title,
        artist: artist,
        genre: genre,
        albumId: albumId,
        albumName: albumName,
        albumArtist: albumArtist,
        albumArt: albumArt,
        downloadUrl: _buildLegacyDownloadUrl(
          apiClient: apiClient,
          songId: songId,
          downloadQuality: downloadQuality,
          downloadOriginal: downloadOriginal,
        ),
        downloadQuality: downloadQuality,
        downloadOriginal: downloadOriginal,
        downloadFileExtension:
            downloadOriginal ? 'mp3' : _preferredDownloadFormat,
        duration: duration,
        trackNumber: trackNumber,
        status: DownloadStatus.pending,
        totalBytes: totalBytes,
      );

  void _pauseDownloadImpl(String taskId) {
    final task = _getScopedTask(taskId);
    if (task == null) return;

    _activeDownloads.remove(taskId)?.cancel();
    final nativeTaskId = task.nativeTaskId;
    if (nativeTaskId != null) {
      unawaited(_nativeDownloadService.cancelDownload(
        taskId: task.id,
        nativeTaskId: nativeTaskId,
      ));
      task.nativeBackend = null;
      task.nativeTaskId = null;
    }
    task.status = DownloadStatus.paused;
    task.errorMessage = null;
    _queue.updateTask(task);
  }

  Future<void> _resumeDownloadImpl(String taskId) async {
    await _ensureInitialized();
    final task = _getScopedTask(taskId);
    if (task == null || task.status != DownloadStatus.paused) return;
    task.status = DownloadStatus.pending;
    task.errorMessage = null;
    _queue.updateTask(task);
    _fillDownloadSlots();
  }

  int _resumeInterruptedDownloadsWhere(bool Function(DownloadTask) predicate) {
    var resumed = 0;
    _queue.batch(() {
      for (final task in _getScopedQueue()) {
        if (!predicate(task)) continue;
        task.status = DownloadStatus.pending;
        task.errorMessage = null;
        _queue.updateTask(task);
        resumed++;
      }
    });
    if (resumed > 0) _fillDownloadSlots();
    return resumed;
  }

  Future<void> _retryDownloadImpl(String taskId) async {
    await _ensureInitialized();
    final task = _getScopedTask(taskId);
    if (task == null || task.status != DownloadStatus.failed) return;

    if (_isCorruptPartialError(task.errorMessage)) {
      await _deleteDownloadFiles(
        task.songId,
        partial: true,
        force: true,
        fileExtension: task.downloadFileExtension,
      );
      task.bytesDownloaded = 0;
      task.progress = 0;
    } else {
      final partialBytes = await _getPartialSongFileSize(
        task.songId,
        fileExtension: task.downloadFileExtension,
      );
      if (partialBytes != null && partialBytes > 0) {
        task.bytesDownloaded = partialBytes;
        if (task.totalBytes > 0) task.progress = partialBytes / task.totalBytes;
      }
    }

    task.status = DownloadStatus.pending;
    task.retryCount = 0;
    task.errorMessage = null;
    _queue.updateTask(task);
    _fillDownloadSlots();
  }

  void _cancelDownloadImpl(String taskId) {
    final targetTask = _getScopedTask(taskId);
    if (targetTask == null) return;

    final serverId = _getCurrentServerId();
    final userId = _getCurrentUserId();
    final scopeIds = serverId != null ? _currentServerScopeIds() : null;

    _activeDownloads.remove(taskId)?.cancel();
    if (targetTask.nativeTaskId case final nativeId?) {
      unawaited(_nativeDownloadService.cancelDownload(
        taskId: targetTask.id,
        nativeTaskId: nativeId,
      ));
    }

    _queue.dequeueWhere((t) =>
        t.id == taskId &&
        _matchesScope(t, scopeIds: scopeIds, userId: userId));
    unawaited(_deleteDownloadFiles(
      targetTask.songId,
      fileExtension: targetTask.downloadFileExtension,
    ));
    unawaited(_deleteDownloadFiles(
      targetTask.songId,
      partial: true,
      fileExtension: targetTask.downloadFileExtension,
    ));
  }

  String _buildLegacyDownloadUrl({
    required ApiClient apiClient,
    required String songId,
    required StreamingQuality downloadQuality,
    required bool downloadOriginal,
  }) =>
      downloadOriginal
          ? apiClient.getDownloadUrl(songId)
          : apiClient.getDownloadUrlWithQuality(
              songId,
              downloadQuality,
              format: _preferredDownloadFormat,
            );

  List<String> _normalizeIds(List<String> ids) =>
      {for (final id in ids) if (id.trim().isNotEmpty) id.trim()}.toList();

  String _resolveDownloadTitle(DownloadJobItemResponse item) {
    final title = item.title.trim();
    if (title.isNotEmpty) return title;
    final albumName = item.albumName?.trim();
    if (albumName != null && albumName.isNotEmpty) {
      return (item.trackNumber ?? 0) > 0
          ? '$albumName · track ${item.trackNumber}'
          : 'Track from $albumName';
    }
    return item.songId;
  }

  String _resolveDownloadArtist(DownloadJobItemResponse item) {
    final artist = item.artist.trim();
    if (artist.isNotEmpty) return artist;
    final albumArtist = item.albumArtist?.trim();
    return (albumArtist != null && albumArtist.isNotEmpty)
        ? albumArtist
        : 'Unknown Artist';
  }

  Future<String> _resolveDownloadUrl(DownloadTask task) async {
    final apiClient = ConnectionService().apiClient;
    if (apiClient == null) throw Exception('Not connected to server');

    if (ConnectionService().isAuthenticated) {
      final format = task.downloadOriginal ? null : _preferredDownloadFormat;
      final ticket = await apiClient.getDownloadTicket(
        task.songId,
        quality: task.downloadOriginal ? null : task.downloadQuality.toApiParam(),
        format: format,
      );
      return apiClient.getDownloadUrlWithDownloadToken(
        task.songId,
        ticket.downloadToken,
        quality:
            task.downloadOriginal ? StreamingQuality.high : task.downloadQuality,
        format: format,
      );
    }

    return _buildLegacyDownloadUrl(
      apiClient: apiClient,
      songId: task.songId,
      downloadQuality: task.downloadQuality,
      downloadOriginal: task.downloadOriginal,
    );
  }
}
