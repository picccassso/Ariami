import 'package:flutter/services.dart';

enum NativeDownloadState {
  unavailable,
  enqueued,
  running,
  paused,
  completed,
  failed,
  cancelled,
}

class NativeDownloadStartResult {
  const NativeDownloadStartResult({
    required this.backend,
    required this.nativeTaskId,
  });

  final String backend;
  final String nativeTaskId;
}

class NativeDownloadSnapshot {
  const NativeDownloadSnapshot({
    required this.state,
    this.bytesDownloaded = 0,
    this.totalBytes = 0,
    this.errorMessage,
  });

  final NativeDownloadState state;
  final int bytesDownloaded;
  final int totalBytes;
  final String? errorMessage;
}

class NativeDownloadService {
  factory NativeDownloadService() => _instance;
  NativeDownloadService._();

  static final NativeDownloadService _instance = NativeDownloadService._();
  static const _channel = MethodChannel('ariami/native_downloads');

  bool? _available;

  Future<bool> isAvailable() async {
    if (_available != null) return _available!;
    try {
      _available = await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on MissingPluginException {
      _available = false;
    } on PlatformException {
      _available = false;
    }
    return _available!;
  }

  Future<NativeDownloadStartResult?> startDownload({
    required String taskId,
    required String url,
    required String destinationPath,
    required String title,
    required int totalBytes,
  }) async {
    if (!await isAvailable()) return null;
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'startDownload',
        {
          'taskId': taskId,
          'url': url,
          'destinationPath': destinationPath,
          'title': title,
          'totalBytes': totalBytes,
        },
      );
      final backend = result?['backend'] as String?;
      final nativeTaskId = result?['nativeTaskId'] as String?;
      if (backend == null || nativeTaskId == null) return null;
      return NativeDownloadStartResult(
        backend: backend,
        nativeTaskId: nativeTaskId,
      );
    } on PlatformException {
      return null;
    }
  }

  Future<NativeDownloadSnapshot> queryDownload({
    required String taskId,
    required String nativeTaskId,
  }) async {
    if (!await isAvailable()) {
      return const NativeDownloadSnapshot(
        state: NativeDownloadState.unavailable,
      );
    }
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>(
        'queryDownload',
        {'taskId': taskId, 'nativeTaskId': nativeTaskId},
      );
      if (map == null) {
        return const NativeDownloadSnapshot(
          state: NativeDownloadState.unavailable,
        );
      }
      return NativeDownloadSnapshot(
        state: _stateFromString(map['state'] as String?),
        bytesDownloaded: (map['bytesDownloaded'] as num?)?.toInt() ?? 0,
        totalBytes: (map['totalBytes'] as num?)?.toInt() ?? 0,
        errorMessage: map['errorMessage'] as String?,
      );
    } on PlatformException catch (e) {
      return NativeDownloadSnapshot(
        state: NativeDownloadState.failed,
        errorMessage: e.message,
      );
    }
  }

  Future<bool> startBatchNotification({
    required String text,
    int? progressPercent,
  }) async {
    if (!await isAvailable()) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'startBatchNotification',
            {'text': text, 'progressPercent': progressPercent ?? -1},
          ) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> updateBatchNotification({
    required String text,
    int? progressPercent,
  }) =>
      _invokeBestEffort(
        'updateBatchNotification',
        {'text': text, 'progressPercent': progressPercent ?? -1},
      );

  Future<void> stopBatchNotification({String? completionText}) =>
      _invokeBestEffort(
        'stopBatchNotification',
        {'completionText': completionText},
      );

  Future<void> cancelDownload({
    required String taskId,
    required String nativeTaskId,
  }) =>
      _invokeBestEffort(
        'cancelDownload',
        {'taskId': taskId, 'nativeTaskId': nativeTaskId},
      );

  Future<void> _invokeBestEffort(
    String method,
    Map<String, dynamic> args,
  ) async {
    if (!await isAvailable()) return;
    try {
      await _channel.invokeMethod<void>(method, args);
    } on PlatformException {
      // Best-effort native call.
    }
  }

  static NativeDownloadState _stateFromString(String? state) => switch (state) {
        'enqueued' => NativeDownloadState.enqueued,
        'running' => NativeDownloadState.running,
        'paused' => NativeDownloadState.paused,
        'completed' => NativeDownloadState.completed,
        'failed' => NativeDownloadState.failed,
        'cancelled' => NativeDownloadState.cancelled,
        _ => NativeDownloadState.unavailable,
      };
}
