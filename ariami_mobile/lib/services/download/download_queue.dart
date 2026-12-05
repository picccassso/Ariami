import 'dart:async';
import '../../models/download_task.dart';

class DownloadQueue {
  final List<DownloadTask> _queue = [];
  final _queueController = StreamController<List<DownloadTask>>.broadcast();
  int _batchDepth = 0;
  bool _batchDirty = false;

  Stream<List<DownloadTask>> get queueStream => _queueController.stream;
  List<DownloadTask> get queue => List.unmodifiable(_queue);
  int get length => _queue.length;
  bool get isEmpty => _queue.isEmpty;

  void enqueue(DownloadTask task) {
    _queue.add(task);
    _notifyListeners();
  }

  void enqueueBatch(List<DownloadTask> tasks) {
    _queue.addAll(tasks);
    _notifyListeners();
  }

  void dequeueWhere(bool Function(DownloadTask) predicate) {
    _queue.removeWhere(predicate);
    _notifyListeners();
  }

  DownloadTask? getTask(String taskId) {
    for (final task in _queue) {
      if (task.id == taskId) return task;
    }
    return null;
  }

  void updateTask(DownloadTask task) {
    final index = _queue.indexWhere((t) => t.id == task.id);
    if (index >= 0) {
      _queue[index] = task;
      _notifyListeners();
    }
  }

  bool replaceTask(String existingTaskId, DownloadTask replacement) {
    final index = _queue.indexWhere((t) => t.id == existingTaskId);
    if (index < 0) return false;
    if (_queue.any((t) => t.id == replacement.id && t.id != existingTaskId)) {
      return false;
    }
    _queue[index] = replacement;
    _notifyListeners();
    return true;
  }

  void clear() {
    _queue.clear();
    _notifyListeners();
  }

  void beginBatch() => _batchDepth++;

  void endBatch() {
    if (_batchDepth == 0) return;
    if (--_batchDepth == 0 && _batchDirty) {
      _batchDirty = false;
      _queueController.add(List.unmodifiable(_queue));
    }
  }

  void batch(void Function() fn) {
    beginBatch();
    try {
      fn();
    } finally {
      endBatch();
    }
  }

  void _notifyListeners() {
    if (_batchDepth > 0) {
      _batchDirty = true;
      return;
    }
    _queueController.add(List.unmodifiable(_queue));
  }

  void dispose() => _queueController.close();
}

class QueueStats {
  final int totalTasks;
  final int completed;
  final int downloading;
  final int failed;
  final int paused;
  final int totalBytes;
  final int downloadedBytes;

  QueueStats({
    required this.totalTasks,
    required this.completed,
    required this.downloading,
    required this.failed,
    required this.paused,
    required this.totalBytes,
    required this.downloadedBytes,
  });

  bool get hasActiveDownloads => downloading > 0 || paused > 0;
}
