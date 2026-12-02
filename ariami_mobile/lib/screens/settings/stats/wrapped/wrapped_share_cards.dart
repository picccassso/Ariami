import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';

import '../../../../utils/artwork_url.dart';
import '../../../../widgets/common/cached_artwork.dart';
import 'wrapped_charts.dart';
import 'wrapped_palettes.dart';

enum WrappedShareCardKind {
  archetype('Archetype'),
  genreDna('Genre DNA'),
  seasons('Seasons'),
  circadian('24h Clock'),
  timeMachine('Era DNA'),
  topPicks('Top Picks');

  const WrappedShareCardKind(this.label);
  final String label;
}

Widget wrappedTrackArtwork(WrappedTrackRef track, {double size = 42, double radius = 4}) {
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
  });

  static const double cardWidth = 360;

  final WrappedReport report;
  final WrappedShareCardKind kind;
  final WrappedPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: cardWidth,
      decoration: BoxDecoration(
        gradient: palette.gradient,
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -34,
            top: -34,
            child: Container(
              width: 145,
              height: 145,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: palette.accent.withValues(alpha: 0.14),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: palette.accent,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'ARIAMI WRAPPED',
                        style: WrappedType.heading(10.5, color: palette.onAccent),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      report.periodLabel.toUpperCase(),
                      style: WrappedType.heading(13.5, color: palette.ink),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _buildBody(),
                const SizedBox(height: 16),
                Divider(color: palette.ink.withValues(alpha: 0.16), height: 1),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      '${formatWrappedDuration(report.pulse.totalListenedMs)} · ${report.pulse.totalPlays} PLAYS',
                      style: WrappedType.heading(10.5, color: palette.mutedInk),
                    ),
                    const Spacer(),
                    Text('GENRE & ERA DNA',
                        style: WrappedType.kicker(palette.accent)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() => switch (kind) {
        WrappedShareCardKind.archetype => _archetypeBody(),
        WrappedShareCardKind.genreDna => _genreBody(),
        WrappedShareCardKind.seasons => _seasonsBody(),
        WrappedShareCardKind.circadian => _circadianBody(),
        WrappedShareCardKind.timeMachine => _timeMachineBody(),
        WrappedShareCardKind.topPicks => _topPicksBody(),
      };

  Widget _archetypeBody() {
    final arch = report.archetype;
    final topTrack = arch.featuredTrack ?? report.obsessions.topSongs.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('YOUR MUSICAL ARCHETYPE', style: WrappedType.kicker(palette.accent)),
        const SizedBox(height: 6),
        Text(
          arch.title.toUpperCase(),
          style: WrappedType.poster(44, color: palette.ink),
        ),
        const SizedBox(height: 8),
        Text(arch.tagline, style: WrappedType.body(13, color: palette.mutedInk)),
        const SizedBox(height: 14),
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
                child: Text(
                  trait,
                  style: WrappedType.heading(11.5, color: palette.ink),
                ),
              ),
          ],
        ),
        if (report.genreDna != null) ...[
          const SizedBox(height: 14),
          WrappedGenreDnaBar(families: report.genreDna!.families, height: 12),
        ],
        if (topTrack != null) ...[
          const SizedBox(height: 14),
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
                      Text('ANTHEM', style: WrappedType.kicker(palette.accent)),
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
        Text('GENRE DNA & SPECTRUM', style: WrappedType.kicker(palette.accent)),
        const SizedBox(height: 4),
        Text(
          dna.families.first.name.toUpperCase(),
          style: WrappedType.poster(42, color: palette.ink),
        ),
        Text(
          '${dna.diversityTier} · ${dna.uniqueGenreCount} sub-genres',
          style: WrappedType.body(12.5, color: palette.mutedInk),
        ),
        const SizedBox(height: 12),
        WrappedGenreDnaBar(families: dna.families, height: 15),
        const SizedBox(height: 12),
        for (final sub in dna.topSubGenres.take(5))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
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
                      style: WrappedType.heading(14, color: palette.ink)),
                ),
                Text('${(sub.share * 100).round()}%',
                    style: WrappedType.heading(13.5, color: palette.accent)),
              ],
            ),
          ),
        if (dna.crossovers.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: palette.cardSurface,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'CROSSOVER: ${dna.crossovers.first.fromGenre} ↔ ${dna.crossovers.first.toGenre} (${dna.crossovers.first.transitions}×)',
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
        Text('MUSICAL SEASONS', style: WrappedType.kicker(palette.accent)),
        const SizedBox(height: 6),
        Text(
          seasons.headline ?? 'HOW YOUR SOUND EVOLVED',
          style: WrappedType.heading(18, color: palette.ink),
        ),
        const SizedBox(height: 14),
        WrappedSeasonsRibbon(
          buckets: seasons.buckets,
          ink: palette.ink,
          mutedInk: palette.mutedInk,
          height: 124,
        ),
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
        Text('CIRCADIAN SOUNDTRACK', style: WrappedType.kicker(palette.accent)),
        const SizedBox(height: 10),
        Center(
          child: WrappedCircadianClock(
            circadian: circ,
            ink: palette.ink,
            mutedInk: palette.mutedInk,
            size: 158,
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
        Text('RELEASE-ERA TIME MACHINE',
            style: WrappedType.kicker(palette.accent)),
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

  Widget _topPicksBody() {
    final obs = report.obsessions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('TOP OBSESSIONS', style: WrappedType.kicker(palette.accent)),
        const SizedBox(height: 8),
        for (var i = 0; i < obs.topArtists.take(3).length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                Text('#${i + 1}',
                    style: WrappedType.poster(22, color: palette.accent)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    obs.topArtists[i].name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedType.heading(15, color: palette.ink),
                  ),
                ),
                Text(
                  formatWrappedDuration(obs.topArtists[i].listenedMs),
                  style: WrappedType.heading(12.5, color: palette.mutedInk),
                ),
              ],
            ),
          ),
        const SizedBox(height: 6),
        Divider(color: palette.ink.withValues(alpha: 0.16), height: 1),
        const SizedBox(height: 8),
        for (var i = 0; i < obs.topSongs.take(3).length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                wrappedTrackArtwork(obs.topSongs[i], size: 30),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        obs.topSongs[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.heading(13.5, color: palette.ink),
                      ),
                      Text(
                        obs.topSongs[i].artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.body(11, color: palette.mutedInk),
                      ),
                    ],
                  ),
                ),
                Text('${obs.topSongs[i].plays}×',
                    style: WrappedType.heading(12.5, color: palette.accent)),
              ],
            ),
          ),
      ],
    );
  }
}
