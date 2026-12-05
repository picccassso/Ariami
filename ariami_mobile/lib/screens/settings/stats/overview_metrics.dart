import 'package:ariami_core/ariami_core.dart' show ListeningPeriodStats;

import '../../../models/artist_stats.dart';
import '../../../services/stats/streaming_stats_service.dart';
import 'playtime_format.dart';

typedef OverviewMetric = ({String label, String value});

List<OverviewMetric> computeOverviewMetrics({
  required int tabIndex,
  required bool useAllTimeData,
  required ListeningPeriodStats? periodStats,
  required StreamingStatsService statsService,
  required List<ArtistStats>? creditedArtists,
  required PlaytimeFormat playtime,
}) {
  if (!useAllTimeData) {
    final (label, count) = switch (tabIndex) {
      1 => ('Artists', periodStats?.artists.length ?? 0),
      2 => ('Albums', periodStats?.albums.length ?? 0),
      _ => ('Songs', periodStats?.songs.length ?? 0),
    };
    return [
      (label: label, value: '$count'),
      (
        label: 'Playtime',
        value: playtime.formatPlaytime(
          Duration(milliseconds: periodStats?.totalListenedMs ?? 0),
        ),
      ),
      (label: 'Plays', value: '${periodStats?.totalPlays ?? 0}'),
    ];
  }

  if (tabIndex < 0 || tabIndex > 2) {
    playtime.lastTotalMs = 0;
    return const [
      (label: 'Songs', value: '0'),
      (label: 'Playtime', value: '0h'),
      (label: 'AVG', value: '0m'),
    ];
  }

  final avg = playtime.formatDurationShort(
    statsService.getAverageDailyTime().perActiveDay,
  );
  final (label, count, totalTime) = switch (tabIndex) {
    0 => () {
        final total = statsService.getTotalStats();
        return ('Songs', total.totalSongsPlayed, total.totalTimeStreamed);
      }(),
    1 => () {
        final credited = creditedArtists;
        if (credited != null) {
          return (
            'Artists',
            credited.length,
            statsService.getTotalStats().totalTimeStreamed,
          );
        }
        final artists = statsService.getTopArtists();
        return (
          'Artists',
          artists.length,
          artists.fold(Duration.zero, (s, a) => s + a.totalTime),
        );
      }(),
    _ => () {
        final albums = statsService.getTopAlbums();
        return (
          'Albums',
          albums.length,
          albums.fold(Duration.zero, (s, a) => s + a.totalTime),
        );
      }(),
  };

  return [
    (label: label, value: '$count'),
    (label: 'Playtime', value: playtime.formatPlaytime(totalTime)),
    (label: 'Avg daily', value: avg),
  ];
}
