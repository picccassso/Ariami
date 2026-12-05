import '../../models/repeat_mode.dart';

bool playerArtworkWrapEnabled({required RepeatMode repeatMode, required int queueLength}) =>
    repeatMode == RepeatMode.all && queueLength > 1;

int playerArtworkPageCount({required bool wrapEnabled, required int queueLength}) =>
    queueLength <= 0 ? 0 : (wrapEnabled ? queueLength + 2 : queueLength);

int playerArtworkQueueIndexToPageIndex({
  required int queueIndex,
  required bool wrapEnabled,
  required int queueLength,
}) =>
    queueLength <= 0
        ? 0
        : queueIndex.clamp(0, queueLength - 1) + (wrapEnabled ? 1 : 0);

int playerArtworkPageIndexToQueueIndex({
  required int pageIndex,
  required bool wrapEnabled,
  required int queueLength,
}) {
  if (queueLength <= 0) return 0;
  if (!wrapEnabled) return pageIndex.clamp(0, queueLength - 1);
  if (pageIndex == 0) return queueLength - 1;
  if (pageIndex == queueLength + 1) return 0;
  return (pageIndex - 1).clamp(0, queueLength - 1);
}

int playerArtworkAnimateTargetPageIndex({
  required int fromQueueIndex,
  required int toQueueIndex,
  required bool wrapEnabled,
  required int queueLength,
}) {
  if (!wrapEnabled || queueLength <= 1) {
    return playerArtworkQueueIndexToPageIndex(
      queueIndex: toQueueIndex,
      wrapEnabled: false,
      queueLength: queueLength,
    );
  }
  if (fromQueueIndex == queueLength - 1 && toQueueIndex == 0) return queueLength + 1;
  if (fromQueueIndex == 0 && toQueueIndex == queueLength - 1) return 0;
  return playerArtworkQueueIndexToPageIndex(
    queueIndex: toQueueIndex,
    wrapEnabled: true,
    queueLength: queueLength,
  );
}

bool playerArtworkIsSentinelPageIndex({
  required int pageIndex,
  required bool wrapEnabled,
  required int queueLength,
}) =>
    wrapEnabled && queueLength > 1 && (pageIndex == 0 || pageIndex == queueLength + 1);
