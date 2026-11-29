import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Animated equalizer bars for the album or playlist that owns the queue.
///
/// They dance while [playing] and the app is in the foreground, then settle
/// into a static equalizer profile while playback is paused.
class PlayingBars extends StatefulWidget {
  const PlayingBars({
    super.key,
    required this.playing,
    required this.color,
    this.size = 16,
    this.barCount = 4,
  });

  final bool playing;
  final Color color;
  final double size;
  final int barCount;

  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // 1 while dancing, 0 while settled. Cross-fading between the two shapes
  // stops the bars jumping when playback is paused or resumed.
  late final AnimationController _blend;
  final ValueNotifier<double> _phase = ValueNotifier<double>(0);
  Timer? _timer;
  late final List<double> _phases;
  late final List<double> _cycles;
  bool _foreground = true;
  bool _tickerEnabled = true;

  static const Duration _blendDuration = Duration(milliseconds: 260);
  static const int _cycleMs = 4000;
  // ~24 fps via Timer (not a 60 fps Ticker) so Flutter skips compositeFrame()
  // and lets Impeller sleep between bar updates.
  static const Duration _frameInterval = Duration(milliseconds: 42);

  @override
  void initState() {
    super.initState();
    final random = Random(widget.barCount * 7 + 13);
    _phases = List.generate(widget.barCount, (_) => random.nextDouble());
    _cycles = List.generate(
      widget.barCount,
      (_) => (3 + random.nextInt(4)).toDouble(),
    );
    WidgetsBinding.instance.addObserver(this);
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    _foreground =
        lifecycleState == null || lifecycleState == AppLifecycleState.resumed;
    _blend = AnimationController(
      vsync: this,
      duration: _blendDuration,
      value: _shouldDance ? 1 : 0,
    );
    _syncAnimation();
  }

  bool get _shouldDance => widget.playing && _foreground && _tickerEnabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.of(context);
    if (_tickerEnabled == enabled) return;
    _tickerEnabled = enabled;
    _syncAnimation(fade: false);
  }

  @override
  void didUpdateWidget(PlayingBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _syncAnimation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_foreground == foreground) return;
    _foreground = foreground;
    _syncAnimation(fade: foreground);
  }

  void _syncAnimation({bool fade = true}) {
    if (_shouldDance) {
      _timer ??= Timer.periodic(_frameInterval, (_) {
        _phase.value = (_phase.value + _frameInterval.inMilliseconds / _cycleMs) % 1;
      });
      if (fade) {
        _blend.forward();
      } else {
        _blend.value = 1;
      }
      return;
    }

    _timer?.cancel();
    _timer = null;
    if (fade) {
      _blend.reverse();
    } else {
      _blend.value = 0;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _blend.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _BarsPainter(
            animation: _phase,
            blend: _blend,
            phases: _phases,
            cycles: _cycles,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.animation,
    required this.blend,
    required this.phases,
    required this.cycles,
    required this.color,
  }) : super(repaint: Listenable.merge([animation, blend]));

  final ValueListenable<double> animation;
  final Animation<double> blend;
  final List<double> phases;
  final List<double> cycles;
  final Color color;

  static const _minimumHeight = 0.28;

  @override
  void paint(Canvas canvas, Size size) {
    if (phases.isEmpty) return;

    final barWidth = size.width * 0.62 / phases.length;
    final gap = (size.width - barWidth * phases.length) / (phases.length + 1);
    final paint = Paint()..color = color;

    for (var i = 0; i < phases.length; i++) {
      final wave = 0.5 +
          0.5 * sin((animation.value * cycles[i] + phases[i]) * 2 * pi);
      // Settled: a gentle static profile so it still reads as an equalizer.
      final settled = 0.18 * (1 + (i % 2));
      final level = settled + (wave - settled) * blend.value;
      final factor = _minimumHeight + (1 - _minimumHeight) * level;
      final height = size.height * factor;
      final rect = Rect.fromLTWH(
        gap + i * (barWidth + gap),
        size.height - height,
        barWidth,
        height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(barWidth / 2)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.animation != animation ||
      oldDelegate.blend != blend;
}
