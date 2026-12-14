import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'wrapped_interactive_slides.dart';
import 'wrapped_palettes.dart';
import 'wrapped_ui.dart';

class WrappedShowdownSlide extends StatefulWidget {
  const WrappedShowdownSlide({
    super.key,
    required this.report,
    required this.palette,
    required this.onPreviewTrack,
    required this.onResolved,
  });

  final WrappedReport report;
  final WrappedPalette palette;
  final WrappedPreviewCallback onPreviewTrack;
  final VoidCallback onResolved;

  @override
  State<WrappedShowdownSlide> createState() => _WrappedShowdownSlideState();
}

class _WrappedShowdownSlideState extends State<WrappedShowdownSlide> {
  late final List<WrappedTrackRef> _contenders;
  WrappedTrackRef? _semi1Winner, _semi2Winner, _champion;

  @override
  void initState() {
    super.initState();
    final songs = widget.report.obsessions.topSongs;
    final picked = <WrappedTrackRef>[];
    final seenArtists = <String>{};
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

  void _vote(WrappedTrackRef choice) {
    HapticFeedback.mediumImpact();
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

  Widget _contenderCard(WrappedPalette p, WrappedTrackRef track) => GestureDetector(
        onTap: () => _vote(track),
        child: wrappedBox(
          color: p.cardSurface,
          padding: const EdgeInsets.all(11),
          radius: 13,
          borderColor: p.ink.withValues(alpha: 0.22),
          child: wrappedTrackRow(
            track,
            titleColor: p.ink,
            subtitleColor: p.mutedInk,
            artSize: 52,
            artRadius: 7,
            titleSize: 15.5,
            subtitleSize: 12,
            titleMaxLines: 2,
            gap: 11,
            trailing: track.isPlayable
                ? IconButton(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      widget.onPreviewTrack(track);
                    },
                    icon: Icon(Icons.play_circle_fill_rounded, color: p.accent, size: 27),
                  )
                : null,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_contenders.length < 4) return const SizedBox.shrink();
    final p = widget.palette;

    if (_champion != null) {
      final champ = _champion!;
      final topSong = widget.report.obsessions.topSongs.first;
      return wrappedSlide(wrappedCol([
        wrappedPill('YOUR CROWNED CHAMPION', bg: p.accent, fg: p.onAccent),
        const SizedBox(height: 14),
        Center(child: wrappedTrackArtwork(champ, size: 136, radius: 14)),
        const SizedBox(height: 14),
        Text(champ.title, style: WrappedType.poster(38, color: p.ink)),
        Text(champ.artist, style: WrappedType.heading(16, color: p.mutedInk)),
        const SizedBox(height: 10),
        wrappedBox(
          color: p.cardSurface,
          radius: 11,
          child: Text(
            champ.songId == topSong.songId
                ? 'Your heart and your speakers agree — ${formatWrappedNumber(champ.plays)} plays put this at #1 all year.'
                : 'Plot twist! Your heart crowned "${champ.title}" (${champ.plays}×), even though "${topSong.title}" had ${topSong.plays}× plays.',
            style: WrappedType.body(13, color: p.ink),
          ),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () => setState(() => _semi1Winner = _semi2Winner = _champion = null),
          style: TextButton.styleFrom(foregroundColor: p.accent),
          icon: const Icon(Icons.replay_rounded, size: 16),
          label: const Text('Play bracket again'),
        ),
      ]));
    }

    final (a, b) = switch (_round) {
      1 => (_contenders[0], _contenders[1]),
      2 => (_contenders[2], _contenders[3]),
      _ => (_semi1Winner!, _semi2Winner!),
    };
    final roundLabel = switch (_round) {
      1 => 'ROUND 1 OF 3 · SEMIFINAL A',
      2 => 'ROUND 2 OF 3 · SEMIFINAL B',
      _ => 'GRAND FINAL · PICK YOUR WINNER',
    };

    return wrappedSlide(wrappedCol([
      Text(roundLabel, style: WrappedType.heading(12.5, color: p.accent)),
      const SizedBox(height: 3),
      Text('This or That?', style: WrappedType.poster(44, color: p.ink)),
      Text('Tap your winner — or hit play to sample first.',
          style: WrappedType.body(12.5, color: p.mutedInk)),
      const SizedBox(height: 14),
      _contenderCard(p, a),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Center(
          child: wrappedPill('VS',
              bg: p.accent,
              fg: p.onAccent,
              fontSize: 11.5,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 3)),
        ),
      ),
      _contenderCard(p, b),
    ]));
  }
}

class WrappedSpinWheelSlide extends StatefulWidget {
  const WrappedSpinWheelSlide({
    super.key,
    required this.report,
    required this.palette,
    required this.onPreviewTrack,
  });

  final WrappedReport report;
  final WrappedPalette palette;
  final WrappedPreviewCallback onPreviewTrack;

  @override
  State<WrappedSpinWheelSlide> createState() => _WrappedSpinWheelSlideState();
}

class _WrappedSpinWheelSlideState extends State<WrappedSpinWheelSlide>
    with SingleTickerProviderStateMixin {
  late final List<WrappedTrackRef> _slices;
  late final AnimationController _spinCtrl;
  final _rng = math.Random();
  double _startAngle = 0, _endAngle = 0;
  int? _landedIndex;
  bool _spinning = false;

  @override
  void initState() {
    super.initState();
    final songs = widget.report.obsessions.topSongs;
    final playable = songs.where((s) => s.isPlayable).toList();
    final pool = playable.length >= 6 ? playable : songs;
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

    _spinCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))
      ..addStatusListener((status) {
        if (status != AnimationStatus.completed || !mounted) return;
        HapticFeedback.heavyImpact();
        final n = _slices.length;
        final norm = (-_endAngle % (math.pi * 2) + math.pi * 2) % (math.pi * 2);
        final idx = (norm ~/ ((math.pi * 2) / n)) % n;
        setState(() {
          _spinning = false;
          _landedIndex = idx;
        });
        if (_slices[idx].isPlayable) widget.onPreviewTrack(_slices[idx]);
      });
  }

  void _spin() {
    if (_spinning || _slices.isEmpty) return;
    HapticFeedback.mediumImpact();
    _startAngle = _endAngle % (math.pi * 2);
    _endAngle = _startAngle + (4 + _rng.nextInt(3)) * math.pi * 2 + _rng.nextDouble() * math.pi * 2;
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

    return wrappedSlide(
      Column(
        children: [
          Text('Spin your ${widget.report.year ?? DateTime.now().year} roulette.',
              style: WrappedType.poster(36, color: p.ink)),
          const SizedBox(height: 3),
          Text('Tap the vinyl to drop the needle on a surprise track.',
              style: WrappedType.body(12, color: p.mutedInk)),
          const SizedBox(height: 12),
          SizedBox(
            width: 210,
            height: 222,
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                GestureDetector(
                  onTap: _spin,
                  child: AnimatedBuilder(
                    animation: _spinCtrl,
                    builder: (_, __) => Transform.rotate(
                      angle: _startAngle +
                          (_endAngle - _startAngle) * Curves.easeOutQuart.transform(_spinCtrl.value),
                      child: CustomPaint(
                        size: const Size(202, 202),
                        painter: _MobileVinylWheelPainter(slices: _slices, palette: p),
                      ),
                    ),
                  ),
                ),
                Positioned(top: 0, child: Icon(Icons.arrow_drop_down_rounded, size: 36, color: p.accent)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _spinning ? null : _spin,
            style: FilledButton.styleFrom(
              backgroundColor: p.accent,
              foregroundColor: p.onAccent,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            icon: const Icon(Icons.casino_rounded, size: 17),
            label: Text(_spinning ? 'Spinning…' : (landed == null ? 'Spin the Wheel' : 'Spin Again')),
          ),
          if (landed != null) ...[
            const SizedBox(height: 12),
            wrappedBox(
              color: p.cardSurface,
              padding: const EdgeInsets.all(10),
              radius: 11,
              borderColor: p.accent.withValues(alpha: 0.5),
              child: wrappedTrackRow(
                landed,
                titleColor: p.ink,
                subtitleColor: p.mutedInk,
                artSize: 42,
                artRadius: 6,
                titleSize: 14.5,
                subtitleOverride: '${landed.artist} • ${landed.plays} plays',
              ),
            ),
          ],
        ],
      ),
      vPad: 6,
    );
  }
}

class _MobileVinylWheelPainter extends CustomPainter {
  _MobileVinylWheelPainter({required this.slices, required this.palette});

  final List<WrappedTrackRef> slices;
  final WrappedPalette palette;

  static const _sliceColors = [
    Color(0xFFFF5C8A), Color(0xFFFFD43B), Color(0xFF4CF4FF),
    Color(0xFFC5FF2E), Color(0xFFFF9233), Color(0xFFB388FF),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 4;
    final sweep = (math.pi * 2) / slices.length;

    for (var i = 0; i < slices.length; i++) {
      final start = -math.pi / 2 + i * sweep;
      canvas
        ..drawArc(Rect.fromCircle(center: center, radius: radius), start, sweep, true,
            Paint()..color = _sliceColors[i % _sliceColors.length])
        ..drawLine(center, center + Offset.fromDirection(start, radius),
            Paint()..color = const Color(0xFF101010)..strokeWidth = 2);
      final tp = TextPainter(
        text: TextSpan(text: '#${i + 1}', style: WrappedType.poster(18, color: const Color(0xFF121212))),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center + Offset.fromDirection(start + sweep / 2, radius * 0.65) - Offset(tp.width / 2, tp.height / 2));
    }

    final groove = Paint()
      ..color = Colors.black.withValues(alpha: 0.14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final frac in const [0.42, 0.58, 0.74, 0.88]) {
      canvas.drawCircle(center, radius * frac, groove);
    }
    canvas
      ..drawCircle(center, radius,
          Paint()..color = palette.ink.withValues(alpha: 0.85)..style = PaintingStyle.stroke..strokeWidth = 3)
      ..drawCircle(center, 24, Paint()..color = const Color(0xFF141416))
      ..drawCircle(center, 6.5, Paint()..color = palette.accent);
  }

  @override
  bool shouldRepaint(covariant _MobileVinylWheelPainter old) => old.slices.length != slices.length;
}

class WrappedReportCardSlide extends StatelessWidget {
  const WrappedReportCardSlide({super.key, required this.report, required this.palette});

  final WrappedReport report;
  final WrappedPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final r = report;
    final share = r.obsessions.topArtists.firstOrNull?.share ?? 0.0;
    final div = r.genreDna?.diversityScore ?? 55;
    final peak = r.circadian?.peakHour ?? 18;
    final binge = r.obsessions.repeatAnthemPeakDayPlays;

    final grades = [
      ('Loyalty', share >= 0.15 ? 'S+' : share >= 0.08 ? 'A' : 'B',
          share >= 0.15 ? 'Ride or die' : share >= 0.08 ? 'Certified fan' : 'Free spirit'),
      ('Taste Range', div >= 78 ? 'S+' : div >= 55 ? 'A' : 'B-',
          div >= 78 ? 'Zero boundaries' : div >= 55 ? 'Healthy range' : 'Knows what works'),
      (
        'Sleep Schedule',
        (peak >= 22 || peak <= 4) ? 'D-' : (peak >= 5 && peak <= 10) ? 'A+' : 'B+',
        (peak >= 22 || peak <= 4)
            ? 'Certified vampire (${formatWrappedHour(peak)})'
            : (peak >= 5 && peak <= 10)
                ? 'Morning person (${formatWrappedHour(peak)})'
                : 'Balanced clock (${formatWrappedHour(peak)})',
      ),
      (
        'Repeat Control',
        binge >= 15 ? 'F' : binge >= 6 ? 'C+' : 'A',
        binge >= 15
            ? 'Unhinged looper ($binge× in 1 day)'
            : binge >= 6
                ? 'Mildly obsessed ($binge× in 1 day)'
                : 'Remarkable restraint',
      ),
    ];

    final reactions = [
      ('No regrets', 'Honestly? Respect. Stand by your ${formatWrappedNumber(r.pulse.totalPlays)} plays.'),
      ('It was a phase', 'A ${formatWrappedDuration(r.pulse.totalListenedMs)} "phase" is called a lifestyle.'),
      ('Fair enough', 'Self-awareness is step one. Hitting replay is step two.'),
      ('Call my lawyer', 'We have the timestamps. Your case is looking rough.'),
    ];

    return WrappedLocalState<int?>(
      initial: null,
      builder: (_, reactionIdx, setReactionIdx) => wrappedSlide(wrappedCol([
        Text('Your ${r.year ?? DateTime.now().year} Report Card.', style: WrappedType.poster(40, color: p.ink)),
        const SizedBox(height: 3),
        Text('The stats are in. How do you plead?', style: WrappedType.body(12.5, color: p.mutedInk)),
        const SizedBox(height: 12),
        for (final (subject, grade, note) in grades)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: wrappedBox(
              color: p.cardSurface,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(7)),
                    child: Text(grade, style: WrappedType.poster(22, color: p.onAccent)),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: wrappedCol([
                      Text(subject, style: WrappedType.heading(14.5, color: p.ink)),
                      Text(note, style: WrappedType.body(11.5, color: p.mutedInk)),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < reactions.length; i++)
              wrappedChoicePill(
                label: reactions[i].$1,
                selected: reactionIdx == i,
                p: p,
                showBorder: true,
                onTap: () => setReactionIdx(i),
              ),
          ],
        ),
        if (reactionIdx != null) ...[
          const SizedBox(height: 10),
          wrappedBox(
            color: p.accent.withValues(alpha: 0.16),
            padding: const EdgeInsets.all(11),
            borderColor: p.accent.withValues(alpha: 0.5),
            child: Text(reactions[reactionIdx].$2, style: WrappedType.heading(14, color: p.ink)),
          ),
        ],
      ])),
    );
  }
}

class WrappedSoundtrackDj {
  WrappedSoundtrackDj(WrappedReport report) {
    final seen = <String>{};
    final pool = <WrappedTrackRef>[];
    void add(WrappedTrackRef? t) {
      if (t != null && t.isPlayable && t.songId.isNotEmpty && seen.add(t.songId)) pool.add(t);
    }

    final seenArtists = <String>{};
    final secondary = <WrappedTrackRef>[];
    for (final s in report.obsessions.topSongs.take(40)) {
      if (!s.isPlayable) continue;
      if (seenArtists.add(s.artist.toLowerCase())) {
        add(s);
      } else {
        secondary.add(s);
      }
    }
    final dna = report.genreDna;
    if (dna != null) {
      for (final f in dna.families) {
        add(f.featuredTrack);
      }
      for (final s in dna.topSubGenres) {
        add(s.featuredTrack);
      }
    }
    if (report.seasons != null) {
      for (final b in report.seasons!.buckets) {
        add(b.signatureTrack);
      }
    }
    if (report.circadian != null) {
      for (final w in report.circadian!.windows) {
        add(w.signatureTrack);
      }
    }
    secondary.forEach(add);
    _pool = pool;
  }

  late final List<WrappedTrackRef> _pool;
  final Set<String> _usedIds = {};
  String? _lastArtist;
  int _cursor = 0;

  List<WrappedTrackRef> get allPlayable => _pool;

  WrappedTrackRef _claim(WrappedTrackRef t) {
    _usedIds.add(t.songId);
    _lastArtist = t.artist.toLowerCase();
    return t;
  }

  WrappedTrackRef? pick({List<WrappedTrackRef?> preferred = const [], bool allowReuse = false}) {
    for (final cand in preferred) {
      if (cand != null && cand.isPlayable && cand.songId.isNotEmpty && (allowReuse || !_usedIds.contains(cand.songId))) {
        return _claim(cand);
      }
    }
    for (final cand in _pool) {
      if (!_usedIds.contains(cand.songId) && cand.artist.toLowerCase() != _lastArtist) return _claim(cand);
    }
    for (final cand in _pool) {
      if (!_usedIds.contains(cand.songId)) return _claim(cand);
    }
    return nextAny();
  }

  WrappedTrackRef? nextAny() {
    if (_pool.isEmpty) return null;
    final t = _pool[_cursor++ % _pool.length];
    _lastArtist = t.artist.toLowerCase();
    return t;
  }
}
