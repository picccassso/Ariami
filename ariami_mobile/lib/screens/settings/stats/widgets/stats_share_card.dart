import 'package:flutter/material.dart';

import '../../../../models/album_stats.dart';
import '../../../../models/api_models.dart';
import '../../../../models/artist_stats.dart';
import '../../../../models/song_stats.dart';
import '../../../../services/stats/period_stats_loader.dart';
import '../../../../services/stats/stats_artwork_resolver.dart';
import '../../../../utils/constants.dart';
import '../../../../widgets/common/cached_artwork.dart';
import '../overview_metrics.dart';

enum StatsShareMode { tracks, artists, albums, combined }

enum StatsShareThemeMode { cover, dark, light }

class StatsShareSnapshot {
  const StatsShareSnapshot({
    required this.range,
    required this.songs,
    required this.artists,
    required this.albums,
    required this.metricsForTab,
    required this.artworkResolver,
    required this.albumsById,
  });

  final StatsRange range;
  final List<SongStats> songs;
  final List<ArtistStats> artists;
  final List<AlbumStats> albums;
  final List<OverviewMetric> Function(int tabIndex) metricsForTab;
  final StatsArtworkResolver artworkResolver;
  final Map<String, AlbumModel> albumsById;

  bool get hasData => songs.isNotEmpty || artists.isNotEmpty || albums.isNotEmpty;

  bool hasDataFor(StatsShareMode mode) => switch (mode) {
        StatsShareMode.tracks => songs.isNotEmpty,
        StatsShareMode.artists => artists.isNotEmpty,
        StatsShareMode.albums => albums.isNotEmpty,
        StatsShareMode.combined => hasData,
      };

  StatsArtworkIdentity? primaryArtworkFor(StatsShareMode mode) => switch (mode) {
        StatsShareMode.tracks => songs.isNotEmpty ? artworkResolver.forSong(songs.first) : null,
        StatsShareMode.artists => artists.isNotEmpty ? artworkResolver.forArtist(artists.first) : null,
        StatsShareMode.albums => albums.isNotEmpty ? artworkResolver.forAlbum(albums.first) : null,
        StatsShareMode.combined => songs.isNotEmpty
            ? artworkResolver.forSong(songs.first)
            : artists.isNotEmpty
                ? artworkResolver.forArtist(artists.first)
                : albums.isNotEmpty
                    ? artworkResolver.forAlbum(albums.first)
                    : null,
      };
}

class StatsShareCard extends StatelessWidget {
  const StatsShareCard({
    super.key,
    required this.snapshot,
    required this.mode,
    required this.limit,
    required this.colors,
  });

  static const double cardWidth = 380;

  final StatsShareSnapshot snapshot;
  final StatsShareMode mode;
  final int limit;
  final PlayerColors colors;

  Text _ellipsis(String text, TextStyle style) =>
      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);

  @override
  Widget build(BuildContext context) {
    final bounds = snapshot.range.bounds();
    final metrics = snapshot.metricsForTab(switch (mode) {
      StatsShareMode.artists => 1,
      StatsShareMode.albums => 2,
      StatsShareMode.tracks || StatsShareMode.combined => 0,
    });
    final category = switch (mode) {
      StatsShareMode.tracks => 'Top tracks',
      StatsShareMode.artists => 'Top artists',
      StatsShareMode.albums => 'Top albums',
      StatsShareMode.combined => 'Listening summary',
    };
    final footerDate = bounds == null
        ? 'All time'
        : (bounds.from == bounds.to ? bounds.from : '${bounds.from} → ${bounds.to}');
    final divider = Divider(height: 1, thickness: 1, color: colors.border);

    return Container(
      width: cardWidth,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: colors.groundGradient,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: colors.border),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _CardGlowPainter(colors))),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(category, style: AppTheme.heading(13, color: colors.textSecondary)),
                    const SizedBox(height: 6),
                    _ellipsis(snapshot.range.title(), AppTheme.display(36, color: colors.textPrimary)),
                  ],
                ),
              ),
              divider,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final m in metrics)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _ellipsis(m.value, AppTheme.display(28, color: colors.textPrimary)
                                .copyWith(fontFeatures: AppTheme.tabular)),
                            const SizedBox(height: 4),
                            _ellipsis(m.label, TextStyle(fontSize: 11.5, color: colors.textSecondary)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              divider,
              ConstrainedBox(constraints: const BoxConstraints(minHeight: 266), child: _buildBody()),
              divider,
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: Image.asset('assets/Ariami_icon.png', width: 16, height: 16),
                    ),
                    const SizedBox(width: 6),
                    Text('Ariami', style: AppTheme.heading(13, color: colors.textPrimary)),
                    const Spacer(),
                    Text(footerDate,
                        style: TextStyle(
                            fontSize: 11, color: colors.textSecondary, fontFeatures: AppTheme.tabular)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row({
    required int rank,
    required StatsArtworkIdentity artwork,
    required String title,
    required Widget trailing,
    String? subtitle,
    IconData fallbackIcon = Icons.album,
    double rankW = 22,
    double rankSize = 12,
    double artSize = 38,
    double gap = 10,
    double titleSize = 13,
    FontWeight titleWeight = FontWeight.w700,
    double subSize = 11,
    double trailingGap = 8,
  }) =>
      Row(
        children: [
          SizedBox(
            width: rankW,
            child: Text('$rank',
                style: TextStyle(
                  fontSize: rankSize,
                  fontWeight: FontWeight.w700,
                  color: colors.textSecondary,
                  fontFeatures: AppTheme.tabular,
                )),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.coverRadius),
            child: CachedArtwork(
              albumId: artwork.cacheId,
              artworkUrl: artwork.artworkUrl,
              width: artSize,
              height: artSize,
              fit: BoxFit.cover,
              fallbackIcon: fallbackIcon,
              fallbackIconSize: artSize * 0.5,
              sizeHint: ArtworkSizeHint.thumbnail,
            ),
          ),
          SizedBox(width: gap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ellipsis(title, TextStyle(fontSize: titleSize, fontWeight: titleWeight, color: colors.textPrimary)),
                if (subtitle != null)
                  _ellipsis(subtitle, TextStyle(fontSize: subSize, fontWeight: FontWeight.w500, color: colors.textSecondary)),
              ],
            ),
          ),
          SizedBox(width: trailingGap),
          trailing,
        ],
      );

  Widget _fullTrailing(int plays, String time) => Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('$plays ${plays == 1 ? 'play' : 'plays'}',
              style: TextStyle(
                  fontSize: 11.5, fontWeight: FontWeight.w600, color: colors.textPrimary, fontFeatures: AppTheme.tabular)),
          const SizedBox(height: 1),
          Text(time, style: TextStyle(fontSize: 10.5, color: colors.textSecondary, fontFeatures: AppTheme.tabular)),
        ],
      );

  Widget _singleSection<T>(List<T> items, String emptyText, Widget Function(T, int) builder) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text(emptyText, textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: colors.textSecondary)),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            builder(items[i], i + 1),
          ],
        ],
      ),
    );
  }

  Widget _buildBody() => switch (mode) {
        StatsShareMode.tracks => _singleSection(
            snapshot.songs.take(limit).toList(),
            'No tracks in this period',
            (s, rank) => _row(
              rank: rank,
              artwork: snapshot.artworkResolver.forSong(s),
              title: s.songTitle ?? 'Unknown Track',
              subtitle: s.songArtist ?? 'Unknown Artist',
              trailing: _fullTrailing(s.playCount, s.formattedTime),
            ),
          ),
        StatsShareMode.artists => _singleSection(
            snapshot.artists.take(limit).toList(),
            'No artists in this period',
            (a, rank) => _row(
              rank: rank,
              artwork: snapshot.artworkResolver.forArtist(a),
              fallbackIcon: Icons.person_rounded,
              title: a.artistName,
              subtitle: a.uniqueSongsCount > 0
                  ? '${a.uniqueSongsCount} ${a.uniqueSongsCount == 1 ? 'song' : 'songs'}'
                  : '${a.playCount} ${a.playCount == 1 ? 'play' : 'plays'}',
              trailing: _fullTrailing(a.playCount, a.formattedTime),
            ),
          ),
        StatsShareMode.albums => _singleSection(
            snapshot.albums.take(limit).toList(),
            'No albums in this period',
            (a, rank) => _row(
              rank: rank,
              artwork: snapshot.artworkResolver.forAlbum(a),
              title: a.albumName ?? snapshot.albumsById[a.albumId]?.title ?? 'Unknown Album',
              subtitle: a.albumArtist ?? snapshot.albumsById[a.albumId]?.artist ?? 'Unknown Artist',
              trailing: _fullTrailing(a.playCount, a.formattedTime),
            ),
          ),
        StatsShareMode.combined => _buildCombined(),
      };

  Widget _compactCol(String title, EdgeInsets padding, List<Widget> rows) => Expanded(
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppTheme.heading(13, color: colors.textSecondary)),
              const SizedBox(height: 8),
              for (var i = 0; i < rows.length; i++) ...[if (i > 0) const SizedBox(height: 7), rows[i]],
            ],
          ),
        ),
      );

  Widget _buildCombined() {
    final topSongs = snapshot.songs.take(5).toList();
    final topArtists = snapshot.artists.take(5).toList();
    final topAlbums = snapshot.albums.take(5).toList();

    Widget compactRow(int rank, StatsArtworkIdentity art, String label, int plays,
            {IconData fallback = Icons.album}) =>
        _row(
          rank: rank,
          rankW: 14,
          rankSize: 10.5,
          artwork: art,
          artSize: 24,
          gap: 6,
          title: label,
          titleSize: 11.5,
          titleWeight: FontWeight.w600,
          trailingGap: 4,
          fallbackIcon: fallback,
          trailing: Text('${plays}p',
              style: TextStyle(fontSize: 10.5, color: colors.textSecondary, fontFeatures: AppTheme.tabular)),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (topSongs.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Top tracks', style: AppTheme.heading(13, color: colors.textSecondary)),
                const SizedBox(height: 8),
                for (var i = 0; i < topSongs.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _row(
                    rank: i + 1,
                    rankW: 18,
                    rankSize: 11.5,
                    artwork: snapshot.artworkResolver.forSong(topSongs[i]),
                    artSize: 32,
                    gap: 8,
                    title: topSongs[i].songTitle ?? 'Unknown Track',
                    subtitle: topSongs[i].songArtist ?? 'Unknown Artist',
                    titleSize: 12.5,
                    subSize: 10.5,
                    trailing: Text(
                      '${topSongs[i].playCount}p · ${topSongs[i].formattedTime}',
                      style: TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w500, color: colors.textSecondary, fontFeatures: AppTheme.tabular),
                    ),
                  ),
                ],
              ],
            ),
          ),
        if (topArtists.isNotEmpty || topAlbums.isNotEmpty) ...[
          if (topSongs.isNotEmpty) Divider(height: 1, thickness: 1, color: colors.border),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _compactCol('Top artists', const EdgeInsets.fromLTRB(20, 14, 12, 14), [
                  for (var i = 0; i < topArtists.length; i++)
                    compactRow(i + 1, snapshot.artworkResolver.forArtist(topArtists[i]),
                        topArtists[i].artistName, topArtists[i].playCount,
                        fallback: Icons.person_rounded),
                ]),
                VerticalDivider(width: 1, thickness: 1, color: colors.border),
                _compactCol('Top albums', const EdgeInsets.fromLTRB(12, 14, 20, 14), [
                  for (var i = 0; i < topAlbums.length; i++)
                    compactRow(
                      i + 1,
                      snapshot.artworkResolver.forAlbum(topAlbums[i]),
                      topAlbums[i].albumName ?? snapshot.albumsById[topAlbums[i].albumId]?.title ?? 'Unknown Album',
                      topAlbums[i].playCount,
                    ),
                ]),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CardGlowPainter extends CustomPainter {
  const _CardGlowPainter(this.colors);

  final PlayerColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final radius = size.width * 0.85;
    for (final (center, color) in [(Offset.zero, colors.glowA), (Offset(size.width, size.height), colors.glowB)]) {
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0.12), color.withValues(alpha: 0)],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_CardGlowPainter old) => old.colors != colors;
}
