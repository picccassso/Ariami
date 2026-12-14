import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'wrapped_charts.dart';
import 'wrapped_palettes.dart';
import 'wrapped_ui.dart';

typedef WrappedPreviewCallback = void Function(WrappedTrackRef track);

class WrappedStageBackdrop extends StatelessWidget {
  const WrappedStageBackdrop({super.key, required this.palette, required this.child});

  final WrappedPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) => WrappedAmbientBackdrop(palette: palette, child: child);
}

class WrappedCountUp extends StatelessWidget {
  const WrappedCountUp({
    super.key,
    required this.target,
    required this.builder,
    this.duration = const Duration(milliseconds: 900),
  });

  final int target;
  final Widget Function(int value) builder;
  final Duration duration;

  @override
  Widget build(BuildContext context) =>
      (MediaQuery.maybeOf(context)?.disableAnimations ?? false)
          ? builder(target)
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: target.toDouble()),
              duration: duration,
              curve: Curves.easeOutCubic,
              builder: (_, val, __) => builder(val.round()),
            );
}

class WrappedEqBars extends StatefulWidget {
  const WrappedEqBars({super.key, required this.color, this.size = 15});

  final Color color;
  final double size;

  @override
  State<WrappedEqBars> createState() => _WrappedEqBarsState();
}

class _WrappedEqBarsState extends State<WrappedEqBars> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) {
            final t = _ctrl.value * math.pi * 2;
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final phase in const [0.0, 2.1, 4.2])
                  Container(
                    width: widget.size * 0.24,
                    height: widget.size * (0.35 + 0.65 * (0.5 + 0.5 * math.sin(t + phase))),
                    decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(2)),
                  ),
              ],
            );
          },
        ),
      );
}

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
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();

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
          wrappedBox(
            color: p.cardSurface,
            fullWidth: false,
            radius: 999,
            padding: const EdgeInsets.fromLTRB(5, 4, 11, 4),
            borderColor: p.ink.withValues(alpha: 0.18),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                wrappedAppIcon(size: 20, radius: 5),
                const SizedBox(width: 7),
                Text('Ariami Wrapped', style: WrappedType.heading(12.5, color: p.ink)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text('$year', style: WrappedType.poster(112, color: p.accent)),
          const SizedBox(height: 6),
          Text('Your year in obsessions, plot twists & sound.',
              textAlign: TextAlign.center, style: WrappedType.heading(19, color: p.ink)),
          const SizedBox(height: 8),
          Text(
            '${formatWrappedNumber(widget.report.pulse.totalPlays)} plays across ${widget.report.pulse.uniqueArtists} artists.',
            textAlign: TextAlign.center,
            style: WrappedType.body(13, color: p.mutedInk),
          ),
          const SizedBox(height: 30),
          GestureDetector(
            onTap: () {
              HapticFeedback.mediumImpact();
              widget.onUnwrap();
            },
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (_, child) => Stack(
                alignment: Alignment.center,
                children: [
                  Transform.scale(
                    scale: 1.0 + _pulse.value * 0.4,
                    child: Container(
                      width: 196,
                      height: 54,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: p.accent.withValues(alpha: (1.0 - _pulse.value).clamp(0.0, 1.0) * 0.45),
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                  child!,
                ],
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 15),
                decoration: BoxDecoration(
                  color: p.accent,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: [
                    BoxShadow(color: p.accent.withValues(alpha: 0.35), blurRadius: 22, offset: const Offset(0, 8)),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('UNWRAP $year', style: WrappedType.heading(15.5, color: p.onAccent)),
                    const SizedBox(width: 7),
                    Icon(Icons.play_arrow_rounded, size: 19, color: p.onAccent),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WrappedPulseSlide extends StatelessWidget {
  const WrappedPulseSlide({super.key, required this.report, required this.palette});

  static const _dayNames = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _fullDays = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];

  final WrappedReport report;
  final WrappedPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final pulse = report.pulse;
    final hours = pulse.totalListenedMs / 3600000.0;
    final minutes = (pulse.totalListenedMs / 60000).round();

    final perspectives = [
      ('Full days', '${(hours / 24).toStringAsFixed(1)} days', 'of non-stop music, zero sleep, zero pauses.'),
      ('Flights', '${formatWrappedNumber(math.max(1, (hours / 7.5).round()))} flights', 'across the Atlantic with headphones glued on.'),
      ('Movies', '${formatWrappedNumber(math.max(1, (hours / 2.0).round()))} movies', 'worth of runtime spent choosing music instead.'),
      ('Albums', '${formatWrappedNumber(math.max(1, (minutes / 42).round()))} albums', 'played front to back without skipping.'),
    ];
    final wd = pulse.weekdayMs;
    var peakIdx = 0;
    var peakMs = 0;
    for (var i = 0; i < wd.length && i < 7; i++) {
      if (wd[i] > peakMs) {
        peakMs = wd[i];
        peakIdx = i;
      }
    }

    return WrappedLocalState<int>(
      initial: 0,
      builder: (_, perspective, setPerspective) {
        final current = perspectives[perspective];
        return wrappedSlide(wrappedCol([
          Text('You really showed up.', style: WrappedType.heading(15, color: p.accent)),
          const SizedBox(height: 5),
          WrappedCountUp(
            target: minutes,
            builder: (val) => FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                '${formatWrappedNumber(val)} MINS',
                style: WrappedType.poster(70, color: p.ink),
              ),
            ),
          ),
          Text('${formatWrappedNumber(pulse.totalPlays)} plays across ${pulse.activeDays} active days.',
              style: WrappedType.body(13.5, color: p.mutedInk)),
          const SizedBox(height: 14),
          wrappedBox(
            color: p.cardSurface,
            padding: const EdgeInsets.all(13),
            radius: 12,
            borderColor: p.ink.withValues(alpha: 0.14),
            child: wrappedCol([
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < perspectives.length; i++)
                    wrappedChoicePill(
                      label: perspectives[i].$1,
                      selected: perspective == i,
                      p: p,
                      fontSize: 11.5,
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      unselectedColor: p.ink.withValues(alpha: 0.1),
                      onTap: () => setPerspective(i),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Align(
                  key: ValueKey(perspective),
                  alignment: Alignment.centerLeft,
                  child: RichText(
                    text: TextSpan(
                      style: WrappedType.body(13, color: p.mutedInk),
                      children: [
                        TextSpan(text: 'That\'s ${current.$2} ', style: WrappedType.heading(16, color: p.accent)),
                        TextSpan(text: current.$3),
                      ],
                    ),
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final (idx, val, label) in [
                (0, formatWrappedNumber(pulse.uniqueSongs), 'Songs'),
                (1, formatWrappedNumber(pulse.uniqueArtists), 'Artists'),
                (2, '${pulse.longestStreakDays}d', 'Streak'),
              ]) ...[
                if (idx > 0) const SizedBox(width: 8),
                Expanded(
                  child: wrappedBox(
                    color: p.cardSurface,
                    fullWidth: false,
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                    child: wrappedCol([
                      Text(val, style: WrappedType.poster(25, color: p.ink)),
                      Text(label, style: WrappedType.body(11, color: p.mutedInk)),
                    ]),
                  ),
                ),
              ],
            ],
          ),
          if (wd.length == 7 && peakMs > 0) ...[
            const SizedBox(height: 12),
            wrappedBox(
              color: p.cardSurface,
              radius: 12,
              child: wrappedCol([
                Text('${_fullDays[peakIdx]} hit hardest', style: WrappedType.heading(13.5, color: p.ink)),
                const SizedBox(height: 9),
                SizedBox(
                  height: 48,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < 7; i++)
                        wrappedBarItem(
                          heightFactor: (wd[i] / peakMs).clamp(0.14, 1.0),
                          barColor: i == peakIdx ? p.accent : p.ink.withValues(alpha: 0.35),
                          bottomLabel: _dayNames[i],
                          bottomLabelColor: i == peakIdx ? p.accent : p.mutedInk,
                          radius: 3,
                          labelSize: 10.5,
                          bottomGap: 3,
                        ),
                    ],
                  ),
                ),
              ]),
            ),
          ],
        ]));
      },
    );
  }
}

class WrappedSongQuizSlide extends StatefulWidget {
  const WrappedSongQuizSlide({
    super.key,
    required this.report,
    required this.palette,
    required this.onResolved,
    required this.onPreviewTrack,
  });

  final WrappedReport report;
  final WrappedPalette palette;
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
    _choices = songs.take(4).toList()
      ..shuffle(math.Random(widget.report.pulse.totalPlays + _winner.title.hashCode));
  }

  void _pick(WrappedTrackRef track) {
    if (_pickedId != null) return;
    HapticFeedback.mediumImpact();
    setState(() => _pickedId = track.songId);
    widget.onPreviewTrack(_winner);
    widget.onResolved();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return wrappedSlide(
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 340),
        child: _pickedId == null
            ? KeyedSubtree(
                key: const ValueKey('quiz'),
                child: wrappedCol([
                  Text('Quick — guess your #1 song.', style: WrappedType.poster(40, color: p.ink)),
                  const SizedBox(height: 4),
                  Text('Tap the track you played more than anything else.',
                      style: WrappedType.body(13, color: p.mutedInk)),
                  const SizedBox(height: 16),
                  for (final track in _choices)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 9),
                      child: GestureDetector(
                        onTap: () => _pick(track),
                        child: wrappedBox(
                          color: p.cardSurface,
                          padding: const EdgeInsets.all(10),
                          radius: 12,
                          borderColor: p.ink.withValues(alpha: 0.2),
                          child: wrappedTrackRow(
                            track,
                            titleColor: p.ink,
                            subtitleColor: p.mutedInk,
                            artSize: 44,
                            artRadius: 6,
                            titleSize: 15,
                            subtitleSize: 12,
                            gap: 11,
                            trailing: Icon(Icons.touch_app_rounded, size: 18, color: p.accent),
                          ),
                        ),
                      ),
                    ),
                ]),
              )
            : KeyedSubtree(
                key: const ValueKey('reveal'),
                child: wrappedCol([
                  wrappedPill(
                    _pickedId == _winner.songId
                        ? 'NAILED IT — YOU KNOW YOURSELF'
                        : 'PLOT TWIST — YOUR REAL #1 WAS',
                    bg: p.accent,
                    fg: p.onAccent,
                  ),
                  const SizedBox(height: 14),
                  Center(child: wrappedTrackArtwork(_winner, size: 146, radius: 14)),
                  const SizedBox(height: 16),
                  Text(_winner.title, style: WrappedType.poster(38, color: p.ink)),
                  Text(_winner.artist, style: WrappedType.heading(16.5, color: p.mutedInk)),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (text, accent) in [
                        ('${formatWrappedNumber(_winner.plays)} plays', true),
                        (formatWrappedDuration(_winner.listenedMs), false),
                        if (_winner.peakMonth != null) ('Peak: ${formatWrappedMonth(_winner.peakMonth)}', false),
                      ])
                        wrappedBox(
                          color: p.cardSurface,
                          fullWidth: false,
                          radius: 9,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Text(text,
                              style: WrappedType.heading(14.5, color: accent ? p.accent : p.ink)),
                        ),
                    ],
                  ),
                ]),
              ),
      ),
    );
  }
}

class WrappedTopFiveSongsSlide extends StatelessWidget {
  const WrappedTopFiveSongsSlide({
    super.key,
    required this.report,
    required this.palette,
    required this.activeSongId,
    required this.onPreviewTrack,
  });

  final WrappedReport report;
  final WrappedPalette palette;
  final String? activeSongId;
  final WrappedPreviewCallback onPreviewTrack;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final songs = report.obsessions.topSongs.take(5).toList();
    final maxPlays = songs.isEmpty ? 1 : math.max(1, songs.first.plays);

    return wrappedSlide(wrappedCol([
      Text('Your Top 5 on repeat.', style: WrappedType.poster(42, color: p.ink)),
      const SizedBox(height: 3),
      Text('Tap any track to preview it right here.', style: WrappedType.body(12.5, color: p.mutedInk)),
      const SizedBox(height: 14),
      for (var i = 0; i < songs.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: wrappedSelectableCard(
            selected: activeSongId == songs[i].songId,
            p: p,
            padding: const EdgeInsets.all(9),
            radius: 11,
            onTap: songs[i].isPlayable
                ? () {
                    HapticFeedback.selectionClick();
                    onPreviewTrack(songs[i]);
                  }
                : null,
            child: Column(
              children: [
                wrappedTrackRow(
                  songs[i],
                  titleColor: p.ink,
                  subtitleColor: p.mutedInk,
                  artSize: 38,
                  gap: 9,
                  leading: SizedBox(
                    width: 24,
                    child: Text('#${i + 1}',
                        style: WrappedType.poster(20, color: i == 0 ? p.accent : p.mutedInk)),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(width: 6),
                      if (activeSongId == songs[i].songId)
                        Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: WrappedEqBars(color: p.accent, size: 13),
                        ),
                      Text('${songs[i].plays}×', style: WrappedType.heading(13.5, color: p.accent)),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                wrappedProgressBar(
                  (songs[i].plays / maxPlays).clamp(0.08, 1.0),
                  fill: i == 0 ? p.accent : p.ink.withValues(alpha: 0.55),
                  track: p.ink.withValues(alpha: 0.1),
                ),
              ],
            ),
          ),
        ),
    ]));
  }
}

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
  State<WrappedArtistScratchSlide> createState() => _WrappedArtistScratchSlideState();
}

class _WrappedArtistScratchSlideState extends State<WrappedArtistScratchSlide> {
  static const int _gridCols = 12;
  static const int _gridRows = 6;
  static const int _revealCells = 40;

  final List<Offset?> _points = [];
  final Set<int> _cells = {};
  bool _revealed = false;
  int _selected = 0;

  void _scratch(Offset local, Size boxSize) {
    if (_revealed) return;
    if (local.dx < 0 ||
        local.dy < 0 ||
        local.dx > boxSize.width ||
        local.dy > boxSize.height) {
      return;
    }
    final prev = _points.isNotEmpty ? _points.last : null;
    _points.add(local);
    var added = false;
    void mark(Offset pt) {
      final gx = ((pt.dx / boxSize.width) * _gridCols).floor().clamp(0, _gridCols - 1);
      final gy = ((pt.dy / boxSize.height) * _gridRows).floor().clamp(0, _gridRows - 1);
      if (_cells.add(gy * _gridCols + gx)) added = true;
    }

    mark(local);
    if (prev != null) {
      final dist = (local - prev).distance;
      final steps = (dist / 12).floor();
      for (var i = 1; i < steps; i++) {
        mark(Offset.lerp(prev, local, i / steps)!);
      }
    }
    if (added) HapticFeedback.selectionClick();
    if (_cells.length >= _revealCells) {
      _revealNow();
    } else {
      setState(() {});
    }
  }

  void _endStroke() {
    if (!_revealed && _points.isNotEmpty) _points.add(null);
  }

  void _revealNow() {
    if (_revealed) return;
    HapticFeedback.heavyImpact();
    setState(() => _revealed = true);
    widget.onResolved();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final artists = widget.report.obsessions.topArtists.take(5).toList();
    if (artists.isEmpty) return const SizedBox.shrink();
    final active = artists[_selected.clamp(0, artists.length - 1)];

    return wrappedSlide(wrappedCol([
      Text(
        _revealed
            ? 'Your #1 Artist of ${widget.report.year ?? DateTime.now().year}.'
            : 'Scratch to reveal your #1 artist.',
        style: WrappedType.heading(15, color: p.accent),
      ),
      const SizedBox(height: 12),
      if (!_revealed) ...[
        LayoutBuilder(
          builder: (_, c) {
            final boxSize = Size(c.maxWidth, 200);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) {},
              onHorizontalDragUpdate: (_) {},
              onVerticalDragStart: (_) {},
              onVerticalDragUpdate: (_) {},
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (e) => _scratch(e.localPosition, boxSize),
                onPointerMove: (e) => _scratch(e.localPosition, boxSize),
                onPointerUp: (_) => _endStroke(),
                onPointerCancel: (_) => _endStroke(),
                child: Container(
                  width: boxSize.width,
                  height: boxSize.height,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: p.bgStart,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.accent.withValues(alpha: 0.7), width: 1.5),
                  ),
                  child: Stack(
                    children: [
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(artists.first.name.toUpperCase(),
                                  textAlign: TextAlign.center,
                                  style: WrappedType.poster(48, color: p.accent)),
                              Text(formatWrappedDuration(artists.first.listenedMs),
                                  style: WrappedType.heading(17, color: p.ink)),
                            ],
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: CustomPaint(painter: _MobileScratchFoilPainter(points: _points, palette: p)),
                      ),
                      if (_points.isEmpty)
                        Center(
                          child: IgnorePointer(
                            child: wrappedBox(
                              color: const Color(0xDD111111),
                              fullWidth: false,
                              radius: 999,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.auto_awesome_rounded, size: 15, color: p.accent),
                                  const SizedBox(width: 6),
                                  Text('RUB HERE TO SCRATCH', style: WrappedType.heading(12, color: p.accent)),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: wrappedProgressBar((_cells.length / _revealCells).clamp(0.0, 1.0),
                  fill: p.accent, track: p.ink.withValues(alpha: 0.16), height: 5),
            ),
            const SizedBox(width: 10),
            TextButton(
              onPressed: _revealNow,
              style: TextButton.styleFrom(
                  foregroundColor: p.accent, padding: const EdgeInsets.symmetric(horizontal: 8)),
              child: const Text('Reveal now'),
            ),
          ],
        ),
      ] else ...[
        Text(artists.first.name.toUpperCase(), style: WrappedType.poster(54, color: p.ink)),
        const SizedBox(height: 4),
        Text(
          '${formatWrappedDuration(artists.first.listenedMs)} listened — ${(artists.first.share * 100).round()}% of your year.',
          style: WrappedType.body(13.5, color: p.mutedInk),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < artists.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: wrappedSelectableCard(
              selected: _selected == i,
              p: p,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _selected = i);
              },
              child: Row(
                children: [
                  SizedBox(
                    width: 26,
                    child: Text('#${i + 1}',
                        style: WrappedType.poster(20, color: i == 0 ? p.accent : p.mutedInk)),
                  ),
                  Expanded(
                      child: wrappedEllipsis(artists[i].name, WrappedType.heading(14.5, color: p.ink))),
                  Text(formatWrappedDuration(artists[i].listenedMs),
                      style: WrappedType.heading(13, color: p.accent)),
                ],
              ),
            ),
          ),
        if (active.topTrackTitle != null || active.peakMonth != null) ...[
          const SizedBox(height: 4),
          Text(
            [
              if (active.topTrackTitle != null) 'Top track: "${active.topTrackTitle}"',
              if (active.peakMonth != null) 'Peak: ${formatWrappedMonth(active.peakMonth)}',
            ].join('  •  '),
            style: WrappedType.body(12, color: p.mutedInk),
          ),
        ],
      ],
    ]));
  }
}

class _MobileScratchFoilPainter extends CustomPainter {
  _MobileScratchFoilPainter({required this.points, required this.palette});

  final List<Offset?> points;
  final WrappedPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas
      ..saveLayer(rect, Paint())
      ..drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [palette.accent, palette.secondary, palette.bgEnd],
          ).createShader(rect),
      );
    final stripe = Paint()..color = Colors.white.withValues(alpha: 0.16)..strokeWidth = 9;
    for (var x = -size.height; x < size.width + size.height; x += 26) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), stripe);
    }
    final strokeEraser = Paint()
      ..blendMode = BlendMode.clear
      ..style = PaintingStyle.stroke
      ..strokeWidth = 36
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final dotEraser = Paint()..blendMode = BlendMode.clear;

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
  bool shouldRepaint(covariant _MobileScratchFoilPainter old) => old.points.length != points.length;
}

typedef _Confession = ({
  String badge,
  String headline,
  String detail,
  WrappedTrackRef? track,
  WrappedTrackRef? compareTrack,
});

class WrappedConfessionsSlide extends StatefulWidget {
  const WrappedConfessionsSlide({
    super.key,
    required this.report,
    required this.palette,
    required this.onPreviewTrack,
  });

  final WrappedReport report;
  final WrappedPalette palette;
  final WrappedPreviewCallback onPreviewTrack;

  @override
  State<WrappedConfessionsSlide> createState() => _WrappedConfessionsSlideState();
}

class _WrappedConfessionsSlideState extends State<WrappedConfessionsSlide> {
  late final List<_Confession> _cards;
  int _idx = 0;

  @override
  void initState() {
    super.initState();
    final obs = widget.report.obsessions;
    final pulse = widget.report.pulse;
    _Confession item(String badge, String headline, String detail,
            {WrappedTrackRef? track, WrappedTrackRef? compare}) =>
        (badge: badge, headline: headline, detail: detail, track: track, compareTrack: compare);
    _cards = [
      if (obs.repeatAnthem != null && obs.repeatAnthemPeakDayPlays >= 3)
        item(
          'Binge Alert',
          '${obs.repeatAnthemPeakDayPlays}× IN ONE DAY',
          '${obs.repeatAnthemDay != null ? 'On ${formatWrappedShortDate(obs.repeatAnthemDay!)}, you' : 'In one day, you'} put "${obs.repeatAnthem!.title}" on loop. Everything okay?',
          track: obs.repeatAnthem,
        ),
      if (obs.lateNightTrack != null && obs.lateNightTrackPlays >= 2)
        item(
          'After Midnight',
          '${obs.lateNightTrackPlays} LATE-NIGHT PLAYS',
          'Between midnight and 5 AM, you kept reaching for "${obs.lateNightTrack!.title}".',
          track: obs.lateNightTrack,
        ),
      if (pulse.firstTrack != null && obs.topSongs.isNotEmpty)
        item(
          'How It Started vs. Ended',
          'FIRST PLAY ON ${pulse.firstTrackDay != null ? formatWrappedShortDate(pulse.firstTrackDay!) : 'Day 1'}'
              .toUpperCase(),
          'You started with "${pulse.firstTrack!.title}" — and crowned "${obs.topSongs.first.title}".',
          track: pulse.firstTrack,
          compare: obs.topSongs.first,
        ),
      if (pulse.biggestDay != null)
        item(
          'Biggest Marathon',
          formatWrappedDuration(pulse.biggestDay!.listenedMs).toUpperCase(),
          '${formatWrappedDate(pulse.biggestDay!.localDay)} — ${pulse.biggestDay!.plays} plays in 24 hours${pulse.biggestDay!.topArtist != null ? ', led by ${pulse.biggestDay!.topArtist}' : ''}.',
          track: pulse.biggestDay!.topTrack,
        ),
      if (pulse.longestSessionMs >= 30 * 60 * 1000)
        item(
          'Unbroken Session',
          formatWrappedDuration(pulse.longestSessionMs).toUpperCase(),
          '${pulse.longestSessionTracks} tracks straight without stopping${pulse.longestSessionDay != null ? ' on ${formatWrappedShortDate(pulse.longestSessionDay!)}' : ''}.',
        ),
    ];
  }

  void _selectCard(int next) {
    HapticFeedback.selectionClick();
    setState(() => _idx = next % _cards.length);
  }

  Widget _trackPill(WrappedPalette p, WrappedTrackRef track, String? tag) => GestureDetector(
        onTap: track.isPlayable
            ? () {
                HapticFeedback.selectionClick();
                widget.onPreviewTrack(track);
              }
            : null,
        child: wrappedBox(
          color: Colors.black.withValues(alpha: 0.22),
          padding: const EdgeInsets.all(8),
          child: wrappedTrackRow(
            track,
            titleColor: p.ink,
            subtitleColor: p.mutedInk,
            artSize: 38,
            titleSize: 13.5,
            subtitleSize: 11,
            gap: 9,
            tag: tag,
            tagColor: p.accent,
            trailing: track.isPlayable
                ? Icon(Icons.play_circle_outline_rounded, color: p.accent, size: 20)
                : null,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (_cards.isEmpty) return const SizedBox.shrink();
    final p = widget.palette;
    final card = _cards[_idx];

    return wrappedSlide(wrappedCol([
      Text('Let\'s talk about your habits.', style: WrappedType.poster(38, color: p.ink)),
      const SizedBox(height: 3),
      Text('Tap the card to flip (${_idx + 1}/${_cards.length}).',
          style: WrappedType.body(12.5, color: p.mutedInk)),
      const SizedBox(height: 16),
      GestureDetector(
        onTap: () => _selectCard(_idx + 1),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          child: wrappedBox(
            key: ValueKey(_idx),
            color: p.cardSurface,
            padding: const EdgeInsets.all(18),
            radius: 16,
            borderColor: p.accent.withValues(alpha: 0.45),
            borderWidth: 1.2,
            child: wrappedCol([
              Row(
                children: [
                  wrappedPill(card.badge,
                      bg: p.accent, fg: p.onAccent, padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4)),
                  const Spacer(),
                  Text('Tap to flip →', style: WrappedType.heading(11.5, color: p.mutedInk)),
                ],
              ),
              const SizedBox(height: 14),
              Text(card.headline, style: WrappedType.poster(42, color: p.ink)),
              const SizedBox(height: 6),
              Text(card.detail, style: WrappedType.body(13.5, color: p.mutedInk)),
              if (card.track != null) ...[
                const SizedBox(height: 14),
                _trackPill(p, card.track!, card.compareTrack != null ? 'First play' : null),
              ],
              if (card.compareTrack != null) ...[
                const SizedBox(height: 7),
                _trackPill(p, card.compareTrack!, '#1 Anthem'),
              ],
            ]),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < _cards.length; i++)
            GestureDetector(
              onTap: () => _selectCard(i),
              child: Container(
                width: _idx == i ? 22 : 7,
                height: 7,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: _idx == i ? p.accent : p.ink.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
        ],
      ),
    ]));
  }
}

class WrappedInteractiveGenreSlide extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final p = palette;
    final subs = dna.topSubGenres.take(6).toList();

    return WrappedLocalState<int>(
      initial: 0,
      builder: (_, selected, setSelected) {
        final active = subs.isNotEmpty ? subs[selected.clamp(0, subs.length - 1)] : null;
        return wrappedSlide(wrappedCol([
          wrappedGenreRangeHeader(
            dna,
            p,
            label: 'Your Genre DNA',
            labelSize: 14,
            titleSize: 52,
            scoreSize: 26,
            rangeLabelSize: 9.5,
            titleGap: 0,
          ),
          Text('${dna.diversityTier} — ${dna.uniqueGenreCount} sub-genres. Tap any genre to hear it.',
              style: WrappedType.body(13, color: p.mutedInk)),
          const SizedBox(height: 14),
          WrappedGenreDnaBar(families: dna.families, height: 18),
          const SizedBox(height: 12),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (var i = 0; i < subs.length; i++)
                wrappedChoicePill(
                  label: '${subs[i].name} ${(subs[i].share * 100).round()}%',
                  selected: selected == i,
                  p: p,
                  fontSize: 12.5,
                  onTap: () {
                    setSelected(i);
                    final t = subs[i].featuredTrack;
                    if (t != null && t.isPlayable) onPreviewTrack(t);
                  },
                ),
            ],
          ),
          if (active != null) ...[
            const SizedBox(height: 12),
            wrappedBox(
              color: p.cardSurface,
              child: wrappedCol([
                Text('${active.name} · ${formatWrappedDuration(active.listenedMs)}',
                    style: WrappedType.heading(14, color: p.accent)),
                if (active.topArtist != null)
                  Text('Led by ${active.topArtist}', style: WrappedType.body(12.5, color: p.ink)),
              ]),
            ),
          ],
          if (dna.crossovers.isNotEmpty) ...[
            const SizedBox(height: 10),
            wrappedBox(
              color: p.cardSurface,
              child: wrappedCol([
                Text('Wildest session crossover', style: WrappedType.heading(11.5, color: p.accent)),
                Text('${dna.crossovers.first.fromGenre} ↔ ${dna.crossovers.first.toGenre}',
                    style: WrappedType.heading(17, color: p.ink)),
                Text('${dna.crossovers.first.transitions} back-to-back switches.',
                    style: WrappedType.body(12, color: p.mutedInk)),
              ]),
            ),
          ],
        ]));
      },
    );
  }
}

class WrappedInteractiveSeasonsSlide extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final p = palette;
    final peakKey = seasons.buckets
        .fold<WrappedSeasonBucket>(
            seasons.buckets.first, (best, b) => b.listenedMs > best.listenedMs ? b : best)
        .key;

    return WrappedLocalState<String>(
      initial: peakKey,
      builder: (_, selectedKey, setSelectedKey) {
        final selected = seasons.buckets
            .firstWhere((b) => b.key == selectedKey, orElse: () => seasons.buckets.first);
        return wrappedSlide(wrappedCol([
          Text('Your musical seasons.', style: WrappedType.heading(14, color: p.accent)),
          const SizedBox(height: 4),
          Text(seasons.headline ?? 'How your sound shifted all year',
              style: WrappedType.heading(20, color: p.ink)),
          const SizedBox(height: 3),
          Text('Tap any month bar to hear what defined it.',
              style: WrappedType.body(12, color: p.mutedInk)),
          const SizedBox(height: 16),
          WrappedSeasonsRibbon(
            buckets: seasons.buckets,
            ink: p.ink,
            mutedInk: p.mutedInk,
            height: 138,
            selectedKey: selectedKey,
            onSelect: (bucket) {
              HapticFeedback.selectionClick();
              setSelectedKey(bucket.key);
              final track = bucket.signatureTrack;
              if (track != null && track.isPlayable) onPreviewTrack(track);
            },
          ),
          const SizedBox(height: 12),
          wrappedBox(
            color: p.cardSurface,
            radius: 11,
            borderColor: p.accent.withValues(alpha: 0.35),
            child: wrappedCol([
              Row(
                children: [
                  Text('${selected.label} Spotlight', style: WrappedType.heading(13.5, color: p.accent)),
                  const Spacer(),
                  Text('${formatWrappedDuration(selected.listenedMs)} • ${selected.plays} plays',
                      style: WrappedType.body(11.5, color: p.mutedInk)),
                ],
              ),
              const SizedBox(height: 3),
              Text(selected.topSubGenre ?? selected.topArtist ?? 'Active month',
                  style: WrappedType.heading(16.5, color: p.ink)),
              if (selected.signatureTrack != null)
                wrappedEllipsis('Anthem: ${selected.signatureTrack!.title}',
                    WrappedType.body(12, color: p.mutedInk)),
            ]),
          ),
        ]));
      },
    );
  }
}

class WrappedInteractiveCircadianSlide extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final p = palette;
    var best = 0;
    for (var i = 1; i < circadian.windows.length; i++) {
      if (circadian.windows[i].listenedMs > circadian.windows[best].listenedMs) best = i;
    }

    return WrappedLocalState<int>(
      initial: best,
      builder: (_, selected, setSelected) => wrappedSlide(wrappedCol([
        Text('Your 24-hour soundtrack.', style: WrappedType.heading(14, color: p.accent)),
        const SizedBox(height: 8),
        Center(child: WrappedCircadianClock(circadian: circadian, ink: p.ink, mutedInk: p.mutedInk, size: 168)),
        const SizedBox(height: 12),
        for (var i = 0; i < circadian.windows.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: wrappedSelectableCard(
              selected: selected == i,
              p: p,
              radius: 9,
              onTap: () {
                HapticFeedback.selectionClick();
                setSelected(i);
                final t = circadian.windows[i].signatureTrack;
                if (t != null && t.isPlayable) onPreviewTrack(t);
              },
              child: Row(
                children: [
                  SizedBox(
                    width: 78,
                    child: Text(circadian.windows[i].label,
                        style: WrappedType.heading(12.5, color: selected == i ? p.accent : p.mutedInk)),
                  ),
                  Expanded(
                    child: wrappedEllipsis(
                      circadian.windows[i].topGenre ?? circadian.windows[i].topArtist ?? '—',
                      WrappedType.heading(14, color: p.ink),
                    ),
                  ),
                  Text('${(circadian.windows[i].share * 100).round()}%',
                      style: WrappedType.heading(13, color: p.accent)),
                ],
              ),
            ),
          ),
      ])),
    );
  }
}

class WrappedInteractiveEraSlide extends StatelessWidget {
  const WrappedInteractiveEraSlide({super.key, required this.timeMachine, required this.palette});

  final WrappedTimeMachine timeMachine;
  final WrappedPalette palette;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    var best = 0;
    for (var i = 1; i < timeMachine.decades.length; i++) {
      if (timeMachine.decades[i].share > timeMachine.decades[best].share) best = i;
    }

    return WrappedLocalState<int>(
      initial: best,
      builder: (_, selectedIdx, setSelectedIdx) {
        final selected = timeMachine.decades.isNotEmpty
            ? timeMachine.decades[selectedIdx.clamp(0, timeMachine.decades.length - 1)]
            : null;
        return wrappedSlide(wrappedCol([
          Text('Your musical soul lives in', style: WrappedType.heading(15, color: p.mutedInk)),
          WrappedCountUp(
            target: timeMachine.medianYear,
            builder: (v) => Text('$v', style: WrappedType.poster(84, color: p.accent)),
          ),
          Text(timeMachine.eraLabel.toUpperCase(), style: WrappedType.heading(20, color: p.ink)),
          const SizedBox(height: 14),
          if (timeMachine.decades.isNotEmpty) ...[
            WrappedDecadeBars(
              decades: timeMachine.decades,
              accent: p.accent,
              ink: p.ink,
              mutedInk: p.mutedInk,
              height: 122,
              selectedIndex: selectedIdx,
              onSelect: setSelectedIdx,
            ),
            if (selected?.definingAlbum != null) ...[
              const SizedBox(height: 12),
              wrappedBox(
                color: p.cardSurface,
                child: wrappedCol([
                  Text('Defining ${selected!.label} album', style: WrappedType.heading(11.5, color: p.accent)),
                  wrappedEllipsis(
                    '${selected.definingAlbum!.title} — ${selected.definingAlbum!.artist}',
                    WrappedType.heading(15, color: p.ink),
                  ),
                ]),
              ),
            ],
          ],
        ]));
      },
    );
  }
}
