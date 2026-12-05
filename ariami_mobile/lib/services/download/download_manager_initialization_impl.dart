part of 'download_manager.dart';

extension _DownloadManagerInitializationImpl on DownloadManager {
  Future<void> _initializeImpl() async {
    if (_initialized) return;

    _database = await DownloadDatabase.create();
    _coolerDownloadsEnabled = _database.getCoolerDownloads();

    final appDir = await getApplicationDocumentsDirectory();
    _downloadPath = '${appDir.path}/downloads';
    await Directory(_downloadPath!).create(recursive: true);
    await _loadDownloadedLyricsIds();

    final nativeTasksToReconcile = <DownloadTask>[];
    final savedQueue = await _database.loadDownloadQueue();
    if (savedQueue.isNotEmpty) {
      for (final task in savedQueue) {
        final sig = _taskSignature(task);
        final recovered = await _recoverCompletedFinalFile(task);
        if (!recovered) {
          final partialBytes = await _getPartialSongFileSize(
            task.songId,
            fileExtension: task.downloadFileExtension,
          );
          if (partialBytes != null && partialBytes > 0) {
            task.bytesDownloaded = partialBytes;
            if (task.totalBytes > 0) task.progress = partialBytes / task.totalBytes;
          }
          if (task.nativeTaskId != null &&
              task.status == DownloadStatus.downloading) {
            nativeTasksToReconcile.add(task);
          } else if (task.status == DownloadStatus.downloading ||
              task.status == DownloadStatus.pending ||
              (task.status == DownloadStatus.paused &&
                  task.errorMessage == backgroundHandoffPauseMessage)) {
            task.status = DownloadStatus.paused;
            task.errorMessage = appClosedDownloadPauseMessage;
          }
        }
        _persistedTaskSignatures[task.id] = sig;
      }
      _queue.enqueueBatch(savedQueue);
    }

    // 5-minute receiveTimeout covers slow server-side transcoding before headers arrive.
    _dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 5),
    ));
    await _qualityService.initialize();

    _queue.queueStream.listen((tasks) {
      _invalidateScopedQueueCache();
      _ensureScope(tasks);
      _scheduleQueuePersistence(tasks);
      _queueController.add(_getScopedQueue());
    });

    _connectionStateSubscription?.cancel();
    _connectionStateSubscription =
        ConnectionService().connectionStateStream.listen((isConnected) {
      if (isConnected) {
        _queueArtworkBackfill();
        _resumeInterruptedDownloadsWhere((t) =>
            t.status == DownloadStatus.paused &&
            t.errorMessage == interruptedDownloadPauseMessage);
        _fillDownloadSlots();
      } else {
        _pauseScopedDownloadsForInterruption();
      }
    });

    _initialized = true;
    _scheduleQueuePersistence(_queue.queue);
    for (final task in nativeTasksToReconcile) {
      unawaited(_reconcileNativeDownloadOnLaunch(task));
    }

    refreshScopedQueueBroadcast();
    _queueArtworkBackfill();
    _startupWork = _cleanupStaleDownloadFiles().then((_) {}, onError: (Object e) {
      debugPrint('[DownloadManager] Stale download cleanup failed: $e');
    });
    unawaited(_startupWork);
  }

  Future<void> _ensureInitialized() async {
    if (!_initialized) await initialize();
  }

  String? _getCurrentServerId() => ConnectionService().apiClient?.baseUrl;
  String? _getCurrentUserId() => ConnectionService().userId;

  Set<String> _currentServerScopeIds() {
    final info = ConnectionService().apiClient?.serverInfo ??
        ConnectionService().serverInfo;
    final ids = <String>{};
    if (info != null) {
      for (final addr in [info.server, info.lanServer, info.tailscaleServer]) {
        if (addr != null && addr.isNotEmpty) {
          ids.add('http://$addr:${info.port}/api');
        }
      }
      if (info.publicOrigin != null) ids.add('${info.publicOrigin}/api');
    }
    final current = _getCurrentServerId();
    if (current != null) ids.add(current);
    return ids;
  }

  void _ensureScope([List<DownloadTask>? tasks]) {
    final serverId = _getCurrentServerId();
    if (serverId == null) return;
    final userId = _getCurrentUserId();
    for (final task in tasks ?? _queue.queue) {
      task.serverId ??= serverId;
      if (userId != null && task.userId == null && task.serverId == serverId) {
        task.userId = userId;
      }
    }
  }

  bool _matchesScope(
    DownloadTask task, {
    required Set<String>? scopeIds,
    required String? userId,
    bool allowAnyUserWhenLoggedOut = false,
  }) {
    if (scopeIds != null &&
        (task.serverId == null || !scopeIds.contains(task.serverId))) {
      return false;
    }
    if (userId != null) return task.userId == userId;
    return allowAnyUserWhenLoggedOut || task.userId == null;
  }

  List<DownloadTask> _getScopedQueue() {
    final serverId = _getCurrentServerId();
    final userId = _getCurrentUserId();
    if (_scopedQueueCache != null &&
        _scopedQueueCacheServerId == serverId &&
        _scopedQueueCacheUserId == userId) {
      return _scopedQueueCache!;
    }

    final tasks = _queue.queue;
    _ensureScope(tasks);
    final scopeIds = serverId != null ? _currentServerScopeIds() : null;
    final scoped = tasks
        .where((t) => _matchesScope(
              t,
              scopeIds: scopeIds,
              userId: userId,
              allowAnyUserWhenLoggedOut: serverId == null,
            ))
        .toList();
    _scopedQueueCache = scoped;
    _scopedQueueCacheServerId = serverId;
    _scopedQueueCacheUserId = userId;
    return scoped;
  }

  void _invalidateScopedQueueCache() {
    _scopedQueueCache = null;
    _scopedQueueCacheServerId = null;
    _scopedQueueCacheUserId = null;
  }

  DownloadTask? _getScopedTask(String taskId) {
    _ensureScope();
    final serverId = _getCurrentServerId();
    final userId = _getCurrentUserId();
    final scopeIds = serverId != null ? _currentServerScopeIds() : null;
    for (final task in _queue.queue) {
      if (task.id == taskId &&
          _matchesScope(task, scopeIds: scopeIds, userId: userId)) {
        return task;
      }
    }
    return null;
  }

  void _scheduleQueuePersistence(List<DownloadTask> tasks) {
    _pendingPersistenceSnapshot = List<DownloadTask>.of(tasks);
    _persistenceIdleCompleter ??= Completer<void>();
    if (_persistenceInFlight) return;
    _persistenceInFlight = true;
    unawaited(_flushQueuePersistence());
  }

  Future<void> _flushQueuePersistence() async {
    try {
      while (_pendingPersistenceSnapshot != null) {
        final snapshot = _pendingPersistenceSnapshot!;
        _pendingPersistenceSnapshot = null;
        try {
          await _syncQueuePersistence(snapshot);
        } catch (e) {
          debugPrint('[DownloadManager] Failed queue persistence sync: $e');
        }
      }
    } finally {
      _persistenceInFlight = false;
      if (_pendingPersistenceSnapshot != null) {
        _persistenceInFlight = true;
        unawaited(_flushQueuePersistence());
      } else {
        final completer = _persistenceIdleCompleter;
        _persistenceIdleCompleter = null;
        if (completer != null && !completer.isCompleted) completer.complete();
      }
    }
  }

  Future<void> _waitForQueuePersistence() async {
    await _persistenceIdleCompleter?.future;
  }

  Future<void> _persistCompletedTaskDurably(DownloadTask task) async {
    _queue.updateTask(task);
    await _waitForQueuePersistence();
    final current = _queue.getTask(task.id);
    if (current == null || current.status != DownloadStatus.completed) return;
    await _database.upsertTask(current);
    _persistedTaskSignatures[current.id] = _taskSignature(current);
  }

  Future<bool> _recoverCompletedFinalFile(DownloadTask task) async {
    if (task.status == DownloadStatus.completed) return false;
    final finalFile = File(
      _getSongFilePath(task.songId, fileExtension: task.downloadFileExtension),
    );
    if (!await finalFile.exists()) return false;

    final fileSize = await finalFile.length();
    if (fileSize <= 0) return false;
    _markTaskCompletedFields(task, fileSize);
    task.retryCount = 0;
    return true;
  }

  void _markTaskCompletedFields(DownloadTask task, int fileSize) {
    task.status = DownloadStatus.completed;
    task.progress = 1.0;
    task.bytesDownloaded = fileSize;
    task.totalBytes = fileSize;
    task.errorMessage = null;
    task.nativeBackend = null;
    task.nativeTaskId = null;
    task.downloadEtag = null;
  }

  Future<void> _syncQueuePersistence(List<DownloadTask> tasks) async {
    final seenIds = <String>{};
    final upserts = <DownloadTask>[];
    final upsertSignatures = <String, String>{};
    for (final task in tasks) {
      seenIds.add(task.id);
      final sig = _taskSignature(task);
      if (_persistedTaskSignatures[task.id] == sig) continue;
      upserts.add(task);
      upsertSignatures[task.id] = sig;
    }

    final deletedIds = _persistedTaskSignatures.keys
        .where((id) => !seenIds.contains(id))
        .toList(growable: false);
    if (upserts.isEmpty && deletedIds.isEmpty) return;

    await _database.applyTaskChanges(upserts: upserts, deletedIds: deletedIds);
    _persistedTaskSignatures.addAll(upsertSignatures);
    for (final id in deletedIds) {
      _persistedTaskSignatures.remove(id);
    }
  }

  String _taskSignature(DownloadTask t) => [
        t.songId,
        t.serverId ?? '',
        t.userId ?? '',
        t.title,
        t.artist,
        t.albumId ?? '',
        t.albumName ?? '',
        t.albumArtist ?? '',
        t.albumArt,
        t.downloadUrl,
        t.downloadQuality.name,
        t.downloadOriginal ? '1' : '0',
        t.downloadFileExtension,
        t.duration,
        t.trackNumber ?? '',
        t.status,
        t.progress.toStringAsFixed(4),
        t.bytesDownloaded,
        t.totalBytes,
        t.errorMessage ?? '',
        t.retryCount,
        t.nativeBackend ?? '',
        t.nativeTaskId ?? '',
        t.downloadEtag ?? '',
      ].join('|');

  Future<void> _reconcileNativeDownloadOnLaunch(DownloadTask task) async {
    final nativeTaskId = task.nativeTaskId;
    if (nativeTaskId == null) return;

    final snapshot = await _nativeDownloadService.queryDownload(
      taskId: task.id,
      nativeTaskId: nativeTaskId,
    );
    final filePath =
        _getSongFilePath(task.songId, fileExtension: task.downloadFileExtension);

    if (snapshot.state == NativeDownloadState.completed) {
      final file = File(filePath);
      if (await file.exists()) {
        _markTaskCompletedFields(task, await file.length());
        await _persistCompletedTaskDurably(task);
      }
      return;
    }

    if (snapshot.state == NativeDownloadState.enqueued ||
        snapshot.state == NativeDownloadState.running ||
        snapshot.state == NativeDownloadState.paused) {
      task.status = DownloadStatus.downloading;
      task.bytesDownloaded = snapshot.bytesDownloaded;
      if (snapshot.totalBytes > 0) {
        task.totalBytes = snapshot.totalBytes;
        task.progress = snapshot.bytesDownloaded / snapshot.totalBytes;
      }
      _queue.updateTask(task);
      _slotHolders.add(task.id);
      unawaited(() async {
        try {
          await _pollNativeDownload(task, filePath);
        } catch (e) {
          _releaseSlot(task.id);
          await _handleDownloadError(task, Exception('Unknown error: $e'));
        }
      }());
      return;
    }

    task.status = DownloadStatus.paused;
    task.errorMessage = appClosedDownloadPauseMessage;
    task.nativeBackend = null;
    task.nativeTaskId = null;
    _queue.updateTask(task);
  }

  QueueStats _buildQueueStats(List<DownloadTask> tasks) {
    var completed = 0, downloading = 0, failed = 0, paused = 0;
    var totalBytes = 0, downloadedBytes = 0;
    for (final task in tasks) {
      totalBytes += task.totalBytes;
      downloadedBytes += task.bytesDownloaded;
      switch (task.status) {
        case DownloadStatus.completed:
          completed++;
        case DownloadStatus.downloading:
          downloading++;
        case DownloadStatus.failed:
          failed++;
        case DownloadStatus.paused:
          paused++;
        case DownloadStatus.pending:
        case DownloadStatus.cancelled:
          break;
      }
    }
    return QueueStats(
      totalTasks: tasks.length,
      completed: completed,
      downloading: downloading,
      failed: failed,
      paused: paused,
      totalBytes: totalBytes,
      downloadedBytes: downloadedBytes,
    );
  }
}
