part of 'download_manager.dart';

const Duration _progressEmitInterval = Duration(milliseconds: 150);
const Duration _downloadStallTimeout = Duration(seconds: 60);

extension _DownloadManagerTransferImpl on DownloadManager {
  int get _effectiveMaxConcurrentDownloads => _coolerDownloadsEnabled
      ? math.min(coolerModeMaxConcurrentDownloads, _maxConcurrentDownloads)
      : _maxConcurrentDownloads;

  Duration get _slotRefillRest => _coolerDownloadsEnabled
      ? coolerModeSlotRefillRest
      : const Duration(milliseconds: 50);

  DownloadTask? _getNextPendingScoped() {
    final serverId = _getCurrentServerId();
    final userId = _getCurrentUserId();
    final scopeIds = serverId != null ? _currentServerScopeIds() : null;
    for (final task in _queue.queue) {
      if (task.status == DownloadStatus.pending &&
          _matchesScope(task, scopeIds: scopeIds, userId: userId)) {
        return task;
      }
    }
    return null;
  }

  void _fillDownloadSlots() {
    final connection = ConnectionService();
    if (!connection.isConnected || connection.apiClient == null) return;

    _queue.batch(() {
      while (_slotHolders.length < _effectiveMaxConcurrentDownloads) {
        final nextTask = _getNextPendingScoped();
        if (nextTask == null) return;

        nextTask.status = DownloadStatus.downloading;
        _queue.updateTask(nextTask);
        _slotHolders.add(nextTask.id);
        unawaited(_downloadTask(nextTask));
      }
    });
  }

  void _releaseSlot(String taskId) => _slotHolders.remove(taskId);

  Future<void> _downloadTask(DownloadTask task) async {
    try {
      final cancelToken = CancelToken();
      _activeDownloads[task.id] = cancelToken;

      var filePath = _getSongFilePath(
        task.songId,
        fileExtension: task.downloadFileExtension,
      );
      var partialPath = _getPartialSongFilePath(
        task.songId,
        fileExtension: task.downloadFileExtension,
      );
      await File(filePath).parent.create(recursive: true);

      final downloadUrl = await _resolveDownloadUrl(task);
      if (_shouldUseNativeDownload(task) &&
          await _downloadTaskWithNativeService(
            task: task,
            downloadUrl: downloadUrl,
            filePath: filePath,
          )) {
        return;
      }

      var partialFile = File(partialPath);
      var finalFile = File(filePath);
      var resumeOffset =
          await partialFile.exists() ? await partialFile.length() : 0;
      final requestedRange = resumeOffset > 0;

      final headers = <String, String>{};
      if (requestedRange) {
        headers[HttpHeaders.rangeHeader] = 'bytes=$resumeOffset-';
        final etag = task.downloadEtag;
        if (etag != null && etag.isNotEmpty) {
          headers[HttpHeaders.ifRangeHeader] = etag;
        }
      }

      final response = await _dio.get<ResponseBody>(
        downloadUrl,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          headers: headers,
          validateStatus: (s) => s != null && s >= 200 && s < 500,
        ),
      );

      if (response.statusCode == 416) {
        await _deleteDownloadFiles(
          task.songId,
          partial: true,
          force: true,
          fileExtension: task.downloadFileExtension,
        );
        throw Exception('Range not satisfiable');
      }
      if (response.statusCode != 200 && response.statusCode != 206) {
        throw DioException(
          requestOptions: response.requestOptions,
          response: Response<dynamic>(
            requestOptions: response.requestOptions,
            statusCode: response.statusCode,
            headers: response.headers,
          ),
          type: DioExceptionType.badResponse,
          message: 'Unexpected download status: ${response.statusCode}',
        );
      }

      if (task.downloadOriginal) {
        final ext = _downloadExtensionFromHeaders(response.headers);
        if (ext != null && ext != task.downloadFileExtension) {
          if (resumeOffset > 0 && await partialFile.exists()) {
            await partialFile.delete();
            resumeOffset = 0;
          }
          task.downloadFileExtension = ext;
          _queue.updateTask(task);
          filePath = _getSongFilePath(task.songId, fileExtension: ext);
          partialPath = _getPartialSongFilePath(task.songId, fileExtension: ext);
          partialFile = File(partialPath);
          finalFile = File(filePath);
          await finalFile.parent.create(recursive: true);
        }
      }

      if (requestedRange && response.statusCode == 200 && resumeOffset > 0) {
        await partialFile.delete();
        resumeOffset = 0;
      }

      task.downloadEtag = response.headers.value(HttpHeaders.etagHeader);

      final responseLength =
          int.tryParse(response.headers.value(HttpHeaders.contentLengthHeader) ?? '');
      final expectedTotalBytes = _parseTotalBytesFromContentRange(
            response.headers.value(HttpHeaders.contentRangeHeader),
          ) ??
          (responseLength != null ? responseLength + resumeOffset : null);

      final raf = await partialFile.open(
        mode: resumeOffset > 0 ? FileMode.writeOnlyAppend : FileMode.writeOnly,
      );
      var received = 0;
      final emitWatch = Stopwatch()..start();
      var lastEmitMs = -_progressEmitInterval.inMilliseconds;

      final stream = response.data!.stream.timeout(
        _downloadStallTimeout,
        onTimeout: (sink) {
          cancelToken.cancel('download-stalled');
          sink.addError(TimeoutException(
            'Download stalled: no data for ${_downloadStallTimeout.inSeconds}s',
            _downloadStallTimeout,
          ));
          sink.close();
        },
      );

      try {
        await for (final chunk in stream) {
          await raf.writeFrom(chunk);
          received += chunk.length;
          final downloaded = resumeOffset + received;
          task.bytesDownloaded = downloaded;
          if (expectedTotalBytes != null && expectedTotalBytes > 0) {
            task.totalBytes = expectedTotalBytes;
            task.progress = downloaded / expectedTotalBytes;
          } else {
            task.progress = 0.0;
          }

          final elapsedMs = emitWatch.elapsedMilliseconds;
          if (elapsedMs - lastEmitMs >= _progressEmitInterval.inMilliseconds) {
            lastEmitMs = elapsedMs;
            _progressController.add(DownloadProgress(
              taskId: task.id,
              progress: task.progress,
              bytesDownloaded: downloaded,
              totalBytes: task.totalBytes,
            ));
          }
        }
      } finally {
        await raf.close();
      }

      final fileSize = await partialFile.length();
      final expectedFinal = expectedTotalBytes ??
          (task.totalBytes > 0 ? task.totalBytes : fileSize);
      if (expectedFinal > 0 && fileSize != expectedFinal) {
        throw Exception(
          'Downloaded file size mismatch: expected $expectedFinal got $fileSize',
        );
      }

      if (await finalFile.exists()) await finalFile.delete();
      await partialFile.rename(filePath);

      await _completeTask(task, fileSize);
      await _finishTransferSlot(task);
    } on DioException catch (e) {
      _releaseSlot(task.id);
      await _handleDownloadError(task, e);
    } catch (e) {
      final partial = File(_getPartialSongFilePath(
        task.songId,
        fileExtension: task.downloadFileExtension,
      ));
      if (await partial.exists()) {
        task.bytesDownloaded = await partial.length();
      }
      _releaseSlot(task.id);
      await _handleDownloadError(task, Exception('Unknown error: $e'));
    } finally {
      _releaseSlot(task.id);
    }
  }

  Future<void> _completeTask(DownloadTask task, int fileSize) async {
    _markTaskCompletedFields(task, fileSize);
    await _persistCompletedTaskDurably(task);
    _progressController.add(DownloadProgress(
      taskId: task.id,
      progress: 1.0,
      bytesDownloaded: fileSize,
      totalBytes: fileSize,
    ));
  }

  Future<void> _finishTransferSlot(DownloadTask task) async {
    _activeDownloads.remove(task.id);
    _releaseSlot(task.id);
    await Future<void>.delayed(_slotRefillRest);
    _fillDownloadSlots();
    if (task.status == DownloadStatus.completed) {
      _queueArtworkCaching(task);
      _queueLyricsDownloading(task);
    }
  }

  Future<bool> _downloadTaskWithNativeService({
    required DownloadTask task,
    required String downloadUrl,
    required String filePath,
  }) async {
    if (task.nativeTaskId == null) {
      final startResult = await _nativeDownloadService.startDownload(
        taskId: task.id,
        url: downloadUrl,
        destinationPath: filePath,
        title: task.title,
        totalBytes: task.totalBytes,
      );
      if (startResult == null) return false;
      task.nativeBackend = startResult.backend;
      task.nativeTaskId = startResult.nativeTaskId;
      _queue.updateTask(task);
    }

    await _pollNativeDownload(task, filePath);
    return true;
  }

  Future<void> _pollNativeDownload(DownloadTask task, String filePath) async {
    final nativeTaskId = task.nativeTaskId;
    if (nativeTaskId == null) {
      throw StateError('Native download missing native task id');
    }

    while (task.status == DownloadStatus.downloading) {
      final snapshot = await _nativeDownloadService.queryDownload(
        taskId: task.id,
        nativeTaskId: nativeTaskId,
      );

      final downloaded = snapshot.bytesDownloaded;
      final totalBytes = snapshot.totalBytes > 0
          ? snapshot.totalBytes
          : (task.totalBytes > 0 ? task.totalBytes : downloaded);
      if (downloaded > 0) task.bytesDownloaded = downloaded;
      if (totalBytes > 0) {
        task.totalBytes = totalBytes;
        task.progress = downloaded / totalBytes;
      }

      _progressController.add(DownloadProgress(
        taskId: task.id,
        progress: task.progress,
        bytesDownloaded: task.bytesDownloaded,
        totalBytes: task.totalBytes,
      ));

      if (snapshot.state == NativeDownloadState.completed) {
        await _completeTask(task, await File(filePath).length());
        break;
      }

      if (snapshot.state == NativeDownloadState.failed ||
          snapshot.state == NativeDownloadState.cancelled ||
          snapshot.state == NativeDownloadState.unavailable) {
        task.nativeBackend = null;
        task.nativeTaskId = null;
        throw Exception(snapshot.errorMessage ?? 'Native download failed');
      }

      await Future<void>.delayed(const Duration(seconds: 1));
    }

    await _finishTransferSlot(task);
  }

  Future<void> _handleDownloadError(DownloadTask task, dynamic error) async {
    _activeDownloads.remove(task.id);

    var delay = const Duration(milliseconds: 50);
    if (_getScopedTask(task.id) != null &&
        !_isCancellationExpected(task, error)) {
      if (_isNetworkInterruptionError(error)) {
        _pauseScopedDownloadsForInterruption();
      } else if (_terminalDownloadFailureMessage(error) case final msg?) {
        task.status = DownloadStatus.failed;
        task.errorMessage = msg;
        _queue.updateTask(task);
      } else if (task.retryCount < DownloadTask.maxRetries) {
        task.retryCount++;
        task.status = DownloadStatus.pending;
        task.errorMessage = null;
        _queue.updateTask(task);
        delay = _calculateRetryDelay(error, task.retryCount);
      } else {
        task.status = DownloadStatus.failed;
        task.errorMessage = error.toString();
        _queue.updateTask(task);
      }
    }

    await Future<void>.delayed(delay);
    _fillDownloadSlots();
  }

  Future<int> _continueDownloadsInBackgroundImpl() async {
    if (!_initialized ||
        !Platform.isAndroid ||
        !await _nativeDownloadService.isAvailable()) {
      return 0;
    }

    final handedOff = <DownloadTask>[];
    _queue.batch(() {
      for (final task in _queue.queue) {
        if (task.status != DownloadStatus.downloading ||
            task.nativeTaskId != null ||
            !_activeDownloads.containsKey(task.id)) {
          continue;
        }
        task.status = DownloadStatus.paused;
        task.errorMessage = backgroundHandoffPauseMessage;
        _queue.updateTask(task);
        handedOff.add(task);
      }
    });

    for (final task in handedOff) {
      _activeDownloads[task.id]?.cancel('background-handoff');
    }

    if (handedOff.isEmpty) {
      _fillDownloadSlots();
      return 0;
    }

    await Future<void>.delayed(const Duration(milliseconds: 250));

    _queue.batch(() {
      for (final task in handedOff) {
        if (task.status == DownloadStatus.paused &&
            task.errorMessage == backgroundHandoffPauseMessage) {
          task.status = DownloadStatus.pending;
          task.errorMessage = null;
          _queue.updateTask(task);
        }
      }
    });
    _fillDownloadSlots();
    return handedOff.length;
  }

  void _pauseScopedDownloadsForInterruption({
    String reasonMessage = interruptedDownloadPauseMessage,
  }) {
    final taskIdsToCancel = <String>[];
    final tasksToPause = <DownloadTask>[];
    final serverId = _getCurrentServerId();
    final userId = _getCurrentUserId();
    final scopeIds = serverId != null ? _currentServerScopeIds() : null;

    for (final task in _queue.queue) {
      if (!_matchesScope(
        task,
        scopeIds: scopeIds,
        userId: userId,
        allowAnyUserWhenLoggedOut: true,
      )) {
        continue;
      }
      if (task.status == DownloadStatus.downloading) {
        if (task.nativeTaskId != null) continue;
        taskIdsToCancel.add(task.id);
        tasksToPause.add(task);
      } else if (task.status == DownloadStatus.pending ||
          (task.status == DownloadStatus.paused &&
              task.errorMessage == backgroundHandoffPauseMessage)) {
        tasksToPause.add(task);
      }
    }

    _queue.batch(() {
      for (final task in tasksToPause) {
        task.status = DownloadStatus.paused;
        task.errorMessage = reasonMessage;
        _queue.updateTask(task);
      }
    });

    for (final taskId in taskIdsToCancel) {
      _activeDownloads[taskId]?.cancel('connection-lost');
    }
  }

  String? _terminalDownloadFailureMessage(dynamic error) {
    if (error is! DioException) return null;
    return switch (error.response?.statusCode) {
      400 => 'The server rejected this download request',
      403 => 'The server refused this download',
      404 || 410 => 'This song is no longer in the library',
      _ => null,
    };
  }

  Duration _calculateRetryDelay(dynamic error, int attempt) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == 429 || status == 503) {
        final seconds = math.min(30, 2 * math.pow(2, attempt - 1).toInt());
        return Duration(seconds: seconds, milliseconds: _retryRandom.nextInt(1000));
      }
      if (status == 500) {
        return Duration(seconds: 3, milliseconds: _retryRandom.nextInt(1000));
      }
    }
    return const Duration(seconds: 5);
  }

  bool _shouldUseNativeDownload(DownloadTask task) {
    if (task.downloadOriginal && task.nativeTaskId == null) return false;
    if (task.nativeTaskId != null) return true;
    return Platform.isAndroid ? !_isAppInForeground : true;
  }

  String? _downloadExtensionFromHeaders(Headers headers) {
    final disposition = headers.value('content-disposition');
    if (disposition == null || disposition.isEmpty) return null;

    final encoded = RegExp(r"filename\*=UTF-8''([^;]+)", caseSensitive: false)
        .firstMatch(disposition)
        ?.group(1);
    final fileName = encoded != null
        ? Uri.decodeComponent(encoded)
        : RegExp(r'filename="([^"]+)"', caseSensitive: false)
            .firstMatch(disposition)
            ?.group(1);
    if (fileName == null) return null;

    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return null;
    final ext = fileName.substring(dot + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext) ? ext : null;
  }

  bool _isCancellationExpected(DownloadTask task, dynamic error) =>
      error is DioException &&
      (error.type == DioExceptionType.cancel || CancelToken.isCancel(error)) &&
      (task.status == DownloadStatus.paused ||
          task.status == DownloadStatus.cancelled);

  bool _isNetworkInterruptionError(dynamic error) {
    if (error is! DioException) return false;
    if (error.type == DioExceptionType.cancel || CancelToken.isCancel(error)) {
      return false;
    }
    return error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.connectionError ||
        error.response == null;
  }

  int? _parseTotalBytesFromContentRange(String? contentRange) {
    if (contentRange == null || contentRange.isEmpty) return null;
    final slash = contentRange.lastIndexOf('/');
    if (slash <= 0 || slash >= contentRange.length - 1) return null;
    return int.tryParse(contentRange.substring(slash + 1));
  }
}
