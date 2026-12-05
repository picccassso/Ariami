import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../models/download_task.dart';
import '../../services/download/download_helpers.dart';
import '../../services/download/download_manager.dart';

class GlobalDownloadChromeVisibility extends ChangeNotifier {
  GlobalDownloadChromeVisibility._();
  static final instance = GlobalDownloadChromeVisibility._();

  bool _isBarVisible = false;
  double? _sessionProgress;
  StreamSubscription<List<DownloadTask>>? _queueSub;
  StreamSubscription<DownloadProgress>? _progressSub;
  Timer? _flushTimer;
  bool _listening = false;
  final Map<String, double> _latestTaskProgress = {};

  bool get isBarVisible => _isBarVisible;
  double? get sessionProgress => _sessionProgress;

  void startListening() {
    if (_listening) return;
    _listening = true;

    final manager = DownloadManager();
    final queue = manager.queue;
    if (queueHasActiveDownloads(queue) && manager.sessionTaskIds.isEmpty) {
      manager.seedDownloadSession(
        queue.where((t) =>
            t.status == DownloadStatus.pending ||
            t.status == DownloadStatus.downloading ||
            t.status == DownloadStatus.paused).map((t) => t.id),
      );
    }
    _applyQueue(queue);
    _queueSub = manager.queueStream.listen(_applyQueue);
    _progressSub = manager.progressStream.listen((event) {
      _latestTaskProgress[event.taskId] = event.progress;
      if (_flushTimer?.isActive ?? false) return;
      _flushTimer = Timer(const Duration(milliseconds: 200), () {
        _flushTimer = null;
        if (_updateSessionProgress(DownloadManager().queue)) notifyListeners();
      });
    });
  }

  void _applyQueue(List<DownloadTask> queue) {
    final nextVisible = queueHasActiveDownloads(queue);
    if (!nextVisible && _isBarVisible) {
      DownloadManager().clearDownloadSession();
      _latestTaskProgress.clear();
    }
    final changed = nextVisible != _isBarVisible;
    _isBarVisible = nextVisible;
    final progressChanged = _updateSessionProgress(queue);
    if (changed || progressChanged) notifyListeners();
  }

  bool _updateSessionProgress(List<DownloadTask> queue) {
    final manager = DownloadManager();
    final next = computeSessionDownloadProgress(
      queue: queue,
      sessionTaskIds: manager.sessionTaskIds,
      expectedTaskCount: manager.sessionExpectedTaskCount,
      latestTaskProgress: _latestTaskProgress,
    );
    if (next == _sessionProgress) return false;
    _sessionProgress = next;
    return true;
  }

  @visibleForTesting
  void debugApplyQueue(List<DownloadTask> queue) => _applyQueue(queue);

  @visibleForTesting
  void debugReset() {
    _queueSub?.cancel();
    _progressSub?.cancel();
    _flushTimer?.cancel();
    _queueSub = null;
    _progressSub = null;
    _flushTimer = null;
    _listening = false;
    _isBarVisible = false;
    _sessionProgress = null;
    _latestTaskProgress.clear();
  }
}
