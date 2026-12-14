import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';

import '../../../../services/player_api_client.dart';
import '../../../artwork.dart';
import 'wrapped_charts.dart';
import 'wrapped_palettes.dart';

typedef WrappedPreviewCallback = void Function(WrappedTrackRef track);

/// Subtle kinetic vinyl-groove + aura-orb stage backdrop for Story slides.
class WrappedStageBackdrop extends StatefulWidget {
  const WrappedStageBackdrop({
    super.key,
    required this.palette,
    required this.child,
  });

  final WrappedPalette palette;
  final Widget child;

  @override
  State<WrappedStageBackdrop> createState() => _WrappedStageBackdropState();
}

class _WrappedStageBackdropState extends State<WrappedStageBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduced) {
      _ctrl.stop();
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(gradient: widget.palette.gradient),
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) => CustomPaint(
          painter: _StagePainter(
            palette: widget.palette,
            t: _ctrl.value,
          ),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

class _StagePainter extends CustomPainter {
  _StagePainter({required this.palette, required this.t});

  final WrappedPalette palette;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = t * math.pi * 2;
    final orb1 = Offset(
      size.width * (0.82 + 0.08 * math.cos(phase)),
      size.height * (0.18 + 0.07 * math.sin(phase)),
    );
    canvas.drawCircle(
      orb1,
      size.shortestSide * 0.48,
      Paint()
        ..shader = RadialGradient(
          colors: [palette.accent.withValues(alpha: 0.14), Colors.transparent],
        ).createShader(
          Rect.fromCircle(center: orb1, radius: size.shortestSide * 0.48),
        ),
    );

    final orb2 = Offset(
      size.width * (0.16 + 0.07 * math.sin(phase)),
      size.height * (0.82 + 0.06 * math.cos(phase)),
    );
    canvas.drawCircle(
      orb2,
      size.shortestSide * 0.45,
      Paint()
        ..shader = RadialGradient(
          colors: [
            palette.secondary.withValues(alpha: 0.14),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(center: orb2, radius: size.shortestSide * 0.45),
        ),
    );

    final groove = Paint()
      ..color = palette.ink.withValues(alpha: 0.045)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final center = Offset(size.width * 0.92, size.height * 0.12);
    for (var r = 80.0; r <= 340.0; r += 34.0) {
      canvas.drawCircle(center, r, groove);
    }
  }

  @override
  bool shouldRepaint(covariant _StagePainter old) =>
      old.t != t || old.palette.id != palette.id;
}

/// Smoothly ticks an integer up from 0 to [target].
class WrappedCountUp extends StatelessWidget {
  const WrappedCountUp({
    super.key,
    required this.target,
    required this.builder,
    this.duration = const Duration(milliseconds: 950),
  });

  final int target;
  final Widget Function(int value) builder;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduced) return builder(target);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target.toDouble()),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (_, val, __) => builder(val.round()),
    );
  }
}

/// Animated 3-bar equalizer showing which track is currently previewing.
class WrappedEqBars extends StatefulWidget {
  const WrappedEqBars({super.key, required this.color, this.size = 16});

  final Color color;
  final double size;

  @override
  State<WrappedEqBars> createState() => _WrappedEqBarsState();
}

class _WrappedEqBarsState extends State<WrappedEqBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, __) {
          final t = _ctrl.value * math.pi * 2;
          final h1 = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t));
          final h2 = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t + 2.1));
          final h3 = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t + 4.2));
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final h in [h1, h2, h3])
                Container(
                  width: widget.size * 0.24,
                  height: widget.size * h,
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SLIDE 1: INTERACTIVE UNWRAP CURTAIN
// ---------------------------------------------------------------------------
class WrappedUnwrapCurtain extends StatefulWidget {
  const WrappedUnwrapCurtain({
    super.key,
    required this.report,
    required this.palette,
    required this.onUnwrap,
  });

  final WrappedReport report;
  final WrappedPalette palette;
  final VoidCallback onUnwrap;

  @override
  State<WrappedUnwrapCurtain> createState() => _WrappedUnwrapCurtainState();
}

class _WrappedUnwrapCurtainState extends State<WrappedUnwrapCurtain>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final year = widget.report.year ?? DateTime.now().year;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(6, 5, 12, 5),
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: p.ink.withValues(alpha: 0.18)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.asset(
                    'assets/Ariami_icon.png',
                    width: 22,
                    height: 22,
                  ),
                ),
                const SizedBox(width: 8),
                Text('Ariami Wrapped', style: WrappedType.heading(13, color: p.ink)),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '$year',
            style: WrappedType.poster(128, color: p.accent),
          ),
          const SizedBox(height: 6),
          Text(
            'Your year in obsessions, plot twists & sound.',
            textAlign: TextAlign.center,
            style: WrappedType.heading(20, color: p.ink),
          ),
          const SizedBox(height: 8),
          Text(
            '${formatWrappedNumber(widget.report.pulse.totalPlays)} plays across ${widget.report.pulse.uniqueArtists} artists — ready to see what you actually listened to?',
            textAlign: TextAlign.center,
            style: WrappedType.body(13.5, color: p.mutedInk),
          ),
          const SizedBox(height: 32),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: GestureDetector(
              onTap: widget.onUnwrap,
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (_, child) {
                  final ringScale = 1.0 + _pulse.value * 0.42;
                  final ringOpacity = (1.0 - _pulse.value).clamp(0.0, 1.0) * 0.45;
                  return Stack(
                    alignment: Alignment.center,
                    children: [
                      Transform.scale(
                        scale: ringScale,
                        child: Container(
                          width: 210,
                          height: 58,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: p.accent.withValues(alpha: ringOpacity),
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                      child!,
                    ],
                  );
                },
                child: AnimatedScale(
                  scale: _hovered ? 1.04 : 1.0,
                  duration: const Duration(milliseconds: 160),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 30,
                      vertical: 16,
                    ),
                    decoration: BoxDecoration(
                      color: p.accent,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: p.accent.withValues(alpha: 0.35),
                          blurRadius: 24,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'UNWRAP $year',
                          style: WrappedType.heading(16, color: p.onAccent),
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.play_arrow_rounded, size: 20, color: p.onAccent),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SLIDE 2: PULSE + INTERACTIVE "PUT IT IN PERSPECTIVE" + WEEKDAY RHYTHM
// ---------------------------------------------------------------------------
class WrappedPulseSlide extends StatefulWidget {
  const WrappedPulseSlide({
    super.key,
    required this.report,
    required this.palette,
  });

  final WrappedReport report;
  final WrappedPalette palette;

  @override
  State<WrappedPulseSlide> createState() => _WrappedPulseSlideState();
}

class _WrappedPulseSlideState extends State<WrappedPulseSlide> {
  int _perspective = 0;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final pulse = widget.report.pulse;
    final hours = pulse.totalListenedMs / 3600000.0;
    final minutes = (pulse.totalListenedMs / 60000).round();

    final perspectives = [
      (
        'Full days',
        '${(hours / 24).toStringAsFixed(1)} days',
        'of non-stop music, zero sleep, zero pauses.',
      ),
      (
        'Flights',
        '${formatWrappedNumber(math.max(1, (hours / 7.5).round()))} flights',
        'across the Atlantic with headphones glued on.',
      ),
      (
        'Movies',
        '${formatWrappedNumber(math.max(1, (hours / 2.0).round()))} movies',
        'worth of runtime spent choosing music instead.',
      ),
      (
        'Albums',
        '${formatWrappedNumber(math.max(1, (minutes / 42).round()))} albums',
        'played front to back without skipping.',
      ),
    ];
    final current = perspectives[_perspective];

    const dayNames = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    const fullDayNames = [
      'Mondays',
      'Tuesdays',
      'Wednesdays',
      'Thursdays',
      'Fridays',
      'Saturdays',
      'Sundays',
    ];
    final wd = pulse.weekdayMs;
    var peakDayIdx = 0;
    var peakDayMs = 0;
    for (var i = 0; i < wd.length && i < 7; i++) {
      if (wd[i] > peakDayMs) {
        peakDayMs = wd[i];
        peakDayIdx = i;
      }
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('You really showed up.', style: WrappedType.heading(16, color: p.accent)),
            const SizedBox(height: 6),
            WrappedCountUp(
              target: minutes,
              builder: (val) => FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${formatWrappedNumber(val)} MINS',
                  style: WrappedType.poster(80, color: p.ink),
                ),
              ),
            ),
            Text(
              '${formatWrappedNumber(pulse.totalPlays)} plays across ${pulse.activeDays} active days.',
              style: WrappedType.body(14, color: p.mutedInk),
            ),
            const SizedBox(height: 16),
            // Interactive perspective switcher
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.ink.withValues(alpha: 0.14)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < perspectives.length; i++)
                        GestureDetector(
                          onTap: () => setState(() => _perspective = i),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: _perspective == i
                                  ? p.accent
                                  : p.ink.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              perspectives[i].$1,
                              style: WrappedType.heading(
                                11.5,
                                color: _perspective == i ? p.onAccent : p.ink,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: Align(
                      key: ValueKey(_perspective),
                      alignment: Alignment.centerLeft,
                      child: RichText(
                        text: TextSpan(
                          style: WrappedType.body(13.5, color: p.mutedInk),
                          children: [
                            TextSpan(
                              text: 'That\'s ${current.$2} ',
                              style: WrappedType.heading(17, color: p.accent),
                            ),
                            TextSpan(text: current.$3),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _miniStat(p, formatWrappedNumber(pulse.uniqueSongs), 'Songs'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _miniStat(p, formatWrappedNumber(pulse.uniqueArtists), 'Artists'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _miniStat(p, '${pulse.longestStreakDays}d', 'Best streak'),
                ),
              ],
            ),
            if (wd.length == 7 && peakDayMs > 0) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${fullDayNames[peakDayIdx]} hit hardest',
                      style: WrappedType.heading(14, color: p.ink),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 54,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var i = 0; i < 7; i++)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Expanded(
                                      child: Align(
                                        alignment: Alignment.bottomCenter,
                                        child: FractionallySizedBox(
                                          heightFactor: (wd[i] / peakDayMs)
                                              .clamp(0.14, 1.0),
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: i == peakDayIdx
                                                  ? p.accent
                                                  : p.ink.withValues(alpha: 0.35),
                                              borderRadius: BorderRadius.circular(3),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      dayNames[i],
                                      style: WrappedType.heading(
                                        11,
                                        color: i == peakDayIdx
                                            ? p.accent
                                            : p.mutedInk,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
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

  Widget _miniStat(WrappedPalette p, String val, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: p.cardSurface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(val, style: WrappedType.poster(28, color: p.ink)),
            Text(label, style: WrappedType.body(11.5, color: p.mutedInk)),
          ],
        ),
      );
}

// ---------------------------------------------------------------------------
// SLIDE 3: MINI-GAME #1 — GUESS YOUR #1 SONG
// ---------------------------------------------------------------------------
class WrappedSongQuizSlide extends StatefulWidget {
  const WrappedSongQuizSlide({
    super.key,
    required this.report,
    required this.palette,
    required this.client,
    required this.onResolved,
    required this.onPreviewTrack,
  });

  final WrappedReport report;
  final WrappedPalette palette;
  final PlayerApiClient? client;
  final VoidCallback onResolved;
  final WrappedPreviewCallback onPreviewTrack;

  @override
  State<WrappedSongQuizSlide> createState() => _WrappedSongQuizSlideState();
}

class _WrappedSongQuizSlideState extends State<WrappedSongQuizSlide> {
  late final List<WrappedTrackRef> _choices;
  late final WrappedTrackRef _winner;
  String? _pickedId;

  @override
  void initState() {
    super.initState();
    final songs = widget.report.obsessions.topSongs;
    _winner = songs.first;
    final pool = songs.take(4).toList();
    // Deterministic shuffle so #1 isn't always first!
    final rng = math.Random(
      widget.report.pulse.totalPlays + _winner.title.hashCode,
    );
    pool.shuffle(rng);
    _choices = pool;
  }

  void _pick(WrappedTrackRef track) {
    if (_pickedId != null) return;
    setState(() => _pickedId = track.songId);
    widget.onPreviewTrack(_winner);
    widget.onResolved();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final answered = _pickedId != null;
    final correct = _pickedId == _winner.songId;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 360),
          child: !answered
              ? Column(
                  key: const ValueKey('quiz'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Quick — guess your #1 song.',
                      style: WrappedType.poster(44, color: p.ink),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Tap the track you played more than anything else this year.',
                      style: WrappedType.body(13.5, color: p.mutedInk),
                    ),
                    const SizedBox(height: 18),
                    for (final track in _choices)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () => _pick(track),
                            child: Container(
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: p.cardSurface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: p.ink.withValues(alpha: 0.2),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Artwork(
                                    client: widget.client,
                                    albumId: track.albumId,
                                    songId: track.songId,
                                    size: 46,
                                    borderRadius: 6,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          track.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: WrappedType.heading(
                                            16,
                                            color: p.ink,
                                          ),
                                        ),
                                        Text(
                                          track.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: WrappedType.body(
                                            12.5,
                                            color: p.mutedInk,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.touch_app_rounded,
                                    size: 18,
                                    color: p.accent,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                )
              : Column(
                  key: const ValueKey('reveal'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.accent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        correct
                            ? 'NAILED IT — YOU KNOW YOURSELF'
                            : 'PLOT TWIST — YOUR REAL #1 WAS',
                        style: WrappedType.heading(11.5, color: p.onAccent),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.4),
                              blurRadius: 28,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
                        child: Artwork(
                          client: widget.client,
                          albumId: _winner.albumId,
                          songId: _winner.songId,
                          size: 158,
                          borderRadius: 14,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      _winner.title,
                      style: WrappedType.poster(42, color: p.ink),
                    ),
                    Text(
                      _winner.artist,
                      style: WrappedType.heading(18, color: p.mutedInk),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: p.cardSurface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${formatWrappedNumber(_winner.plays)} plays',
                            style: WrappedType.heading(16, color: p.accent),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: p.cardSurface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            formatWrappedDuration(_winner.listenedMs),
                            style: WrappedType.heading(16, color: p.ink),
                          ),
                        ),
                        if (_winner.peakMonth != null) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: p.cardSurface,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                'Peak: ${formatWrappedMonth(_winner.peakMonth)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: WrappedType.heading(14, color: p.mutedInk),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SLIDE 4: INTERACTIVE TOP 5 SONGS (TAP ANY SONG TO PREVIEW LIVE!)
// ---------------------------------------------------------------------------
class WrappedTopFiveSongsSlide extends StatelessWidget {
  const WrappedTopFiveSongsSlide({
    super.key,
    required this.report,
    required this.palette,
    required this.client,
    required this.activeSongId,
    required this.onPreviewTrack,
  });

  final WrappedReport report;
  final WrappedPalette palette;
  final PlayerApiClient? client;
  final String? activeSongId;
  final WrappedPreviewCallback onPreviewTrack;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final songs = report.obsessions.topSongs.take(5).toList();
    final maxPlays = songs.isEmpty ? 1 : math.max(1, songs.first.plays);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your Top 5 on repeat.', style: WrappedType.poster(46, color: p.ink)),
            const SizedBox(height: 4),
            Text(
              'Tap any song to preview it right here.',
              style: WrappedType.body(13, color: p.mutedInk),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < songs.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: MouseRegion(
                  cursor: songs[i].isPlayable
                      ? SystemMouseCursors.click
                      : MouseCursor.defer,
                  child: GestureDetector(
                    onTap: songs[i].isPlayable
                        ? () => onPreviewTrack(songs[i])
                        : null,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: activeSongId == songs[i].songId
                            ? p.accent.withValues(alpha: 0.2)
                            : p.cardSurface,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: activeSongId == songs[i].songId
                              ? p.accent
                              : p.ink.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              SizedBox(
                                width: 26,
                                child: Text(
                                  '#${i + 1}',
                                  style: WrappedType.poster(
                                    22,
                                    color: i == 0 ? p.accent : p.mutedInk,
                                  ),
                                ),
                              ),
                              Artwork(
                                client: client,
                                albumId: songs[i].albumId,
                                songId: songs[i].songId,
                                size: 42,
                                borderRadius: 6,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      songs[i].title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: WrappedType.heading(15, color: p.ink),
                                    ),
                                    Text(
                                      songs[i].artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: WrappedType.body(12, color: p.mutedInk),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (activeSongId == songs[i].songId)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: WrappedEqBars(color: p.accent, size: 14),
                                ),
                              Text(
                                '${songs[i].plays}×',
                                style: WrappedType.heading(14, color: p.accent),
                              ),
                            ],
                          ),
                          const SizedBox(height: 7),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              minHeight: 3.5,
                              value: (songs[i].plays / maxPlays).clamp(0.08, 1.0),
                              backgroundColor: p.ink.withValues(alpha: 0.1),
                              valueColor: AlwaysStoppedAnimation(
                                i == 0 ? p.accent : p.ink.withValues(alpha: 0.55),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SLIDE 5: MINI-GAME #2 — SCRATCH / PEEL TO REVEAL YOUR #1 ARTIST + TOP 5
// ---------------------------------------------------------------------------
class WrappedArtistScratchSlide extends StatefulWidget {
  const WrappedArtistScratchSlide({
    super.key,
    required this.report,
    required this.palette,
    required this.onResolved,
  });

  final WrappedReport report;
  final WrappedPalette palette;
  final VoidCallback onResolved;

  @override
  State<WrappedArtistScratchSlide> createState() =>
      _WrappedArtistScratchSlideState();
}

class _WrappedArtistScratchSlideState extends State<WrappedArtistScratchSlide> {
  static const int _gridCols = 12;
  static const int _gridRows = 6;
  static const int _revealCells = 42;

  final List<Offset?> _scratchStrokes = [];
  final Set<int> _cells = {};
  bool _revealed = false;
  int _selectedArtist = 0;

  double get _progress => (_cells.length / _revealCells).clamp(0.0, 1.0);

  void _addScratch(Offset local, Size boxSize) {
    if (_revealed) return;
    if (local.dx < 0 ||
        local.dy < 0 ||
        local.dx > boxSize.width ||
        local.dy > boxSize.height) {
      return;
    }
    final prev = _scratchStrokes.isNotEmpty ? _scratchStrokes.last : null;
    _scratchStrokes.add(local);
    void mark(Offset pt) {
      final cx = ((pt.dx / boxSize.width) * _gridCols).floor().clamp(0, _gridCols - 1);
      final cy = ((pt.dy / boxSize.height) * _gridRows).floor().clamp(0, _gridRows - 1);
      _cells.add(cy * _gridCols + cx);
    }

    mark(local);
    if (prev != null) {
      final dist = (local - prev).distance;
      final steps = (dist / 12).floor();
      for (var i = 1; i < steps; i++) {
        mark(Offset.lerp(prev, local, i / steps)!);
      }
    }
    if (_cells.length >= _revealCells) {
      _revealNow();
    } else {
      setState(() {});
    }
  }

  void _endStroke() {
    if (!_revealed && _scratchStrokes.isNotEmpty) {
      _scratchStrokes.add(null);
    }
  }

  void _revealNow() {
    if (_revealed) return;
    setState(() => _revealed = true);
    widget.onResolved();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final artists = widget.report.obsessions.topArtists.take(5).toList();
    if (artists.isEmpty) return const SizedBox.shrink();
    final active = artists[_selectedArtist.clamp(0, artists.length - 1)];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _revealed
                  ? 'Your #1 Artist of ${widget.report.year ?? DateTime.now().year}.'
                  : 'Scratch to reveal your #1 artist.',
              style: WrappedType.heading(16, color: p.accent),
            ),
            const SizedBox(height: 12),
            if (!_revealed) ...[
              LayoutBuilder(
                builder: (_, c) {
                  final boxSize = Size(c.maxWidth, 210);
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (_) {},
                    onHorizontalDragUpdate: (_) {},
                    onVerticalDragStart: (_) {},
                    onVerticalDragUpdate: (_) {},
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) => _addScratch(e.localPosition, boxSize),
                      onPointerMove: (e) => _addScratch(e.localPosition, boxSize),
                      onPointerUp: (_) => _endStroke(),
                      onPointerCancel: (_) => _endStroke(),
                      child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Container(
                        width: boxSize.width,
                        height: boxSize.height,
                        decoration: BoxDecoration(
                          color: p.bgStart,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: p.accent.withValues(alpha: 0.7),
                            width: 1.5,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          children: [
                            // Underlying artist — completely hidden until scratched
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.all(20),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      artists.first.name.toUpperCase(),
                                      textAlign: TextAlign.center,
                                      style: WrappedType.poster(54, color: p.accent),
                                    ),
                                    Text(
                                      formatWrappedDuration(artists.first.listenedMs),
                                      style: WrappedType.heading(18, color: p.ink),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            // 100% OPAQUE metallic foil — zero bleed-through!
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _ScratchFoilPainter(
                                  points: _scratchStrokes,
                                  palette: p,
                                ),
                              ),
                            ),
                            if (_scratchStrokes.isEmpty)
                              Center(
                                child: IgnorePointer(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xDD111111),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.auto_awesome_rounded,
                                          size: 16,
                                          color: p.accent,
                                        ),
                                        const SizedBox(width: 7),
                                        Text(
                                          'DRAG HERE TO SCRATCH',
                                          style: WrappedType.heading(
                                            12.5,
                                            color: p.accent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        minHeight: 5,
                        value: _progress,
                        backgroundColor: p.ink.withValues(alpha: 0.16),
                        valueColor: AlwaysStoppedAnimation(p.accent),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: _revealNow,
                    style: TextButton.styleFrom(
                      foregroundColor: p.accent,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    child: const Text('Reveal now'),
                  ),
                ],
              ),
            ] else ...[
              Text(
                artists.first.name.toUpperCase(),
                style: WrappedType.poster(60, color: p.ink),
              ),
              const SizedBox(height: 4),
              Text(
                '${formatWrappedDuration(artists.first.listenedMs)} listened — ${(artists.first.share * 100).round()}% of your entire year.',
                style: WrappedType.body(14, color: p.mutedInk),
              ),
              const SizedBox(height: 16),
              // Interactive Top 5 artist selector
              for (var i = 0; i < artists.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => setState(() => _selectedArtist = i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedArtist == i
                              ? p.accent.withValues(alpha: 0.22)
                              : p.cardSurface,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _selectedArtist == i
                                ? p.accent
                                : p.ink.withValues(alpha: 0.12),
                          ),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 28,
                              child: Text(
                                '#${i + 1}',
                                style: WrappedType.poster(
                                  22,
                                  color: i == 0 ? p.accent : p.mutedInk,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                artists[i].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: WrappedType.heading(15.5, color: p.ink),
                              ),
                            ),
                            Text(
                              formatWrappedDuration(artists[i].listenedMs),
                              style: WrappedType.heading(13.5, color: p.accent),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (active.topTrackTitle != null || active.peakMonth != null) ...[
                const SizedBox(height: 6),
                Text(
                  [
                    if (active.topTrackTitle != null)
                      'Top track: "${active.topTrackTitle}"',
                    if (active.peakMonth != null)
                      'Peak month: ${formatWrappedMonth(active.peakMonth)}',
                  ].join('  •  '),
                  style: WrappedType.body(12.5, color: p.mutedInk),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ScratchFoilPainter extends CustomPainter {
  _ScratchFoilPainter({required this.points, required this.palette});

  final List<Offset?> points;
  final WrappedPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.saveLayer(rect, Paint());
    // 100% opaque solid metallic foil so nothing bleeds through before scratching!
    final foil = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          palette.accent,
          palette.secondary,
          palette.bgEnd,
        ],
      ).createShader(rect);
    canvas.drawRect(rect, foil);

    final stripe = Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..strokeWidth = 10;
    for (var x = -size.height; x < size.width + size.height; x += 28) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.height, size.height),
        stripe,
      );
    }

    final strokeEraser = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.stroke
      ..strokeWidth = 36
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dotEraser = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.fill;

    for (var i = 0; i < points.length; i++) {
      final curr = points[i];
      if (curr == null) continue;
      final prev = i > 0 ? points[i - 1] : null;
      if (prev != null) {
        canvas.drawLine(prev, curr, strokeEraser);
      } else {
        canvas.drawCircle(curr, 18, dotEraser);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ScratchFoilPainter old) =>
      old.points.length != points.length;
}

// ---------------------------------------------------------------------------
// SLIDE 6: INTERACTIVE LISTENING CONFESSIONS FLIP DECK
// ---------------------------------------------------------------------------
class _ConfessionItem {
  const _ConfessionItem({
    required this.badge,
    required this.headline,
    required this.detail,
    this.track,
    this.compareTrack,
  });

  final String badge;
  final String headline;
  final String detail;
  final WrappedTrackRef? track;
  final WrappedTrackRef? compareTrack;
}

class WrappedConfessionsSlide extends StatefulWidget {
  const WrappedConfessionsSlide({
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
  State<WrappedConfessionsSlide> createState() => _WrappedConfessionsSlideState();
}

class _WrappedConfessionsSlideState extends State<WrappedConfessionsSlide> {
  late final List<_ConfessionItem> _cards;
  int _idx = 0;

  @override
  void initState() {
    super.initState();
    final r = widget.report;
    final items = <_ConfessionItem>[];

    if (r.obsessions.repeatAnthem != null &&
        r.obsessions.repeatAnthemPeakDayPlays >= 3) {
      final dayStr = r.obsessions.repeatAnthemDay != null
          ? 'On ${formatWrappedShortDate(r.obsessions.repeatAnthemDay!)}, you'
          : 'In a single day, you';
      items.add(_ConfessionItem(
        badge: 'Binge Alert',
        headline: '${r.obsessions.repeatAnthemPeakDayPlays}× IN ONE DAY',
        detail:
            '$dayStr put "${r.obsessions.repeatAnthem!.title}" on loop. Everything okay?',
        track: r.obsessions.repeatAnthem,
      ));
    }

    if (r.obsessions.lateNightTrack != null &&
        r.obsessions.lateNightTrackPlays >= 2) {
      items.add(_ConfessionItem(
        badge: 'After Midnight',
        headline: '${r.obsessions.lateNightTrackPlays} LATE-NIGHT PLAYS',
        detail:
            'Between midnight and 5 AM, you kept reaching for "${r.obsessions.lateNightTrack!.title}".',
        track: r.obsessions.lateNightTrack,
      ));
    }

    if (r.pulse.firstTrack != null && r.obsessions.topSongs.isNotEmpty) {
      final firstDate = r.pulse.firstTrackDay != null
          ? formatWrappedShortDate(r.pulse.firstTrackDay!)
          : 'Day 1';
      items.add(_ConfessionItem(
        badge: 'How It Started vs. Ended',
        headline: 'FIRST PLAY ON $firstDate'.toUpperCase(),
        detail:
            'You opened the year with "${r.pulse.firstTrack!.title}" — and ended up crowning "${r.obsessions.topSongs.first.title}".',
        track: r.pulse.firstTrack,
        compareTrack: r.obsessions.topSongs.first,
      ));
    }

    if (r.pulse.biggestDay != null) {
      final bd = r.pulse.biggestDay!;
      items.add(_ConfessionItem(
        badge: 'Biggest Marathon',
        headline: formatWrappedDuration(bd.listenedMs).toUpperCase(),
        detail:
            '${formatWrappedDate(bd.localDay)} — ${bd.plays} plays in 24 hours${bd.topArtist != null ? ', led by ${bd.topArtist}' : ''}.',
        track: bd.topTrack,
      ));
    }

    if (r.pulse.longestSessionMs >= 30 * 60 * 1000) {
      items.add(_ConfessionItem(
        badge: 'Unbroken Session',
        headline: formatWrappedDuration(r.pulse.longestSessionMs).toUpperCase(),
        detail:
            '${r.pulse.longestSessionTracks} tracks back-to-back without stopping${r.pulse.longestSessionDay != null ? ' on ${formatWrappedShortDate(r.pulse.longestSessionDay!)}' : ''}.',
      ));
    }

    _cards = items;
  }

  void _selectCard(int next) {
    setState(() => _idx = next % _cards.length);
  }

  @override
  Widget build(BuildContext context) {
    if (_cards.isEmpty) return const SizedBox.shrink();
    final p = widget.palette;
    final card = _cards[_idx];

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Let\'s talk about your habits.',
              style: WrappedType.poster(42, color: p.ink),
            ),
            const SizedBox(height: 4),
            Text(
              'Tap the card to flip through your ${widget.report.year ?? DateTime.now().year} confessions (${_idx + 1}/${_cards.length}).',
              style: WrappedType.body(13, color: p.mutedInk),
            ),
            const SizedBox(height: 18),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => _selectCard(_idx + 1),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(
                      scale: Tween(begin: 0.96, end: 1.0).animate(anim),
                      child: child,
                    ),
                  ),
                  child: Container(
                    key: ValueKey(_idx),
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: p.cardSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: p.accent.withValues(alpha: 0.45),
                        width: 1.2,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: p.accent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                card.badge,
                                style: WrappedType.heading(11.5, color: p.onAccent),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              'Tap to flip →',
                              style: WrappedType.heading(12, color: p.mutedInk),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          card.headline,
                          style: WrappedType.poster(48, color: p.ink),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          card.detail,
                          style: WrappedType.body(14.5, color: p.mutedInk),
                        ),
                        if (card.track != null) ...[
                          const SizedBox(height: 16),
                          _trackPill(p, card.track!, card.compareTrack != null ? 'First play' : null),
                        ],
                        if (card.compareTrack != null) ...[
                          const SizedBox(height: 8),
                          _trackPill(p, card.compareTrack!, '#1 Anthem'),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _cards.length; i++)
                  GestureDetector(
                    onTap: () => _selectCard(i),
                    child: Container(
                      width: _idx == i ? 24 : 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: _idx == i
                            ? p.accent
                            : p.ink.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _trackPill(WrappedPalette p, WrappedTrackRef track, String? tag) =>
      GestureDetector(
        onTap: track.isPlayable ? () => widget.onPreviewTrack(track) : null,
        child: Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.22),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Artwork(
                client: widget.client,
                albumId: track.albumId,
                songId: track.songId,
                size: 40,
                borderRadius: 6,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (tag != null)
                      Text(tag, style: WrappedType.heading(10.5, color: p.accent)),
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedType.heading(14, color: p.ink),
                    ),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedType.body(11.5, color: p.mutedInk),
                    ),
                  ],
                ),
              ),
              if (track.isPlayable)
                Icon(Icons.play_circle_outline_rounded, color: p.accent, size: 22),
            ],
          ),
        ),
      );
}

// ---------------------------------------------------------------------------
// SLIDE 7: INTERACTIVE GENRE DNA (TAP ANY GENRE TO PREVIEW ITS SOUND!)
// ---------------------------------------------------------------------------
class WrappedInteractiveGenreSlide extends StatefulWidget {
  const WrappedInteractiveGenreSlide({
    super.key,
    required this.dna,
    required this.palette,
    required this.onPreviewTrack,
  });

  final WrappedGenreDna dna;
  final WrappedPalette palette;
  final WrappedPreviewCallback onPreviewTrack;

  @override
  State<WrappedInteractiveGenreSlide> createState() =>
      _WrappedInteractiveGenreSlideState();
}

class _WrappedInteractiveGenreSlideState
    extends State<WrappedInteractiveGenreSlide> {
  int _selectedIdx = 0;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final dna = widget.dna;
    final subs = dna.topSubGenres.take(6).toList();
    final active = subs.isNotEmpty
        ? subs[_selectedIdx.clamp(0, subs.length - 1)]
        : null;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Your Genre DNA',
                          style: WrappedType.heading(15, color: p.accent)),
                      Text(
                        dna.families.first.name.toUpperCase(),
                        style: WrappedType.poster(58, color: p.ink),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    children: [
                      Text('${dna.diversityScore}',
                          style: WrappedType.poster(30, color: p.accent)),
                      Text('RANGE', style: WrappedType.heading(10, color: p.mutedInk)),
                    ],
                  ),
                ),
              ],
            ),
            Text(
              '${dna.diversityTier} — ${dna.uniqueGenreCount} sub-genres explored. Tap any genre to hear it.',
              style: WrappedType.body(13.5, color: p.mutedInk),
            ),
            const SizedBox(height: 16),
            WrappedGenreDnaBar(families: dna.families, height: 20),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < subs.length; i++)
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () {
                        setState(() => _selectedIdx = i);
                        final t = subs[i].featuredTrack;
                        if (t != null && t.isPlayable) {
                          widget.onPreviewTrack(t);
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedIdx == i
                              ? p.accent
                              : p.cardSurface,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${subs[i].name} ${(subs[i].share * 100).round()}%',
                          style: WrappedType.heading(
                            13,
                            color: _selectedIdx == i ? p.onAccent : p.ink,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (active != null) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${active.name} · ${formatWrappedDuration(active.listenedMs)}',
                      style: WrappedType.heading(15, color: p.accent),
                    ),
                    if (active.topArtist != null)
                      Text(
                        'Led by ${active.topArtist}${active.featuredTrack != null ? ' — playing "${active.featuredTrack!.title}"' : ''}',
                        style: WrappedType.body(13, color: p.ink),
                      ),
                  ],
                ),
              ),
            ],
            if (dna.crossovers.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Wildest session crossover',
                        style: WrappedType.heading(12, color: p.accent)),
                    const SizedBox(height: 2),
                    Text(
                      '${dna.crossovers.first.fromGenre} ↔ ${dna.crossovers.first.toGenre}',
                      style: WrappedType.heading(19, color: p.ink),
                    ),
                    Text(
                      '${dna.crossovers.first.transitions} back-to-back genre switches. Range? You invented it.',
                      style: WrappedType.body(12.5, color: p.mutedInk),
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

// ---------------------------------------------------------------------------
// SLIDE 8: INTERACTIVE MUSICAL SEASONS (TAP ANY MONTH TO INSPECT & HEAR!)
// ---------------------------------------------------------------------------
class WrappedInteractiveSeasonsSlide extends StatefulWidget {
  const WrappedInteractiveSeasonsSlide({
    super.key,
    required this.seasons,
    required this.palette,
    required this.onPreviewTrack,
  });

  final WrappedSeasons seasons;
  final WrappedPalette palette;
  final WrappedPreviewCallback onPreviewTrack;

  @override
  State<WrappedInteractiveSeasonsSlide> createState() =>
      _WrappedInteractiveSeasonsSlideState();
}

class _WrappedInteractiveSeasonsSlideState
    extends State<WrappedInteractiveSeasonsSlide> {
  String? _selectedKey;

  @override
  void initState() {
    super.initState();
    final peak = widget.seasons.buckets.fold<WrappedSeasonBucket>(
      widget.seasons.buckets.first,
      (best, b) => b.listenedMs > best.listenedMs ? b : best,
    );
    _selectedKey = peak.key;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final seasons = widget.seasons;
    final selected = seasons.buckets.firstWhere(
      (b) => b.key == _selectedKey,
      orElse: () => seasons.buckets.first,
    );

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your musical seasons.',
                style: WrappedType.heading(15, color: p.accent)),
            const SizedBox(height: 4),
            Text(
              seasons.headline ?? 'How your sound evolved month by month',
              style: WrappedType.heading(23, color: p.ink),
            ),
            const SizedBox(height: 4),
            Text(
              'Tap any month bar to hear what defined it.',
              style: WrappedType.body(12.5, color: p.mutedInk),
            ),
            const SizedBox(height: 18),
            WrappedSeasonsRibbon(
              buckets: seasons.buckets,
              ink: p.ink,
              mutedInk: p.mutedInk,
              height: 148,
              selectedKey: _selectedKey,
              onSelect: (bucket) {
                setState(() => _selectedKey = bucket.key);
                final track = bucket.signatureTrack;
                if (track != null && track.isPlayable) {
                  widget.onPreviewTrack(track);
                }
              },
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.accent.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '${selected.label} Spotlight',
                        style: WrappedType.heading(14, color: p.accent),
                      ),
                      const Spacer(),
                      Text(
                        '${formatWrappedDuration(selected.listenedMs)} • ${selected.plays} plays',
                        style: WrappedType.body(12, color: p.mutedInk),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    selected.topSubGenre ?? selected.topArtist ?? 'Active month',
                    style: WrappedType.heading(18, color: p.ink),
                  ),
                  if (selected.signatureTrack != null)
                    Text(
                      'Anthem: ${selected.signatureTrack!.title} — ${selected.signatureTrack!.artist}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedType.body(12.5, color: p.mutedInk),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SLIDE 9: INTERACTIVE 24-HOUR TASTE CLOCK (TAP DAYPARTS!)
// ---------------------------------------------------------------------------
class WrappedInteractiveCircadianSlide extends StatefulWidget {
  const WrappedInteractiveCircadianSlide({
    super.key,
    required this.circadian,
    required this.palette,
    required this.onPreviewTrack,
  });

  final WrappedCircadian circadian;
  final WrappedPalette palette;
  final WrappedPreviewCallback onPreviewTrack;

  @override
  State<WrappedInteractiveCircadianSlide> createState() =>
      _WrappedInteractiveCircadianSlideState();
}

class _WrappedInteractiveCircadianSlideState
    extends State<WrappedInteractiveCircadianSlide> {
  int _selectedIdx = 0;

  @override
  void initState() {
    super.initState();
    var best = 0;
    for (var i = 1; i < widget.circadian.windows.length; i++) {
      if (widget.circadian.windows[i].listenedMs >
          widget.circadian.windows[best].listenedMs) {
        best = i;
      }
    }
    _selectedIdx = best;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final circ = widget.circadian;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your 24-hour soundtrack.',
                style: WrappedType.heading(15, color: p.accent)),
            const SizedBox(height: 10),
            Center(
              child: WrappedCircadianClock(
                circadian: circ,
                ink: p.ink,
                mutedInk: p.mutedInk,
                size: 184,
              ),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < circ.windows.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _selectedIdx = i);
                      final t = circ.windows[i].signatureTrack;
                      if (t != null && t.isPlayable) {
                        widget.onPreviewTrack(t);
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: _selectedIdx == i
                            ? p.accent.withValues(alpha: 0.2)
                            : p.cardSurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _selectedIdx == i
                              ? p.accent
                              : p.ink.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 82,
                            child: Text(
                              circ.windows[i].label,
                              style: WrappedType.heading(
                                13,
                                color: _selectedIdx == i ? p.accent : p.mutedInk,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              circ.windows[i].topGenre ??
                                  circ.windows[i].topArtist ??
                                  '—',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WrappedType.heading(14.5, color: p.ink),
                            ),
                          ),
                          Text(
                            '${(circ.windows[i].share * 100).round()}%',
                            style: WrappedType.heading(13.5, color: p.accent),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (circ.weekdayTopGenre != null && circ.weekendTopGenre != null) ...[
              const SizedBox(height: 4),
              Text(
                'Weekdays: ${circ.weekdayTopGenre}  •  Weekends: ${circ.weekendTopGenre}',
                style: WrappedType.body(12.5, color: p.mutedInk),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// SLIDE 10: INTERACTIVE ERA TIME MACHINE (TAP ANY DECADE!)
// ---------------------------------------------------------------------------
class WrappedInteractiveEraSlide extends StatefulWidget {
  const WrappedInteractiveEraSlide({
    super.key,
    required this.timeMachine,
    required this.palette,
  });

  final WrappedTimeMachine timeMachine;
  final WrappedPalette palette;

  @override
  State<WrappedInteractiveEraSlide> createState() =>
      _WrappedInteractiveEraSlideState();
}

class _WrappedInteractiveEraSlideState
    extends State<WrappedInteractiveEraSlide> {
  int _selectedIdx = 0;

  @override
  void initState() {
    super.initState();
    var best = 0;
    for (var i = 1; i < widget.timeMachine.decades.length; i++) {
      if (widget.timeMachine.decades[i].share >
          widget.timeMachine.decades[best].share) {
        best = i;
      }
    }
    _selectedIdx = best;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final tm = widget.timeMachine;
    final selected = tm.decades.isNotEmpty
        ? tm.decades[_selectedIdx.clamp(0, tm.decades.length - 1)]
        : null;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your musical soul lives in',
                style: WrappedType.heading(16, color: p.mutedInk)),
            WrappedCountUp(
              target: tm.medianYear,
              builder: (v) => Text('$v', style: WrappedType.poster(92, color: p.accent)),
            ),
            Text(tm.eraLabel.toUpperCase(),
                style: WrappedType.heading(22, color: p.ink)),
            const SizedBox(height: 16),
            // Tappable decade bar histogram
            if (tm.decades.isNotEmpty) ...[
              SizedBox(
                height: 132,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < tm.decades.length; i++)
                      Expanded(
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () => setState(() => _selectedIdx = i),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Text(
                                    '${(tm.decades[i].share * 100).round()}%',
                                    style: WrappedType.heading(
                                      11,
                                      color: _selectedIdx == i ? p.accent : p.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.bottomCenter,
                                      child: FractionallySizedBox(
                                        heightFactor: (tm.decades[i].share /
                                                tm.decades.fold<double>(
                                                  0.01,
                                                  (m, d) => math.max(m, d.share),
                                                ))
                                            .clamp(0.14, 1.0),
                                        child: AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 200),
                                          decoration: BoxDecoration(
                                            color: _selectedIdx == i
                                                ? p.accent
                                                : p.ink.withValues(alpha: 0.32),
                                            borderRadius:
                                                BorderRadius.circular(5),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    tm.decades[i].label,
                                    style: WrappedType.heading(
                                      12,
                                      color: _selectedIdx == i
                                          ? p.ink
                                          : p.mutedInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (selected?.definingAlbum != null) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your defining ${selected!.label} album',
                        style: WrappedType.heading(12, color: p.accent),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${selected.definingAlbum!.title} — ${selected.definingAlbum!.artist}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.heading(16, color: p.ink),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
