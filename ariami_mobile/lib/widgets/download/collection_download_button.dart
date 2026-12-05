import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/download_task.dart';
import '../../services/download/download_manager.dart';

class CollectionDownloadState {
  const CollectionDownloadState({required this.completed, required this.inProgress, required this.progress});
  final int completed;
  final bool inProgress;
  final double progress;
}

CollectionDownloadState calculateCollectionDownloadState({
  required Iterable<String> songIds,
  required Iterable<DownloadTask> tasks,
  Map<String, double> latestTaskProgress = const {},
}) {
  final progressBySong = <String, double>{};
  final activeSongIds = <String>{};

  for (final task in tasks) {
    switch (task.status) {
      case DownloadStatus.completed:
        progressBySong[task.songId] = 1;
      case DownloadStatus.pending || DownloadStatus.downloading || DownloadStatus.paused:
        activeSongIds.add(task.songId);
        final progress = latestTaskProgress[task.id] ?? task.progress;
        if (progress > (progressBySong[task.songId] ?? 0)) {
          progressBySong[task.songId] = progress.clamp(0.0, 1.0);
        }
      case DownloadStatus.failed || DownloadStatus.cancelled:
        break;
    }
  }

  var completed = 0, total = 0;
  var inProgress = false;
  var totalProgress = 0.0;
  for (final songId in songIds) {
    total++;
    final progress = progressBySong[songId] ?? 0;
    if (progress >= 1) completed++;
    if (activeSongIds.contains(songId)) inProgress = true;
    totalProgress += progress;
  }

  return CollectionDownloadState(
    completed: completed,
    inProgress: inProgress,
    progress: total == 0 ? 0 : (totalProgress / total).clamp(0.0, 1.0),
  );
}

class CollectionDownloadButton extends StatefulWidget {
  const CollectionDownloadButton({
    super.key,
    required this.songIds,
    required this.isFullyDownloaded,
    required this.onPressed,
    this.onCancel,
    this.collectionLabel = 'collection',
    this.iconSize = 28,
  });

  final List<String> songIds;
  final bool isFullyDownloaded;
  final VoidCallback? onPressed, onCancel;
  final String collectionLabel;
  final double iconSize;

  @override
  State<CollectionDownloadButton> createState() => _CollectionDownloadButtonState();
}

class _CollectionDownloadButtonState extends State<CollectionDownloadButton> {
  final _downloadManager = DownloadManager();
  final Map<String, double> _latestTaskProgress = {};
  StreamSubscription<List<DownloadTask>>? _queueSub;
  StreamSubscription<DownloadProgress>? _progressSub;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _queueSub = _downloadManager.queueStream.listen((tasks) {
      final ids = tasks.map((t) => t.id).toSet();
      _latestTaskProgress.removeWhere((id, _) => !ids.contains(id));
      if (mounted) setState(() {});
    });
    _progressSub = _downloadManager.progressStream.listen((event) {
      _latestTaskProgress[event.taskId] = event.progress;
      if (_refreshTimer?.isActive ?? false) return;
      _refreshTimer = Timer(const Duration(milliseconds: 120), () {
        _refreshTimer = null;
        if (mounted) setState(() {});
      });
    });
  }

  @override
  void dispose() {
    _queueSub?.cancel();
    _progressSub?.cancel();
    _refreshTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.songIds.isEmpty
        ? const CollectionDownloadState(completed: 0, inProgress: false, progress: 0)
        : calculateCollectionDownloadState(
            songIds: widget.songIds,
            tasks: _downloadManager.queue,
            latestTaskProgress: _latestTaskProgress,
          );
    final done = widget.isFullyDownloaded || (widget.songIds.isNotEmpty && state.completed >= widget.songIds.length);

    if (state.inProgress) {
      return IconButton(
        tooltip: 'Cancel download — ${state.completed} of ${widget.songIds.length} done',
        onPressed: widget.onCancel,
        iconSize: widget.iconSize,
        icon: SizedBox(
          width: widget.iconSize,
          height: widget.iconSize,
          child: Stack(alignment: Alignment.center, children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: state.progress),
              duration: const Duration(milliseconds: 180),
              builder: (context, progress, _) => CircularProgressIndicator(
                value: progress,
                strokeWidth: 2.5,
                backgroundColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.2),
              ),
            ),
            Icon(Icons.stop_rounded, size: widget.iconSize * 0.52),
          ]),
        ),
      );
    }

    return IconButton(
      tooltip: done ? 'Downloaded — tap to remove' : 'Download ${widget.collectionLabel}',
      onPressed: widget.onPressed,
      iconSize: widget.iconSize,
      icon: Icon(
        done ? Icons.download_done_rounded : Icons.download_for_offline_outlined,
        color: done ? Colors.green : null,
      ),
    );
  }
}
