import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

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
  static const _blendDuration = Duration(milliseconds: 260);
  static const _cycleMs = 4000;
  static const _frameInterval = Duration(milliseconds: 42);

  late final AnimationController _blend;
  final _phase = ValueNotifier<double>(0);
  Timer? _timer;
  late final List<double> _phases;
  late final List<double> _cycles;
  bool _foreground = true;
  bool _tickerEnabled = true;

  bool get _shouldDance => widget.playing && _foreground && _tickerEnabled;

  @override
  void initState() {
    super.initState();
    final random = Random(widget.barCount * 7 + 13);
    _phases = List.generate(widget.barCount, (_) => random.nextDouble());
    _cycles =
        List.generate(widget.barCount, (_) => (3 + random.nextInt(4)).toDouble());
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _blend = AnimationController(
      vsync: this,
      duration: _blendDuration,
      value: _shouldDance ? 1 : 0,
    );
    _syncAnimation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (_tickerEnabled == enabled) return;
    _tickerEnabled = enabled;
    _syncAnimation(fade: false);
  }

  @override
  void didUpdateWidget(PlayingBars old) {
    super.didUpdateWidget(old);
    if (old.playing != widget.playing) _syncAnimation();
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
        _phase.value =
            (_phase.value + _frameInterval.inMilliseconds / _cycleMs) % 1;
      });
      fade ? _blend.forward() : _blend.value = 1;
      return;
    }
    _timer?.cancel();
    _timer = null;
    fade ? _blend.reverse() : _blend.value = 0;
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
  Widget build(BuildContext context) => SizedBox.square(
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

  static const _minHeight = 0.28;

  @override
  void paint(Canvas canvas, Size size) {
    if (phases.isEmpty) return;
    final barWidth = size.width * 0.62 / phases.length;
    final gap = (size.width - barWidth * phases.length) / (phases.length + 1);
    final paint = Paint()..color = color;

    for (var i = 0; i < phases.length; i++) {
      final wave =
          0.5 + 0.5 * sin((animation.value * cycles[i] + phases[i]) * 2 * pi);
      final settled = 0.18 * (1 + (i % 2));
      final level = settled + (wave - settled) * blend.value;
      final height = size.height * (_minHeight + (1 - _minHeight) * level);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            gap + i * (barWidth + gap),
            size.height - height,
            barWidth,
            height,
          ),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.color != color ||
      old.animation != animation ||
      old.blend != blend;
}
