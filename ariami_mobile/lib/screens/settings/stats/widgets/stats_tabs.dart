import 'package:ariami_core/ariami_core.dart' show ListeningPeriodStats;
import 'package:flutter/material.dart';

import '../../../../models/album_stats.dart';
import '../../../../models/api_models.dart';
import '../../../../models/artist_stats.dart';
import '../../../../models/song_stats.dart';
import '../../../../services/stats/period_stats_loader.dart';
import '../../../../services/stats/stats_artwork_resolver.dart';
import '../../../../services/stats/streaming_stats_service.dart';
import '../../../../widgets/settings/settings_header.dart';
import 'stats_list_items.dart';
import 'stats_status_views.dart';

const _listBottomInset = 240.0;

Widget _rankedListView({
  required String title,
  required int itemCount,
  required Widget Function(BuildContext, int) itemBuilder,
}) =>
    ListView.builder(
      padding: const EdgeInsets.only(bottom: _listBottomInset),
      itemCount: itemCount + 1,
      itemBuilder: (context, index) => index == 0
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [SettingsHeader(title), const SizedBox(height: 8)],
            )
          : itemBuilder(context, index - 1),
    );

Widget _statusListView(String title, Widget status) => ListView(
      padding: const EdgeInsets.only(bottom: _listBottomInset),
      children: [SettingsHeader(title), const SizedBox(height: 8), status],
    );

Widget _streamTab<T>({
  required Stream<List<T>> stream,
  required String title,
  required String emptyText,
  required Widget Function(T stat, int rank) itemBuilder,
}) =>
    StreamBuilder<List<T>>(
      stream: stream,
      builder: (_, snap) {
        if (snap.hasError) return _statusListView(title, const StatsErrorState());
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return _statusListView(title, const StatsLoadingState());
        }
        final stats = snap.data;
        if (stats == null || stats.isEmpty) {
          return _statusListView(title, StatsEmptyState(emptyText));
        }
        return _rankedListView(
          title: title,
          itemCount: stats.length,
          itemBuilder: (_, i) => itemBuilder(stats[i], i + 1),
        );
      },
    );

class StatsTracksTab extends StatelessWidget {
  const StatsTracksTab({super.key, required this.statsService, required this.artworkResolver});

  final StreamingStatsService statsService;
  final StatsArtworkResolver artworkResolver;

  @override
  Widget build(BuildContext context) => _streamTab<SongStats>(
        stream: statsService.topSongsStream,
        title: 'Top songs',
        emptyText: 'No stats yet. Start listening to see your top songs!',
        itemBuilder: (s, rank) => TopSongTile(stat: s, rank: rank, artworkResolver: artworkResolver),
      );
}

class StatsArtistsTab extends StatelessWidget {
  const StatsArtistsTab({
    super.key,
    required this.statsService,
    required this.creditedArtists,
    required this.artworkResolver,
  });

  final StreamingStatsService statsService;
  final List<ArtistStats>? creditedArtists;
  final StatsArtworkResolver artworkResolver;

  @override
  Widget build(BuildContext context) {
    const emptyText = 'No stats yet. Start listening to see your top artists!';
    final credited = creditedArtists;
    if (credited != null) {
      return credited.isEmpty
          ? _statusListView('Top artists', const StatsEmptyState(emptyText))
          : _rankedListView(
              title: 'Top artists',
              itemCount: credited.length,
              itemBuilder: (_, i) =>
                  TopArtistTile(stat: credited[i], rank: i + 1, artworkResolver: artworkResolver),
            );
    }
    return _streamTab<ArtistStats>(
      stream: statsService.topArtistsStream,
      title: 'Top artists',
      emptyText: emptyText,
      itemBuilder: (a, rank) => TopArtistTile(stat: a, rank: rank, artworkResolver: artworkResolver),
    );
  }
}

class StatsAlbumsTab extends StatelessWidget {
  const StatsAlbumsTab({
    super.key,
    required this.statsService,
    required this.artworkResolver,
    required this.albumsById,
  });

  final StreamingStatsService statsService;
  final StatsArtworkResolver artworkResolver;
  final Map<String, AlbumModel> albumsById;

  @override
  Widget build(BuildContext context) => _streamTab<AlbumStats>(
        stream: statsService.topAlbumsStream,
        title: 'Top albums',
        emptyText: 'No stats yet. Start listening to see your top albums!',
        itemBuilder: (a, rank) =>
            TopAlbumTile(stat: a, rank: rank, artworkResolver: artworkResolver, albumsById: albumsById),
      );
}

class StatsPeriodTab extends StatefulWidget {
  const StatsPeriodTab({
    super.key,
    required this.tab,
    required this.loading,
    required this.unavailable,
    required this.stats,
    required this.artworkResolver,
    required this.albumsById,
  });

  final int tab;
  final bool loading;
  final bool unavailable;
  final ListeningPeriodStats? stats;
  final StatsArtworkResolver artworkResolver;
  final Map<String, AlbumModel> albumsById;

  @override
  State<StatsPeriodTab> createState() => _StatsPeriodTabState();
}

class _StatsPeriodTabState extends State<StatsPeriodTab> {
  ListeningPeriodStats? _adaptedFor;
  List<SongStats> _songs = const [];
  List<ArtistStats> _artists = const [];
  List<AlbumStats> _albums = const [];

  void _ensureAdapted(ListeningPeriodStats stats) {
    if (identical(_adaptedFor, stats)) return;
    _adaptedFor = stats;
    switch (widget.tab) {
      case 1:
        _artists = artistStatsFromCredited(stats.artists, songStatsFromRollups(stats.songs));
      case 2:
        _albums = albumStatsFromRollups(stats.albums);
      default:
        _songs = songStatsFromRollups(stats.songs);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.loading && widget.stats == null) return const StatsLoadingState();
    if (widget.unavailable) {
      return const StatsEmptyState(
        'Stats for this period need a connection to your server '
        '(and a server that supports period stats).',
        icon: Icons.cloud_off_rounded,
      );
    }
    final periodStats = widget.stats;
    if (periodStats == null) return const StatsLoadingState();
    _ensureAdapted(periodStats);

    final (title, count) = switch (widget.tab) {
      1 => ('Top artists', _artists.length),
      2 => ('Top albums', _albums.length),
      _ => ('Top songs', _songs.length),
    };
    if (count == 0) {
      return ListView(
        padding: const EdgeInsets.only(bottom: _listBottomInset),
        children: const [SizedBox(height: 40), StatsEmptyState('No listening in this period yet.')],
      );
    }

    return _rankedListView(
      title: title,
      itemCount: count,
      itemBuilder: (_, i) => switch (widget.tab) {
        1 => TopArtistTile(stat: _artists[i], rank: i + 1, artworkResolver: widget.artworkResolver),
        2 => TopAlbumTile(
            stat: _albums[i],
            rank: i + 1,
            artworkResolver: widget.artworkResolver,
            albumsById: widget.albumsById,
          ),
        _ => TopSongTile(stat: _songs[i], rank: i + 1, artworkResolver: widget.artworkResolver),
      },
    );
  }
}
