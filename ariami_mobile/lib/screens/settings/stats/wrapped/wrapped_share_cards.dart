import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';

import '../../../../utils/artwork_url.dart';
import '../../../../widgets/common/cached_artwork.dart';
import 'wrapped_charts.dart';
import 'wrapped_palettes.dart';

enum WrappedShareCardKind {
  topPicks('Top 5'),
  festival('Festival'),
  receipt('Receipt'),
  archetype('Archetype'),
  genreDna('Genre DNA'),
  seasons('Seasons'),
  circadian('24h Clock'),
  timeMachine('Era DNA');

  const WrappedShareCardKind(this.label);
  final String label;
}

Widget wrappedTrackArtwork(
  WrappedTrackRef track, {
  double size = 42,
  double radius = 4,
}) {
  final art = resolveSongArtwork(songId: track.songId, albumId: track.albumId);
  return CachedArtwork(
    albumId: art.cacheId,
    artworkUrl: art.url,
    width: size,
    height: size,
    borderRadius: BorderRadius.circular(radius),
    sizeHint: ArtworkSizeHint.thumbnail,
    fallbackIcon: Icons.music_note_rounded,
    fallbackIconSize: size * 0.5,
  );
}

class WrappedShareCard extends StatelessWidget {
  const WrappedShareCard({
    super.key,
    required this.report,
    required this.kind,
    required this.palette,
    this.storyFormat = false,
  });

  static const double cardWidth = 360;
  static const double storyHeight = 640; // 9:16 at 360px -> 1080x1920 @3x

  final WrappedReport report;
  final WrappedShareCardKind kind;
  final WrappedPalette palette;
  final bool storyFormat;

  List<Color> _auraColors() {
    final dna = report.genreDna;
    if (dna != null && dna.families.isNotEmpty) {
      return [
        for (final f in dna.families.take(3)) WrappedPalettes.genreColor(f.name),
      ];
    }
    return [palette.accent, palette.secondary, palette.bgEnd];
  }

  @override
  Widget build(BuildContext context) {
    final yearText = '${report.year ?? DateTime.now().year}';
    final shortYear =
        yearText.length >= 2 ? yearText.substring(yearText.length - 2) : yearText;

    final inner = Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        storyFormat ? 30 : 18,
        20,
        storyFormat ? 26 : 16,
      ),
      child: Column(
        mainAxisSize: storyFormat ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildHeader(yearText),
          SizedBox(height: storyFormat ? 20 : 14),
          if (storyFormat)
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: _buildBody(),
                ),
              ),
            )
          else
            _buildBody(),
          SizedBox(height: storyFormat ? 18 : 14),
          _buildFooter(),
        ],
      ),
    );

    return Container(
      width: cardWidth,
      height: storyFormat ? storyHeight : null,
      decoration: BoxDecoration(
        gradient: palette.gradient,
        borderRadius: BorderRadius.circular(storyFormat ? 20 : 14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _MobilePosterBackdropPainter(
                palette: palette,
                kind: kind,
                auraColors: _auraColors(),
                shortYear: shortYear,
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(storyFormat ? 14 : 9),
                    border: Border.all(
                      color: palette.ink.withValues(alpha: 0.14),
                    ),
                  ),
                ),
              ),
            ),
          ),
          inner,
        ],
      ),
    );
  }

  Widget _buildHeader(String yearText) => Row(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(4, 3, 8, 3),
            decoration: BoxDecoration(
              color: palette.accent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image.asset(
                    'assets/Ariami_icon.png',
                    width: 16,
                    height: 16,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  'ARIAMI WRAPPED',
                  style: WrappedType.heading(10.5, color: palette.onAccent),
                ),
              ],
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: palette.cardSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: palette.ink.withValues(alpha: 0.16)),
            ),
            child: Text(
              yearText,
              style: WrappedType.heading(11.5, color: palette.ink),
            ),
          ),
        ],
      );

  Widget _buildFooter() => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Divider(color: palette.ink.withValues(alpha: 0.16), height: 1),
          const SizedBox(height: 9),
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.asset(
                  'assets/Ariami_icon.png',
                  width: 17,
                  height: 17,
                ),
              ),
              const SizedBox(width: 6),
              Text('Ariami', style: WrappedType.heading(13, color: palette.ink)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${formatWrappedDuration(report.pulse.totalListenedMs)} • ${formatWrappedNumber(report.pulse.totalPlays)} plays',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: WrappedType.body(11, color: palette.mutedInk),
                ),
              ),
            ],
          ),
        ],
      );

  Widget _buildBody() => switch (kind) {
        WrappedShareCardKind.topPicks => _topPicksBody(),
        WrappedShareCardKind.festival => _festivalBody(),
        WrappedShareCardKind.receipt => _receiptBody(),
        WrappedShareCardKind.archetype => _archetypeBody(),
        WrappedShareCardKind.genreDna => _genreBody(),
        WrappedShareCardKind.seasons => _seasonsBody(),
        WrappedShareCardKind.circadian => _circadianBody(),
        WrappedShareCardKind.timeMachine => _timeMachineBody(),
      };

  Widget _topPicksBody() {
    final obs = report.obsessions;
    final artists = obs.topArtists.take(5).toList();
    final songs = obs.topSongs.take(5).toList();
    final topGenre = report.genreDna?.topSubGenres.firstOrNull?.name ??
        report.genreDna?.families.firstOrNull?.name;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Text(
                'MY TOP 5',
                style: WrappedType.poster(42, color: palette.ink),
              ),
            ),
            if (topGenre != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: palette.cardSurface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: palette.ink.withValues(alpha: 0.14)),
                ),
                child: Text(
                  topGenre,
                  style: WrappedType.heading(10.5, color: palette.accent),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text('Top Artists', style: WrappedType.heading(11.5, color: palette.accent)),
        const SizedBox(height: 5),
        for (var i = 0; i < artists.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    '${i + 1}',
                    style: WrappedType.poster(
                      i == 0 ? 22 : 18,
                      color: i == 0 ? palette.accent : palette.mutedInk,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    artists[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedType.heading(
                      i == 0 ? 16 : 13.5,
                      color: palette.ink,
                    ),
                  ),
                ),
                Text(
                  formatWrappedDuration(artists[i].listenedMs),
                  style: WrappedType.heading(
                    11.5,
                    color: i == 0 ? palette.accent : palette.mutedInk,
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 7),
        Divider(color: palette.ink.withValues(alpha: 0.14), height: 1),
        const SizedBox(height: 8),
        Text('Top Songs', style: WrappedType.heading(11.5, color: palette.accent)),
        const SizedBox(height: 5),
        for (var i = 0; i < songs.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 15,
                  child: Text(
                    '${i + 1}',
                    style: WrappedType.heading(
                      12,
                      color: i == 0 ? palette.accent : palette.mutedInk,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                wrappedTrackArtwork(songs[i], size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        songs[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.heading(12.5, color: palette.ink),
                      ),
                      Text(
                        songs[i].artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.body(10, color: palette.mutedInk),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '${songs[i].plays}×',
                  style: WrappedType.heading(11.5, color: palette.accent),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _festivalBody() {
    final artists = report.obsessions.topArtists;
    final headliner = artists.isNotEmpty ? artists[0] : null;
    final tier2 = artists.skip(1).take(2).toList();
    final tier3 = artists.skip(3).take(4).toList();
    final tier4 = artists.skip(7).take(3).toList();
    final yearText = '${report.year ?? DateTime.now().year}';

    return SizedBox(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text('ARIAMI FEST $yearText',
              style: WrappedType.kicker(palette.accent)),
          const SizedBox(height: 2),
          Text(
            '${report.pulse.activeDays} NIGHTS LIVE  /  ${formatWrappedDuration(report.pulse.totalListenedMs).toUpperCase()}',
            style: WrappedType.body(10.5, color: palette.mutedInk),
          ),
          const SizedBox(height: 14),
          if (headliner != null) ...[
            Text(
              headliner.name.toUpperCase(),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: WrappedType.poster(48, color: palette.ink),
            ),
            const SizedBox(height: 3),
            Text(
              'MAIN STAGE HEADLINER  (${formatWrappedDuration(headliner.listenedMs)})',
              style: WrappedType.heading(10.5, color: palette.accent),
            ),
          ],
          if (tier2.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              tier2.map((a) => a.name.toUpperCase()).join('   ★   '),
              textAlign: TextAlign.center,
              style: WrappedType.poster(25, color: palette.ink),
            ),
          ],
          if (tier3.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              tier3.map((a) => a.name.toUpperCase()).join('  •  '),
              textAlign: TextAlign.center,
              style: WrappedType.heading(15, color: palette.ink.withValues(alpha: 0.9)),
            ),
          ],
          if (tier4.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(
              tier4.map((a) => a.name.toUpperCase()).join('  /  '),
              textAlign: TextAlign.center,
              style: WrappedType.body(11.5, color: palette.mutedInk),
            ),
          ],
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: palette.cardSurface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.ink.withValues(alpha: 0.14)),
            ),
            child: Column(
              children: [
                if (report.obsessions.topSongs.isNotEmpty)
                  Text(
                    'ENCORE: "${report.obsessions.topSongs.first.title}" (${report.obsessions.topSongs.first.plays}×)',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedType.heading(11.5, color: palette.accent),
                  ),
                const SizedBox(height: 7),
                SizedBox(
                  height: 22,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _MobileBarcodePainter(
                      seed: report.pulse.totalPlays + report.pulse.uniqueSongs,
                      color: palette.ink.withValues(alpha: 0.72),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'ADMIT ONE  •  ${report.archetype.title.toUpperCase()}',
                  style: WrappedType.body(9.5, color: palette.mutedInk),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _receiptBody() {
    final songs = report.obsessions.topSongs.take(5).toList();
    final yearText = '${report.year ?? DateTime.now().year}';

    Widget lineItem(String left, String right, {bool accent = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 4.5),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  left,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: WrappedType.body(
                    11.5,
                    color: accent ? palette.accent : palette.ink,
                    weight: accent ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                right,
                style: WrappedType.heading(
                  12,
                  color: accent ? palette.accent : palette.ink,
                ),
              ),
            ],
          ),
        );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: palette.cardSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.ink.withValues(alpha: 0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('ARIAMI RECORD SHOP',
              textAlign: TextAlign.center,
              style: WrappedType.poster(26, color: palette.ink)),
          Text(
            'ORDER #$yearText  •  ${formatWrappedNumber(report.pulse.uniqueSongs)} TRACKS',
            textAlign: TextAlign.center,
            style: WrappedType.body(10, color: palette.mutedInk),
          ),
          const SizedBox(height: 8),
          _dashedRule(),
          const SizedBox(height: 7),
          Row(
            children: [
              Text('QTY  ITEM', style: WrappedType.heading(10, color: palette.accent)),
              const Spacer(),
              Text('PLAYS', style: WrappedType.heading(10, color: palette.accent)),
            ],
          ),
          const SizedBox(height: 5),
          for (var i = 0; i < songs.length; i++)
            lineItem(
              '0${i + 1}  ${songs[i].title} — ${songs[i].artist}',
              '${songs[i].plays}×',
            ),
          const SizedBox(height: 5),
          _dashedRule(),
          const SizedBox(height: 7),
          if (report.obsessions.topArtists.isNotEmpty)
            lineItem('HEADLINER', report.obsessions.topArtists.first.name.toUpperCase()),
          if (report.circadian != null)
            lineItem('PEAK HOUR', formatWrappedHour(report.circadian!.peakHour)),
          lineItem(
            'TOTAL TIME',
            formatWrappedDuration(report.pulse.totalListenedMs).toUpperCase(),
            accent: true,
          ),
          const SizedBox(height: 7),
          SizedBox(
            height: 24,
            child: CustomPaint(
              painter: _MobileBarcodePainter(
                seed: report.pulse.totalListenedMs ^ 0x5A17,
                color: palette.ink.withValues(alpha: 0.78),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'THANK YOU FOR LISTENING ON ARIAMI',
            textAlign: TextAlign.center,
            style: WrappedType.body(9, color: palette.mutedInk),
          ),
        ],
      ),
    );
  }

  Widget _dashedRule() => LayoutBuilder(
        builder: (_, c) {
          final count = (c.maxWidth / 7).floor();
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(
              count,
              (_) => Container(
                width: 4,
                height: 1,
                color: palette.ink.withValues(alpha: 0.28),
              ),
            ),
          );
        },
      );

  Widget _archetypeBody() {
    final arch = report.archetype;
    final topTrack = arch.featuredTrack ?? report.obsessions.topSongs.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Musical Archetype', style: WrappedType.heading(12.5, color: palette.accent)),
        const SizedBox(height: 4),
        Text(arch.title.toUpperCase(),
            style: WrappedType.poster(44, color: palette.ink)),
        const SizedBox(height: 8),
        Text(arch.tagline, style: WrappedType.body(13, color: palette.mutedInk)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final trait in arch.traits)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.cardSurface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: palette.ink.withValues(alpha: 0.16)),
                ),
                child: Text(trait,
                    style: WrappedType.heading(11.5, color: palette.ink)),
              ),
          ],
        ),
        if (report.genreDna != null) ...[
          const SizedBox(height: 12),
          WrappedGenreDnaBar(families: report.genreDna!.families, height: 12),
        ],
        if (topTrack != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: palette.cardSurface,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                wrappedTrackArtwork(topTrack, size: 40),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Signature Anthem',
                          style: WrappedType.heading(10.5, color: palette.accent)),
                      Text(
                        topTrack.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.heading(13.5, color: palette.ink),
                      ),
                      Text(
                        topTrack.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.body(11.5, color: palette.mutedInk),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _genreBody() {
    final dna = report.genreDna;
    if (dna == null) {
      return Text('Tag genre metadata to unlock Genre DNA.',
          style: WrappedType.body(13.5, color: palette.mutedInk));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Genre DNA', style: WrappedType.heading(12.5, color: palette.accent)),
                  const SizedBox(height: 4),
                  Text(dna.families.first.name.toUpperCase(),
                      style: WrappedType.poster(42, color: palette.ink)),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: palette.cardSurface,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Column(
                children: [
                  Text('${dna.diversityScore}',
                      style: WrappedType.poster(24, color: palette.accent)),
                  Text('RANGE', style: WrappedType.heading(9, color: palette.mutedInk)),
                ],
              ),
            ),
          ],
        ),
        Text('${dna.diversityTier} • ${dna.uniqueGenreCount} sub-genres',
            style: WrappedType.body(12, color: palette.mutedInk)),
        const SizedBox(height: 12),
        WrappedGenreDnaBar(families: dna.families, height: 15),
        const SizedBox(height: 12),
        for (final sub in dna.topSubGenres.take(5))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: WrappedPalettes.genreColor(sub.family),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(sub.name,
                          style: WrappedType.heading(13.5, color: palette.ink)),
                    ),
                    Text('${(sub.share * 100).round()}%',
                        style: WrappedType.heading(13, color: palette.accent)),
                  ],
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    minHeight: 3.5,
                    value: sub.share.clamp(0.04, 1.0),
                    backgroundColor: palette.ink.withValues(alpha: 0.1),
                    valueColor: AlwaysStoppedAnimation(
                      WrappedPalettes.genreColor(sub.family),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (dna.crossovers.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: palette.cardSurface,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Wildest crossover: ${dna.crossovers.first.fromGenre} ↔ ${dna.crossovers.first.toGenre} (${dna.crossovers.first.transitions}×)',
              style: WrappedType.heading(11.5, color: palette.ink),
            ),
          ),
        ],
      ],
    );
  }

  Widget _seasonsBody() {
    final seasons = report.seasons;
    if (seasons == null) {
      return Text('Not enough timeline data yet.',
          style: WrappedType.body(13.5, color: palette.mutedInk));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Musical Seasons', style: WrappedType.heading(12.5, color: palette.accent)),
        const SizedBox(height: 4),
        Text(seasons.headline ?? 'How your sound shifted all year',
            style: WrappedType.heading(18, color: palette.ink)),
        const SizedBox(height: 12),
        WrappedSeasonsRibbon(
          buckets: seasons.buckets,
          ink: palette.ink,
          mutedInk: palette.mutedInk,
          height: 120,
        ),
        if (seasons.seasons.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final s in seasons.seasons)
                Container(
                  width: 152,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: palette.cardSurface,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.label,
                          style: WrappedType.heading(11, color: palette.accent)),
                      Text(
                        s.topSubGenre ?? s.topArtist ?? '—',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.heading(13.5, color: palette.ink),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _circadianBody() {
    final circ = report.circadian;
    if (circ == null) {
      return Text('Not enough time-of-day data yet.',
          style: WrappedType.body(13.5, color: palette.mutedInk));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('24-Hour Taste Clock', style: WrappedType.heading(12.5, color: palette.accent)),
        const SizedBox(height: 10),
        Center(
          child: WrappedCircadianClock(
            circadian: circ,
            ink: palette.ink,
            mutedInk: palette.mutedInk,
            size: 156,
          ),
        ),
        const SizedBox(height: 12),
        for (final w in circ.windows)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              children: [
                SizedBox(
                  width: 78,
                  child: Text(w.label,
                      style: WrappedType.heading(12.5, color: palette.mutedInk)),
                ),
                Expanded(
                  child: Text(
                    w.topGenre ?? w.topArtist ?? '—',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedType.heading(13.5, color: palette.ink),
                  ),
                ),
                Text('${(w.share * 100).round()}%',
                    style: WrappedType.heading(12.5, color: palette.accent)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _timeMachineBody() {
    final tm = report.timeMachine;
    if (tm == null) {
      return Text('Tag album release years to unlock Era DNA.',
          style: WrappedType.body(13.5, color: palette.mutedInk));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Release-Era Time Machine',
            style: WrappedType.heading(12.5, color: palette.accent)),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text('${tm.medianYear}',
                style: WrappedType.poster(58, color: palette.ink)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(tm.eraLabel,
                  style: WrappedType.heading(17, color: palette.accent)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        WrappedDecadeBars(
          decades: tm.decades,
          accent: palette.accent,
          ink: palette.ink,
          mutedInk: palette.mutedInk,
          height: 110,
        ),
      ],
    );
  }
}

class _MobilePosterBackdropPainter extends CustomPainter {
  _MobilePosterBackdropPainter({
    required this.palette,
    required this.kind,
    required this.auraColors,
    required this.shortYear,
  });

  final WrappedPalette palette;
  final WrappedShareCardKind kind;
  final List<Color> auraColors;
  final String shortYear;

  @override
  void paint(Canvas canvas, Size size) {
    final c1 = auraColors.isNotEmpty ? auraColors[0] : palette.accent;
    final c2 = auraColors.length > 1 ? auraColors[1] : palette.secondary;
    final orb1 = Offset(size.width * 0.88, size.height * 0.14);
    canvas.drawCircle(
      orb1,
      size.width * 0.55,
      Paint()
        ..shader = RadialGradient(
          colors: [c1.withValues(alpha: 0.24), Colors.transparent],
        ).createShader(Rect.fromCircle(center: orb1, radius: size.width * 0.55)),
    );
    final orb2 = Offset(size.width * 0.12, size.height * 0.84);
    canvas.drawCircle(
      orb2,
      size.width * 0.5,
      Paint()
        ..shader = RadialGradient(
          colors: [c2.withValues(alpha: 0.2), Colors.transparent],
        ).createShader(Rect.fromCircle(center: orb2, radius: size.width * 0.5)),
    );

    final groovePaint = Paint()
      ..color = palette.ink.withValues(alpha: 0.065)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final vinylCenter = Offset(size.width * 0.96, size.height * 0.08);
    for (var r = 42.0; r <= 178.0; r += 16.0) {
      canvas.drawCircle(vinylCenter, r, groovePaint);
    }

    final dotPaint = Paint()..color = palette.ink.withValues(alpha: 0.07);
    for (var row = 0; row < 5; row++) {
      for (var col = 0; col < 6; col++) {
        canvas.drawCircle(
          Offset(16.0 + col * 10.0, size.height - 82.0 + row * 10.0),
          1.2,
          dotPaint,
        );
      }
    }

    final tp = TextPainter(
      text: TextSpan(
        text: "'$shortYear",
        style: WrappedType.poster(
          136,
          color: palette.ink.withValues(alpha: 0.055),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(size.width - tp.width + 10, size.height - tp.height - 22),
    );
  }

  @override
  bool shouldRepaint(covariant _MobilePosterBackdropPainter old) =>
      old.palette.id != palette.id || old.kind != kind;
}

class _MobileBarcodePainter extends CustomPainter {
  _MobileBarcodePainter({required this.seed, required this.color});

  final int seed;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(seed);
    final paint = Paint()..color = color;
    var x = 0.0;
    while (x < size.width) {
      final barW = 1.1 + rng.nextInt(3) * 1.0;
      final gap = 1.3 + rng.nextInt(3) * 0.85;
      if (x + barW <= size.width) {
        canvas.drawRect(Rect.fromLTWH(x, 0, barW, size.height), paint);
      }
      x += barW + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _MobileBarcodePainter old) =>
      old.seed != seed || old.color != color;
}
