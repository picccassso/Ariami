import '../../models/download_task.dart';

const String interruptedDownloadPauseMessage =
    'Paused because server connection was lost';
const String appClosedDownloadPauseMessage = 'Paused because app was closed';
const String lifecycleDownloadPauseMessage =
    'Paused because app was interrupted';
const String backgroundHandoffPauseMessage =
    'Moving download to background service';

bool queueHasActiveDownloads(Iterable<DownloadTask> queue) => queue.any(
      (t) =>
          t.status == DownloadStatus.downloading ||
          t.status == DownloadStatus.pending ||
          t.status == DownloadStatus.paused,
    );

typedef SessionDownloadCounts = ({
  int completedSongs,
  int inProgressSongs,
  int totalSongs,
});

SessionDownloadCounts computeSessionDownloadCounts({
  required Iterable<DownloadTask> queue,
  required Set<String> sessionTaskIds,
  int? expectedTaskCount,
}) {
  var completed = 0;
  var inProgress = 0;
  for (final task in queue) {
    if (!sessionTaskIds.contains(task.id)) continue;
    switch (task.status) {
      case DownloadStatus.downloading:
      case DownloadStatus.pending:
      case DownloadStatus.paused:
        inProgress++;
      case DownloadStatus.completed:
        completed++;
      case DownloadStatus.failed:
      case DownloadStatus.cancelled:
        break;
    }
  }
  return (
    completedSongs: completed,
    inProgressSongs: inProgress,
    totalSongs: expectedTaskCount != null && expectedTaskCount > 0
        ? expectedTaskCount
        : completed + inProgress,
  );
}

double? computeSessionDownloadProgress({
  required List<DownloadTask> queue,
  required Set<String> sessionTaskIds,
  int? expectedTaskCount,
  Map<String, double> latestTaskProgress = const {},
}) {
  final counts = computeSessionDownloadCounts(
    queue: queue,
    sessionTaskIds: sessionTaskIds,
    expectedTaskCount: expectedTaskCount,
  );
  if (counts.inProgressSongs == 0 || counts.totalSongs <= 0) return null;

  var partial = 0.0;
  for (final task in queue) {
    if (!sessionTaskIds.contains(task.id)) continue;
    if (task.status == DownloadStatus.downloading ||
        task.status == DownloadStatus.paused) {
      partial += latestTaskProgress[task.id]?.clamp(0.0, 1.0) ?? task.progress;
    }
  }
  return ((counts.completedSongs + partial) / counts.totalSongs)
      .clamp(0.0, 1.0);
}

bool isInterruptedDownloadTask(DownloadTask task) =>
    task.status == DownloadStatus.paused &&
    (task.errorMessage == interruptedDownloadPauseMessage ||
        task.errorMessage == appClosedDownloadPauseMessage ||
        task.errorMessage == lifecycleDownloadPauseMessage);
