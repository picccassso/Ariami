import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';

import '../../../../services/player_api_client.dart';
import '../../../artwork.dart';
import 'wrapped_interactive_slides.dart';
import 'wrapped_palettes.dart';

// ---------------------------------------------------------------------------
// GAME A: THIS OR THAT — 2026 SONG SHOWDOWN (3-ROUND BRACKET!)
// ---------------------------------------------------------------------------
class WrappedShowdownSlide extends StatefulWidget {
  const WrappedShowdownSlide({
    super.key,
    required this.report,
    required this.palette,
    required this.client,
    required this.onPreviewTrack,
    required this.onResolved,
  });

  final WrappedReport report;
  final WrappedPalette palette;
  final PlayerApiClient? client;
  final WrappedPreviewCallback onPreviewTrack;
  final VoidCallback onResolved;

  @override
  State<WrappedShowdownSlide> createState() => _WrappedShowdownSlideState();
}

class _WrappedShowdownSlideState extends State<WrappedShowdownSlide> {
  late final List<WrappedTrackRef> _contenders;
  WrappedTrackRef? _semi1Winner;
  WrappedTrackRef? _semi2Winner;
  WrappedTrackRef? _champion;

  @override
  void initState() {
    super.initState();
    final songs = widget.report.obsessions.topSongs;
    final picked = <WrappedTrackRef>[];
    final seenArtists = <String>{};
    // Prefer 4 distinct artists from top 12 for spicy matchups.
    for (final s in songs.take(12)) {
      if (seenArtists.add(s.artist.toLowerCase())) {
        picked.add(s);
        if (picked.length == 4) break;
      }
    }
    for (final s in songs) {
      if (picked.length == 4) break;
      if (!picked.any((x) => x.songId == s.songId)) picked.add(s);
    }
    _contenders = picked;
  }

  int get _round => _semi1Winner == null
      ? 1
      : _semi2Winner == null
          ? 2
          : _champion == null
              ? 3
              : 4;

  (WrappedTrackRef, WrappedTrackRef) get _currentPair => switch (_round) {
        1 => (_contenders[0], _contenders[1]),
        2 => (_contenders[2], _contenders[3]),
        _ => (_semi1Winner!, _semi2Winner!),
      };

  void _vote(WrappedTrackRef choice) {
    var crowned = false;
    setState(() {
      if (_semi1Winner == null) {
        _semi1Winner = choice;
      } else if (_semi2Winner == null) {
        _semi2Winner = choice;
      } else if (_champion == null) {
        _champion = choice;
        crowned = true;
        widget.onResolved();
      }
    });
    if (crowned && choice.isPlayable) widget.onPreviewTrack(choice);
  }

  void _rematch() => setState(() {
        _semi1Winner = null;
        _semi2Winner = null;
        _champion = null;
      });

  @override
  Widget build(BuildContext context) {
    if (_contenders.length < 4) return const SizedBox.shrink();
    final p = widget.palette;

    if (_champion != null) {
      final champ = _champion!;
      final topSong = widget.report.obsessions.topSongs.first;
      final statsAgree = champ.songId == topSong.songId;

      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: p.accent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'YOUR CROWNED CHAMPION',
                  style: WrappedType.heading(11.5, color: p.onAccent),
                ),
              ),
              const SizedBox(height: 16),
              Center(
                child: Artwork(
                  client: widget.client,
                  albumId: champ.albumId,
                  songId: champ.songId,
                  size: 146,
                  borderRadius: 14,
                ),
              ),
              const SizedBox(height: 16),
              Text(champ.title, style: WrappedType.poster(42, color: p.ink)),
              Text(champ.artist, style: WrappedType.heading(17, color: p.mutedInk)),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(
                  statsAgree
                      ? 'Your heart and your speakers agree — ${formatWrappedNumber(champ.plays)} plays put this at #1 all year.'
                      : 'Plot twist! Your heart crowned "${champ.title}" (${champ.plays}×), even though "${topSong.title}" had ${topSong.plays}× plays.',
                  style: WrappedType.body(13.5, color: p.ink),
                ),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: _rematch,
                style: TextButton.styleFrom(foregroundColor: p.accent),
                icon: const Icon(Icons.replay_rounded, size: 16),
                label: const Text('Play bracket again'),
              ),
            ],
          ),
        ),
      );
    }

    final (a, b) = _currentPair;
    final roundLabel = switch (_round) {
      1 => 'ROUND 1 OF 3 · SEMIFINAL A',
      2 => 'ROUND 2 OF 3 · SEMIFINAL B',
      _ => 'GRAND FINAL · PICK YOUR WINNER',
    };

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(roundLabel, style: WrappedType.heading(13, color: p.accent)),
            const SizedBox(height: 4),
            Text('This or That?', style: WrappedType.poster(48, color: p.ink)),
            Text(
              'Pick your favorite — or hit play to sample before deciding.',
              style: WrappedType.body(13, color: p.mutedInk),
            ),
            const SizedBox(height: 16),
            _contenderCard(p, a),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                  decoration: BoxDecoration(
                    color: p.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('VS', style: WrappedType.heading(12, color: p.onAccent)),
                ),
              ),
            ),
            _contenderCard(p, b),
          ],
        ),
      ),
    );
  }

  Widget _contenderCard(WrappedPalette p, WrappedTrackRef track) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => _vote(track),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.ink.withValues(alpha: 0.22)),
            ),
            child: Row(
              children: [
                Artwork(
                  client: widget.client,
                  albumId: track.albumId,
                  songId: track.songId,
                  size: 56,
                  borderRadius: 8,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.heading(16.5, color: p.ink),
                      ),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.body(12.5, color: p.mutedInk),
                      ),
                    ],
                  ),
                ),
                if (track.isPlayable)
                  IconButton(
                    onPressed: () => widget.onPreviewTrack(track),
                    tooltip: 'Sample track',
                    icon: Icon(
                      Icons.play_circle_fill_rounded,
                      color: p.accent,
                      size: 28,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// GAME B: SPIN THE 2026 VINYL ROULETTE WHEEL!
// ---------------------------------------------------------------------------
class WrappedSpinWheelSlide extends StatefulWidget {
  const WrappedSpinWheelSlide({
    super.key,
    required this.report,
    required this.palette,
    required this.client,
    required this.onPreviewTrack,
  });

  final WrappedReport report;
  final WrappedPalette palette;
  final PlayerApiClient? client;
  final WrappedPreviewCallback onPreviewTrack;

  @override
  State<WrappedSpinWheelSlide> createState() => _WrappedSpinWheelSlideState();
}

class _WrappedSpinWheelSlideState extends State<WrappedSpinWheelSlide>
    with SingleTickerProviderStateMixin {
  late final List<WrappedTrackRef> _slices;
  late final AnimationController _spinCtrl;
  final math.Random _rng = math.Random();
  double _startAngle = 0;
  double _endAngle = 0;
  int? _landedIndex;
  bool _spinning = false;

  @override
  void initState() {
    super.initState();
    final playable = widget.report.obsessions.topSongs
        .where((s) => s.isPlayable)
        .toList();
    final pool = playable.length >= 6
        ? playable
        : widget.report.obsessions.topSongs;
    // Spread across the top 25 so the wheel uncovers hidden gems too!
    final chosen = <WrappedTrackRef>[];
    final step = math.max(1, pool.length ~/ 6);
    for (var i = 0; i < pool.length && chosen.length < 6; i += step) {
      chosen.add(pool[i]);
    }
    for (final s in pool) {
      if (chosen.length == 6) break;
      if (!chosen.any((x) => x.songId == s.songId)) chosen.add(s);
    }
    _slices = chosen;

    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          final n = _slices.length;
          final sliceAngle = (math.pi * 2) / n;
          // Pointer sits at -pi/2 (12 o'clock). Find which slice is under it.
          final norm = (-_endAngle % (math.pi * 2) + math.pi * 2) % (math.pi * 2);
          final idx = (norm ~/ sliceAngle) % n;
          setState(() {
            _spinning = false;
            _landedIndex = idx;
          });
          final track = _slices[idx];
          if (track.isPlayable) widget.onPreviewTrack(track);
        }
      });
  }

  void _spin() {
    if (_spinning || _slices.isEmpty) return;
    _startAngle = _endAngle % (math.pi * 2);
    final extraTurns = (4 + _rng.nextInt(3)) * math.pi * 2;
    final offset = _rng.nextDouble() * math.pi * 2;
    _endAngle = _startAngle + extraTurns + offset;
    setState(() => _spinning = true);
    _spinCtrl.forward(from: 0);
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_slices.length < 3) return const SizedBox.shrink();
    final p = widget.palette;
    final landed = _landedIndex != null ? _slices[_landedIndex!] : null;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Text('Spin your ${widget.report.year ?? DateTime.now().year} roulette.',
                style: WrappedType.poster(40, color: p.ink)),
            const SizedBox(height: 3),
            Text(
              'Tap the vinyl to drop the needle on a surprise memory.',
              style: WrappedType.body(12.5, color: p.mutedInk),
            ),
            const SizedBox(height: 14),
            // Pointer triangle + spinning wheel
            SizedBox(
              width: 224,
              height: 236,
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: _spin,
                      child: AnimatedBuilder(
                        animation: _spinCtrl,
                        builder: (_, __) {
                          final eased = Curves.easeOutQuart.transform(_spinCtrl.value);
                          final angle = _startAngle + (_endAngle - _startAngle) * eased;
                          return Transform.rotate(
                            angle: angle,
                            child: CustomPaint(
                              size: const Size(216, 216),
                              painter: _VinylWheelPainter(
                                slices: _slices,
                                palette: p,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    child: Icon(
                      Icons.arrow_drop_down_rounded,
                      size: 38,
                      color: p.accent,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _spinning ? null : _spin,
              style: FilledButton.styleFrom(
                backgroundColor: p.accent,
                foregroundColor: p.onAccent,
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 11),
              ),
              icon: const Icon(Icons.casino_rounded, size: 18),
              label: Text(_spinning
                  ? 'Spinning…'
                  : landed == null
                      ? 'Spin the Wheel'
                      : 'Spin Again'),
            ),
            if (landed != null) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.accent.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    Artwork(
                      client: widget.client,
                      albumId: landed.albumId,
                      songId: landed.songId,
                      size: 46,
                      borderRadius: 6,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            landed.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WrappedType.heading(15, color: p.ink),
                          ),
                          Text(
                            '${landed.artist} • ${landed.plays} plays${landed.peakMonth != null ? ' • Peak ${formatWrappedMonth(landed.peakMonth)}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WrappedType.body(12, color: p.mutedInk),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _VinylWheelPainter extends CustomPainter {
  _VinylWheelPainter({required this.slices, required this.palette});

  final List<WrappedTrackRef> slices;
  final WrappedPalette palette;

  static const _sliceColors = [
    Color(0xFFFF5C8A),
    Color(0xFFFFD43B),
    Color(0xFF4CF4FF),
    Color(0xFFC5FF2E),
    Color(0xFFFF9233),
    Color(0xFFB388FF),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 4;
    final n = slices.length;
    final sweep = (math.pi * 2) / n;

    for (var i = 0; i < n; i++) {
      final start = -math.pi / 2 + i * sweep;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        true,
        Paint()..color = _sliceColors[i % _sliceColors.length],
      );
      // Slice divider
      canvas.drawLine(
        center,
        Offset(
          center.dx + math.cos(start) * radius,
          center.dy + math.sin(start) * radius,
        ),
        Paint()
          ..color = const Color(0xFF101010)
          ..strokeWidth = 2,
      );

      // Rank label along slice
      final mid = start + sweep / 2;
      final tp = TextPainter(
        text: TextSpan(
          text: '#${i + 1}',
          style: WrappedType.poster(20, color: const Color(0xFF121212)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final lx = center.dx + math.cos(mid) * (radius * 0.65) - tp.width / 2;
      final ly = center.dy + math.sin(mid) * (radius * 0.65) - tp.height / 2;
      tp.paint(canvas, Offset(lx, ly));
    }

    // Vinyl grooves + rim
    final groove = Paint()
      ..color = Colors.black.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final frac in [0.42, 0.58, 0.74, 0.88]) {
      canvas.drawCircle(center, radius * frac, groove);
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = palette.ink.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );

    // Center spindle label
    canvas.drawCircle(center, 26, Paint()..color = const Color(0xFF141416));
    canvas.drawCircle(center, 7, Paint()..color = palette.accent);
  }

  @override
  bool shouldRepaint(covariant _VinylWheelPainter old) =>
      old.slices.length != slices.length;
}

// ---------------------------------------------------------------------------
// GAME C: 2026 MUSIC REPORT CARD + INTERACTIVE "DEFEND YOURSELF" CLAPBACK!
// ---------------------------------------------------------------------------
class WrappedReportCardSlide extends StatefulWidget {
  const WrappedReportCardSlide({
    super.key,
    required this.report,
    required this.palette,
  });

  final WrappedReport report;
  final WrappedPalette palette;

  @override
  State<WrappedReportCardSlide> createState() => _WrappedReportCardSlideState();
}

class _WrappedReportCardSlideState extends State<WrappedReportCardSlide> {
  int? _reactionIdx;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final r = widget.report;

    final topArtistShare = r.obsessions.topArtists.firstOrNull?.share ?? 0.0;
    final loyaltyGrade = topArtistShare >= 0.15
        ? ('S+', 'Ride or die')
        : topArtistShare >= 0.08
            ? ('A', 'Certified fan')
            : ('B', 'Free spirit');

    final div = r.genreDna?.diversityScore ?? 55;
    final rangeGrade = div >= 78
        ? ('S+', 'Zero boundaries')
        : div >= 55
            ? ('A', 'Healthy range')
            : ('B-', 'Knows what works');

    final peak = r.circadian?.peakHour ?? 18;
    final sleepGrade = (peak >= 22 || peak <= 4)
        ? ('D-', 'Certified vampire (${formatWrappedHour(peak)})')
        : (peak >= 5 && peak <= 10)
            ? ('A+', 'Morning person (${formatWrappedHour(peak)})')
            : ('B+', 'Balanced clock (${formatWrappedHour(peak)})');

    final binge = r.obsessions.repeatAnthemPeakDayPlays;
    final repeatGrade = binge >= 15
        ? ('F', 'Unhinged looper ($binge× in 1 day)')
        : binge >= 6
            ? ('C+', 'Mildly obsessed ($binge× in 1 day)')
            : ('A', 'Remarkable restraint');

    final grades = [
      ('Loyalty', loyaltyGrade.$1, loyaltyGrade.$2),
      ('Taste Range', rangeGrade.$1, rangeGrade.$2),
      ('Sleep Schedule', sleepGrade.$1, sleepGrade.$2),
      ('Repeat Control', repeatGrade.$1, repeatGrade.$2),
    ];

    final reactions = [
      ('No regrets', 'Honestly? Respect. Stand by your ${formatWrappedNumber(r.pulse.totalPlays)} plays.'),
      ('It was a phase', 'A ${formatWrappedDuration(r.pulse.totalListenedMs)} "phase" is called a lifestyle.'),
      ('Fair enough', 'Self-awareness is step one. Hitting replay is step two.'),
      ('Call my lawyer', 'We have the timestamps. Your case is looking rough.'),
    ];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your ${r.year ?? DateTime.now().year} Report Card.',
                style: WrappedType.poster(44, color: p.ink)),
            const SizedBox(height: 4),
            Text(
              'The stats are in. How do you plead?',
              style: WrappedType.body(13, color: p.mutedInk),
            ),
            const SizedBox(height: 14),
            for (final (subject, grade, note) in grades)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: p.accent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          grade,
                          style: WrappedType.poster(24, color: p.onAccent),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(subject,
                                style: WrappedType.heading(15, color: p.ink)),
                            Text(note,
                                style: WrappedType.body(12, color: p.mutedInk)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (var i = 0; i < reactions.length; i++)
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => setState(() => _reactionIdx = i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: _reactionIdx == i ? p.accent : p.cardSurface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _reactionIdx == i
                                ? p.accent
                                : p.ink.withValues(alpha: 0.22),
                          ),
                        ),
                        child: Text(
                          reactions[i].$1,
                          style: WrappedType.heading(
                            12.5,
                            color: _reactionIdx == i ? p.onAccent : p.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (_reactionIdx != null) ...[
              const SizedBox(height: 12),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                child: Container(
                  key: ValueKey(_reactionIdx),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.accent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: p.accent.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    reactions[_reactionIdx!].$2,
                    style: WrappedType.heading(14.5, color: p.ink),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SMART UNIQUE-TRACK SOUNDTRACK DJ (NO REPETITIVE SONGS ACROSS SLIDES!)
// ---------------------------------------------------------------------------
class WrappedSoundtrackDj {
  WrappedSoundtrackDj(WrappedReport report) {
    final seen = <String>{};
    final pool = <WrappedTrackRef>[];
    void addIfPlayable(WrappedTrackRef? t) {
      if (t != null && t.isPlayable && t.songId.isNotEmpty && seen.add(t.songId)) {
        pool.add(t);
      }
    }

    // Build an artist-diverse pool across Top 40 + genres + seasons + dayparts.
    final byArtistCount = <String, int>{};
    final secondary = <WrappedTrackRef>[];
    for (final s in report.obsessions.topSongs.take(40)) {
      if (!s.isPlayable) continue;
      final key = s.artist.toLowerCase();
      final count = byArtistCount[key] ?? 0;
      if (count == 0) {
        addIfPlayable(s);
        byArtistCount[key] = 1;
      } else {
        secondary.add(s);
      }
    }
    if (report.genreDna != null) {
      for (final f in report.genreDna!.families) {
        addIfPlayable(f.featuredTrack);
      }
      for (final sub in report.genreDna!.topSubGenres) {
        addIfPlayable(sub.featuredTrack);
      }
    }
    if (report.seasons != null) {
      for (final b in report.seasons!.buckets) {
        addIfPlayable(b.signatureTrack);
      }
    }
    if (report.circadian != null) {
      for (final w in report.circadian!.windows) {
        addIfPlayable(w.signatureTrack);
      }
    }
    for (final s in secondary) {
      addIfPlayable(s);
    }

    _pool = pool;
  }

  late final List<WrappedTrackRef> _pool;
  final Set<String> _usedIds = {};
  String? _lastArtist;
  int _cursor = 0;

  List<WrappedTrackRef> get allPlayable => _pool;

  /// Picks an unused track preferring [preferred], avoiding repeating the same
  /// song or back-to-back artist whenever possible.
  WrappedTrackRef? pick({
    List<WrappedTrackRef?> preferred = const [],
    bool allowReuse = false,
  }) {
    for (final cand in preferred) {
      if (cand == null || !cand.isPlayable || cand.songId.isEmpty) continue;
      if (allowReuse || !_usedIds.contains(cand.songId)) {
        _usedIds.add(cand.songId);
        _lastArtist = cand.artist.toLowerCase();
        return cand;
      }
    }
    // Prefer unused track from a different artist
    for (final cand in _pool) {
      if (!_usedIds.contains(cand.songId) &&
          cand.artist.toLowerCase() != _lastArtist) {
        _usedIds.add(cand.songId);
        _lastArtist = cand.artist.toLowerCase();
        return cand;
      }
    }
    // Any unused track
    for (final cand in _pool) {
      if (!_usedIds.contains(cand.songId)) {
        _usedIds.add(cand.songId);
        _lastArtist = cand.artist.toLowerCase();
        return cand;
      }
    }
    return nextAny();
  }

  /// Cycles to a fresh track when the user clicks "Next vibe".
  WrappedTrackRef? nextAny() {
    if (_pool.isEmpty) return null;
    final t = _pool[_cursor % _pool.length];
    _cursor++;
    _lastArtist = t.artist.toLowerCase();
    return t;
  }
}
