import 'dart:async';
import 'dart:io';
import '../../models/download_task.dart';
import 'download_helpers.dart';
import 'download_manager.dart';
import 'native_download_service.dart';

class BackgroundDownloadNotifier {
  BackgroundDownloadNotifier._();
  static final BackgroundDownloadNotifier instance =
      BackgroundDownloadNotifier._();

  static const _updateInterval = Duration(seconds: 1);
  static const _waitingForConnectionTimeout = Duration(minutes: 10);

  final _downloadManager = DownloadManager();
  final _nativeService = NativeDownloadService();

  StreamSubscription<List<DownloadTask>>? _queueSubscription;
  StreamSubscription<DownloadProgress>? _progressSubscription;
  Timer? _updateTimer;
  Timer? _waitingTimeoutTimer;
  bool _active = false;

  Future<void> onAppBackgrounded() async {
    if (!Platform.isAndroid ||
        _active ||
        !_downloadManager.hasActiveOrPendingDownloads) {
      return;
    }

    _active = true;
    final summary = _buildSummary();
    if (!await _nativeService.startBatchNotification(
      text: summary.text,
      progressPercent: summary.percent,
    )) {
      _active = false;
      return;
    }

    _queueSubscription =
        _downloadManager.queueStream.listen((_) => _scheduleUpdate());
    _progressSubscription =
        _downloadManager.progressStream.listen((_) => _scheduleUpdate());
  }

  Future<void> onAppResumed() async {
    if (!_active) return;
    _teardown();
    await _nativeService.stopBatchNotification();
  }

  void _scheduleUpdate() {
    if (!_active || (_updateTimer?.isActive ?? false)) return;
    _updateTimer = Timer(_updateInterval, _pushUpdate);
  }

  Future<void> _pushUpdate() async {
    _updateTimer = null;
    if (!_active) return;

    if (!_downloadManager.hasActiveOrPendingDownloads) {
      final hasConnectionPause = _downloadManager.queue.any((t) =>
          t.status == DownloadStatus.paused &&
          t.errorMessage == interruptedDownloadPauseMessage);
      if (hasConnectionPause) {
        _waitingTimeoutTimer ??= Timer(_waitingForConnectionTimeout, () async {
          if (!_active || _downloadManager.hasActiveOrPendingDownloads) return;
          _teardown();
          await _nativeService.stopBatchNotification();
        });
        final summary = _buildSummary();
        await _nativeService.updateBatchNotification(
          text: '${summary.text} — waiting for connection',
          progressPercent: summary.percent,
        );
        return;
      }

      final completedCount = _downloadManager.queue
          .where((t) =>
              t.status == DownloadStatus.completed &&
              _downloadManager.sessionTaskIds.contains(t.id))
          .length;
      _teardown();
      await _nativeService.stopBatchNotification(
        completionText: completedCount > 0
            ? 'Downloaded $completedCount song${completedCount == 1 ? '' : 's'}'
            : null,
      );
      return;
    }

    _waitingTimeoutTimer?.cancel();
    _waitingTimeoutTimer = null;
    final summary = _buildSummary();
    await _nativeService.updateBatchNotification(
      text: summary.text,
      progressPercent: summary.percent,
    );
  }

  ({String text, int percent}) _buildSummary() {
    final queue = _downloadManager.queue;
    final ids = _downloadManager.sessionTaskIds;
    final expected = _downloadManager.sessionExpectedTaskCount;
    final counts = computeSessionDownloadCounts(
      queue: queue,
      sessionTaskIds: ids,
      expectedTaskCount: expected,
    );
    final progress = computeSessionDownloadProgress(
      queue: queue,
      sessionTaskIds: ids,
      expectedTaskCount: expected,
    );
    return (
      text:
          '${counts.completedSongs} of ${counts.totalSongs} song${counts.totalSongs == 1 ? '' : 's'}',
      percent: progress == null ? -1 : (progress * 100).round(),
    );
  }

  void _teardown() {
    _active = false;
    _updateTimer?.cancel();
    _updateTimer = null;
    _waitingTimeoutTimer?.cancel();
    _waitingTimeoutTimer = null;
    _queueSubscription?.cancel();
    _queueSubscription = null;
    _progressSubscription?.cancel();
    _progressSubscription = null;
  }
}
