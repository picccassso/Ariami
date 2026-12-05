import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';

import 'wrapped_charts.dart';
import 'wrapped_palettes.dart';
import 'wrapped_ui.dart';

export 'wrapped_ui.dart' show wrappedTrackArtwork;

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

class WrappedShareCard extends StatelessWidget {
  const WrappedShareCard({
    super.key,
    required this.report,
    required this.kind,
    required this.palette,
    this.storyFormat = false,
  });

  static const double cardWidth = 360;
  static const double storyHeight = 640;

  final WrappedReport report;
  final WrappedShareCardKind kind;
  final WrappedPalette palette;
  final bool storyFormat;

  String get _yearText => '${report.year ?? DateTime.now().year}';

  @override
  Widget build(BuildContext context) {
    final yearText = _yearText;
    final shortYear = yearText.length >= 2 ? yearText.substring(yearText.length - 2) : yearText;

    return Container(
      width: cardWidth,
      height: storyFormat ? storyHeight : null,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: palette.gradient,
        borderRadius: BorderRadius.circular(storyFormat ? 20 : 14),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _MobilePosterBackdropPainter(
                palette: palette,
                kind: kind,
                auraColors: wrappedAuraColors(report, palette),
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
                    border: Border.all(color: palette.ink.withValues(alpha: 0.14)),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, storyFormat ? 30 : 18, 20, storyFormat ? 26 : 16),
            child: wrappedCol(
              [
                Row(
                  children: [
                    wrappedBrandTag('ARIAMI WRAPPED', palette),
                    const Spacer(),
                    wrappedPill(yearText,
                        bg: palette.cardSurface,
                        fg: palette.ink,
                        fontSize: 11.5,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        borderColor: palette.ink.withValues(alpha: 0.16)),
                  ],
                ),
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
                Divider(color: palette.ink.withValues(alpha: 0.16), height: 1),
                const SizedBox(height: 9),
                Row(
                  children: [
                    wrappedAppIcon(size: 17),
                    const SizedBox(width: 6),
                    Text('Ariami', style: WrappedType.heading(13, color: palette.ink)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: wrappedEllipsis(
                        '${formatWrappedDuration(report.pulse.totalListenedMs)} • ${formatWrappedNumber(report.pulse.totalPlays)} plays',
                        WrappedType.body(11, color: palette.mutedInk),
                        align: TextAlign.right,
                      ),
                    ),
                  ],
                ),
              ],
              size: storyFormat ? MainAxisSize.max : MainAxisSize.min,
            ),
          ),
        ],
      ),
    );
  }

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
    final topGenre =
        report.genreDna?.topSubGenres.firstOrNull?.name ?? report.genreDna?.families.firstOrNull?.name;

    return wrappedCol([
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: Text('MY TOP 5', style: WrappedType.poster(42, color: palette.ink))),
          if (topGenre != null)
            wrappedPill(topGenre,
                bg: palette.cardSurface,
                fg: palette.accent,
                fontSize: 10.5,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                borderColor: palette.ink.withValues(alpha: 0.14)),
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
                child: Text('${i + 1}',
                    style: WrappedType.poster(i == 0 ? 22 : 18,
                        color: i == 0 ? palette.accent : palette.mutedInk)),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: wrappedEllipsis(artists[i].name,
                    WrappedType.heading(i == 0 ? 16 : 13.5, color: palette.ink)),
              ),
              Text(formatWrappedDuration(artists[i].listenedMs),
                  style: WrappedType.heading(11.5,
                      color: i == 0 ? palette.accent : palette.mutedInk)),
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
          child: wrappedTrackRow(
            songs[i],
            titleColor: palette.ink,
            subtitleColor: palette.mutedInk,
            artSize: 26,
            artRadius: 4,
            titleSize: 12.5,
            subtitleSize: 10,
            gap: 8,
            leading: SizedBox(
              width: 20,
              child: Text('${i + 1}',
                  style: WrappedType.heading(12,
                      color: i == 0 ? palette.accent : palette.mutedInk)),
            ),
            trailing: Padding(
              padding: const EdgeInsets.only(left: 5),
              child: Text('${songs[i].plays}×',
                  style: WrappedType.heading(11.5, color: palette.accent)),
            ),
          ),
        ),
    ]);
  }

  Widget _barcode(int seed, Color color, double height) => SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _MobileBarcodePainter(seed: seed, color: color)),
      );

  Widget _festivalBody() {
    final artists = report.obsessions.topArtists;
    final headliner = artists.firstOrNull;
    final tiers = [
      (artists.skip(1).take(2), '   ★   ', WrappedType.poster(25, color: palette.ink), 14.0),
      (artists.skip(3).take(4), '  •  ', WrappedType.heading(15, color: palette.ink.withValues(alpha: 0.9)), 10.0),
      (artists.skip(7).take(3), '  /  ', WrappedType.body(11.5, color: palette.mutedInk), 7.0),
    ];

    return SizedBox(
      width: double.infinity,
      child: Column(
        children: [
          Text('ARIAMI FEST $_yearText', style: WrappedType.kicker(palette.accent)),
          const SizedBox(height: 2),
          Text(
            '${report.pulse.activeDays} NIGHTS LIVE  /  ${formatWrappedDuration(report.pulse.totalListenedMs).toUpperCase()}',
            style: WrappedType.body(10.5, color: palette.mutedInk),
          ),
          const SizedBox(height: 14),
          if (headliner != null) ...[
            wrappedEllipsis(headliner.name.toUpperCase(),
                WrappedType.poster(48, color: palette.ink),
                maxLines: 2, align: TextAlign.center),
            const SizedBox(height: 3),
            Text('MAIN STAGE HEADLINER  (${formatWrappedDuration(headliner.listenedMs)})',
                style: WrappedType.heading(10.5, color: palette.accent)),
          ],
          for (final (list, sep, style, gap) in tiers)
            if (list.isNotEmpty) ...[
              SizedBox(height: gap),
              Text(list.map((a) => a.name.toUpperCase()).join(sep),
                  textAlign: TextAlign.center, style: style),
            ],
          const SizedBox(height: 16),
          wrappedBox(
            color: palette.cardSurface,
            radius: 8,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            borderColor: palette.ink.withValues(alpha: 0.14),
            child: Column(
              children: [
                if (report.obsessions.topSongs.isNotEmpty)
                  wrappedEllipsis(
                    'ENCORE: "${report.obsessions.topSongs.first.title}" (${report.obsessions.topSongs.first.plays}×)',
                    WrappedType.heading(11.5, color: palette.accent),
                    align: TextAlign.center,
                  ),
                const SizedBox(height: 7),
                _barcode(report.pulse.totalPlays + report.pulse.uniqueSongs,
                    palette.ink.withValues(alpha: 0.72), 22),
                const SizedBox(height: 3),
                Text('ADMIT ONE  •  ${report.archetype.title.toUpperCase()}',
                    style: WrappedType.body(9.5, color: palette.mutedInk)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _receiptBody() {
    final songs = report.obsessions.topSongs.take(5).toList();
    Widget line(String left, String right, {bool accent = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 4.5),
          child: Row(
            children: [
              Expanded(
                child: wrappedEllipsis(
                  left,
                  WrappedType.body(11.5,
                      color: accent ? palette.accent : palette.ink,
                      weight: accent ? FontWeight.w700 : FontWeight.w500),
                ),
              ),
              const SizedBox(width: 8),
              Text(right,
                  style: WrappedType.heading(12, color: accent ? palette.accent : palette.ink)),
            ],
          ),
        );

    final dashed = LayoutBuilder(
      builder: (_, c) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: List.generate(
          (c.maxWidth / 7).floor(),
          (_) => Container(width: 4, height: 1, color: palette.ink.withValues(alpha: 0.28)),
        ),
      ),
    );

    return wrappedBox(
      color: palette.cardSurface,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      borderColor: palette.ink.withValues(alpha: 0.16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('ARIAMI RECORD SHOP',
              textAlign: TextAlign.center, style: WrappedType.poster(26, color: palette.ink)),
          Text('ORDER #$_yearText  •  ${formatWrappedNumber(report.pulse.uniqueSongs)} TRACKS',
              textAlign: TextAlign.center, style: WrappedType.body(10, color: palette.mutedInk)),
          const SizedBox(height: 8),
          dashed,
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
            line('0${i + 1}  ${songs[i].title} — ${songs[i].artist}', '${songs[i].plays}×'),
          const SizedBox(height: 5),
          dashed,
          const SizedBox(height: 7),
          if (report.obsessions.topArtists.isNotEmpty)
            line('HEADLINER', report.obsessions.topArtists.first.name.toUpperCase()),
          if (report.circadian != null)
            line('PEAK HOUR', formatWrappedHour(report.circadian!.peakHour)),
          line('TOTAL TIME', formatWrappedDuration(report.pulse.totalListenedMs).toUpperCase(),
              accent: true),
          const SizedBox(height: 7),
          _barcode(report.pulse.totalListenedMs ^ 0x5A17, palette.ink.withValues(alpha: 0.78), 24),
          const SizedBox(height: 4),
          Text('THANK YOU FOR LISTENING ON ARIAMI',
              textAlign: TextAlign.center, style: WrappedType.body(9, color: palette.mutedInk)),
        ],
      ),
    );
  }

  Widget _archetypeBody() {
    final arch = report.archetype;
    final topTrack = arch.featuredTrack ?? report.obsessions.topSongs.firstOrNull;
    return wrappedCol([
      wrappedArchetypeHeader(
        arch,
        palette,
        kicker: Text('Musical Archetype', style: WrappedType.heading(12.5, color: palette.accent)),
        titleSize: 44,
        bodySize: 13,
        bodyGap: 8,
      ),
      if (report.genreDna != null) ...[
        const SizedBox(height: 12),
        WrappedGenreDnaBar(families: report.genreDna!.families, height: 12),
      ],
      if (topTrack != null) ...[
        const SizedBox(height: 12),
        wrappedBox(
          color: palette.cardSurface,
          padding: const EdgeInsets.all(10),
          radius: 8,
          child: wrappedTrackRow(topTrack,
              titleColor: palette.ink,
              subtitleColor: palette.mutedInk,
              artRadius: 4,
              titleSize: 13.5,
              tag: 'Signature Anthem',
              tagColor: palette.accent),
        ),
      ],
    ]);
  }

  Widget _genreBody() {
    final dna = report.genreDna;
    if (dna == null) {
      return Text('Tag genre metadata to unlock Genre DNA.',
          style: WrappedType.body(13.5, color: palette.mutedInk));
    }
    return wrappedCol([
      wrappedGenreRangeHeader(dna, palette, label: 'Genre DNA'),
      Text('${dna.diversityTier} • ${dna.uniqueGenreCount} sub-genres',
          style: WrappedType.body(12, color: palette.mutedInk)),
      const SizedBox(height: 12),
      WrappedGenreDnaBar(families: dna.families, height: 15),
      const SizedBox(height: 12),
      for (final sub in dna.topSubGenres.take(5))
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: wrappedCol([
            Row(
              children: [
                wrappedDot(WrappedPalettes.genreColor(sub.family)),
                const SizedBox(width: 8),
                Expanded(child: Text(sub.name, style: WrappedType.heading(13.5, color: palette.ink))),
                Text('${(sub.share * 100).round()}%',
                    style: WrappedType.heading(13, color: palette.accent)),
              ],
            ),
            const SizedBox(height: 3),
            wrappedProgressBar(sub.share.clamp(0.04, 1.0),
                fill: WrappedPalettes.genreColor(sub.family),
                track: palette.ink.withValues(alpha: 0.1),
                height: 3.5),
          ]),
        ),
      if (dna.crossovers.isNotEmpty) ...[
        const SizedBox(height: 6),
        wrappedBox(
          color: palette.cardSurface,
          padding: const EdgeInsets.all(9),
          radius: 8,
          child: Text(
            'Wildest crossover: ${dna.crossovers.first.fromGenre} ↔ ${dna.crossovers.first.toGenre} (${dna.crossovers.first.transitions}×)',
            style: WrappedType.heading(11.5, color: palette.ink),
          ),
        ),
      ],
    ]);
  }

  Widget _seasonsBody() {
    final seasons = report.seasons;
    if (seasons == null) {
      return Text('Not enough timeline data yet.',
          style: WrappedType.body(13.5, color: palette.mutedInk));
    }
    return wrappedCol([
      Text('Musical Seasons', style: WrappedType.heading(12.5, color: palette.accent)),
      const SizedBox(height: 4),
      Text(seasons.headline ?? 'How your sound shifted all year',
          style: WrappedType.heading(18, color: palette.ink)),
      const SizedBox(height: 12),
      WrappedSeasonsRibbon(
          buckets: seasons.buckets, ink: palette.ink, mutedInk: palette.mutedInk, height: 120),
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
                    color: palette.cardSurface, borderRadius: BorderRadius.circular(8)),
                child: wrappedCol([
                  Text(s.label, style: WrappedType.heading(11, color: palette.accent)),
                  wrappedEllipsis(s.topSubGenre ?? s.topArtist ?? '—',
                      WrappedType.heading(13.5, color: palette.ink)),
                ]),
              ),
          ],
        ),
      ],
    ]);
  }

  Widget _circadianBody() {
    final circ = report.circadian;
    if (circ == null) {
      return Text('Not enough time-of-day data yet.',
          style: WrappedType.body(13.5, color: palette.mutedInk));
    }
    return wrappedCol([
      Text('24-Hour Taste Clock', style: WrappedType.heading(12.5, color: palette.accent)),
      const SizedBox(height: 10),
      Center(
        child: WrappedCircadianClock(
            circadian: circ, ink: palette.ink, mutedInk: palette.mutedInk, size: 156),
      ),
      const SizedBox(height: 12),
      wrappedCircadianRows(circ.windows,
          labelColor: palette.mutedInk, valueColor: palette.ink, pctColor: palette.accent),
    ]);
  }

  Widget _timeMachineBody() {
    final tm = report.timeMachine;
    if (tm == null) {
      return Text('Tag album release years to unlock Era DNA.',
          style: WrappedType.body(13.5, color: palette.mutedInk));
    }
    return wrappedCol([
      Text('Release-Era Time Machine', style: WrappedType.heading(12.5, color: palette.accent)),
      const SizedBox(height: 4),
      wrappedTimeMachineBlock(
        tm,
        yearColor: palette.ink,
        eraColor: palette.accent,
        accent: palette.accent,
        ink: palette.ink,
        mutedInk: palette.mutedInk,
        yearSize: 58,
        eraSize: 17,
        barHeight: 110,
      ),
    ]);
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
    drawRadialOrb(canvas, Offset(size.width * 0.88, size.height * 0.14), size.width * 0.55, c1, 0.24);
    drawRadialOrb(canvas, Offset(size.width * 0.12, size.height * 0.84), size.width * 0.5, c2, 0.2);

    final groove = Paint()
      ..color = palette.ink.withValues(alpha: 0.065)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final vinylCenter = Offset(size.width * 0.96, size.height * 0.08);
    for (var r = 42.0; r <= 178.0; r += 16.0) {
      canvas.drawCircle(vinylCenter, r, groove);
    }
    final dot = Paint()..color = palette.ink.withValues(alpha: 0.07);
    for (var row = 0; row < 5; row++) {
      for (var col = 0; col < 6; col++) {
        canvas.drawCircle(Offset(16.0 + col * 10.0, size.height - 82.0 + row * 10.0), 1.2, dot);
      }
    }
    final tp = TextPainter(
      text: TextSpan(
        text: "'$shortYear",
        style: WrappedType.poster(136, color: palette.ink.withValues(alpha: 0.055)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(size.width - tp.width + 10, size.height - tp.height - 22));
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
    for (var x = 0.0; x < size.width;) {
      final barW = 1.1 + rng.nextInt(3);
      final gap = 1.3 + rng.nextInt(3) * 0.85;
      if (x + barW <= size.width) canvas.drawRect(Rect.fromLTWH(x, 0, barW, size.height), paint);
      x += barW + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _MobileBarcodePainter old) =>
      old.seed != seed || old.color != color;
}
