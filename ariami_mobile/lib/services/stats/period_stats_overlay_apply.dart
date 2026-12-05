import 'package:ariami_core/ariami_core.dart'
    show ListeningEvent, ListeningPeriodStats, overlayPeriodStatsWithPending;

ListeningPeriodStats applyPeriodStatsOverlay({
  required ListeningPeriodStats? base,
  required List<ListeningEvent> pending,
  required String fromDay,
  required String toDay,
  Set<String> excludeEventIds = const {},
}) =>
    overlayPeriodStatsWithPending(
      base: base,
      pending: pending,
      fromDay: fromDay,
      toDay: toDay,
      excludeEventIds: excludeEventIds,
    );

Set<String> excludeAckedPendingEventIds({
  required Set<String> ackedInFlightEventIds,
  required Iterable<ListeningEvent> pending,
}) =>
    ackedInFlightEventIds.isEmpty
        ? const {}
        : ackedInFlightEventIds.intersection({for (final e in pending) e.eventId});

ListeningPeriodStats buildDisplayedPeriodStats({
  required ListeningPeriodStats? base,
  required List<ListeningEvent> pending,
  required String fromDay,
  required String toDay,
  required Set<String> ackedInFlightEventIds,
}) =>
    applyPeriodStatsOverlay(
      base: base,
      pending: pending,
      fromDay: fromDay,
      toDay: toDay,
      excludeEventIds: excludeAckedPendingEventIds(
        ackedInFlightEventIds: ackedInFlightEventIds,
        pending: pending,
      ),
    );

bool periodStatsHasContent(ListeningPeriodStats? stats) =>
    stats != null &&
    (stats.totalPlays > 0 ||
        stats.totalListenedMs > 0 ||
        stats.songs.isNotEmpty ||
        stats.artists.isNotEmpty ||
        stats.albums.isNotEmpty);
