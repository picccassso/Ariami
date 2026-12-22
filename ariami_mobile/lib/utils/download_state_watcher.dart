import 'dart:async';

import '../models/download_task.dart';
import '../services/download/download_manager.dart';

class DownloadStateWatcher {
  DownloadStateWatcher({
    required void Function(Set<String> downloadedSongIds) onChanged,
    DownloadManager? downloadManager,
  })  : _onChanged = onChanged,
        _downloadManager = downloadManager ?? DownloadManager();

  final void Function(Set<String> downloadedSongIds) _onChanged;
  final DownloadManager _downloadManager;

  StreamSubscription<List<DownloadTask>>? _subscription;
  Timer? _refreshTimer;
  String _lastSignature = '';

  void start({bool emitInitial = true}) {
    _subscription?.cancel();
    _subscription = _downloadManager.queueStream.listen(_scheduleRefresh);
    if (emitInitial) {
      _emitCurrent();
    } else {
      _lastSignature = buildCompletedDownloadsSignature(_downloadManager.queue);
    }
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  void _scheduleRefresh(List<DownloadTask> tasks) {
    final signature = buildCompletedDownloadsSignature(tasks);
    if (signature == _lastSignature) return;
    _lastSignature = signature;
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 150), _emitCurrent);
  }

  void _emitCurrent() {
    final queue = _downloadManager.queue;
    _lastSignature = buildCompletedDownloadsSignature(queue);
    _onChanged(completedSongIds(queue));
  }

  static Set<String> completedSongIds(List<DownloadTask> queue) => {
        for (final task in queue)
          if (task.status == DownloadStatus.completed) task.songId,
      };

  static String buildCompletedDownloadsSignature(List<DownloadTask> queue) {
    final buffer = StringBuffer();
    var completedCount = 0;
    for (final task in queue) {
      if (task.status != DownloadStatus.completed) continue;
      completedCount++;
      buffer
        ..write(task.id)
        ..write(':')
        ..write(task.albumId ?? '')
        ..write('|');
    }
    return '$completedCount#$buffer';
  }
}
