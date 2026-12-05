import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

class AdaptiveMarqueeText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final double height;
  final double velocity;
  final Duration startPause;
  final double gapWidth;

  const AdaptiveMarqueeText({
    super.key,
    required this.text,
    this.style,
    required this.height,
    this.velocity = 30.0,
    this.startPause = const Duration(milliseconds: 1500),
    this.gapWidth = 48.0,
  });

  static TextPainter createTextPainter({
    required String text,
    required TextStyle? style,
    required TextScaler textScaler,
  }) =>
      TextPainter(
        text: TextSpan(text: text, style: style),
        maxLines: 1,
        textDirection: TextDirection.ltr,
        textScaler: textScaler,
      )..layout();

  static double measureTextWidth({
    required String text,
    required TextStyle? style,
    required TextScaler textScaler,
  }) =>
      createTextPainter(text: text, style: style, textScaler: textScaler).width;

  static bool textOverflows({
    required String text,
    required TextStyle? style,
    required TextScaler textScaler,
    required double maxWidth,
  }) =>
      maxWidth.isFinite &&
      maxWidth > 0 &&
      measureTextWidth(text: text, style: style, textScaler: textScaler) >
          maxWidth;

  @override
  State<AdaptiveMarqueeText> createState() => _AdaptiveMarqueeTextState();
}

class _AdaptiveMarqueeTextState extends State<AdaptiveMarqueeText>
    with SingleTickerProviderStateMixin {
  static const _widthEpsilon = 0.5;
  static const _textWidthBuffer = 12.0;

  late final _controller = AnimationController(vsync: this);
  double? _cachedTextWidth;
  TextScaler? _cachedTextScaler;
  double? _containerWidth;
  int _generation = 0;
  bool _reconfigureScheduled = false;
  bool _initialPauseComplete = false;

  @override
  void didUpdateWidget(AdaptiveMarqueeText old) {
    super.didUpdateWidget(old);
    final contentChanged = old.text != widget.text || old.style != widget.style;
    if (contentChanged) {
      _cachedTextWidth = null;
      _cachedTextScaler = null;
      _initialPauseComplete = false;
    }
    if (contentChanged ||
        old.velocity != widget.velocity ||
        old.startPause != widget.startPause ||
        old.gapWidth != widget.gapWidth) {
      _scheduleReconfigure();
    }
  }

  @override
  void dispose() {
    _generation++;
    _controller.dispose();
    super.dispose();
  }

  void _ensureMeasured(TextScaler textScaler) {
    if (_cachedTextWidth != null && _cachedTextScaler == textScaler) return;
    _cachedTextScaler = textScaler;
    _cachedTextWidth = AdaptiveMarqueeText.measureTextWidth(
      text: widget.text,
      style: widget.style,
      textScaler: textScaler,
    );
  }

  void _scheduleReconfigure() {
    if (_reconfigureScheduled) return;
    _reconfigureScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _reconfigureScheduled = false;
      if (mounted) _reconfigureAndStart();
    });
  }

  void _reconfigureAndStart() {
    final textWidth = _cachedTextWidth;
    final containerWidth = _containerWidth;
    _generation++;
    _initialPauseComplete = false;

    if (textWidth == null ||
        containerWidth == null ||
        textWidth <= containerWidth) {
      _controller
        ..stop()
        ..value = 0;
      return;
    }

    final durationMs = ((textWidth + widget.gapWidth) / widget.velocity * 1000)
        .round()
        .clamp(2000, 60000);
    _controller
      ..stop()
      ..duration = Duration(milliseconds: durationMs)
      ..value = 0;
    _runLoop(_generation);
  }

  Future<void> _runLoop(int generation) async {
    if (!mounted || generation != _generation) return;
    await Future<void>.delayed(widget.startPause);
    if (!mounted || generation != _generation) return;
    _initialPauseComplete = true;
    _controller.repeat();
  }

  @override
  Widget build(BuildContext context) {
    _ensureMeasured(MediaQuery.textScalerOf(context));

    return LayoutBuilder(
      builder: (_, constraints) {
        final maxWidth = constraints.maxWidth;
        if (!maxWidth.isFinite || maxWidth <= 0) {
          return SizedBox(height: widget.height);
        }

        if (_containerWidth == null ||
            (_containerWidth! - maxWidth).abs() > _widthEpsilon) {
          _containerWidth = maxWidth;
          _scheduleReconfigure();
        }

        final rawTextWidth = _cachedTextWidth ?? 0;
        if (rawTextWidth <= maxWidth) {
          return SizedBox(
            height: widget.height,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                widget.text,
                style: widget.style,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.start,
              ),
            ),
          );
        }

        final textWidth = rawTextWidth + _textWidthBuffer;
        final scrollDistance = textWidth + widget.gapWidth;
        Widget buildCopy() => SizedBox(
              width: textWidth,
              child: OverflowBox(
                alignment: Alignment.centerLeft,
                minWidth: 0,
                maxWidth: double.infinity,
                child: Text(
                  widget.text,
                  style: widget.style,
                  maxLines: 1,
                  overflow: TextOverflow.visible,
                  softWrap: false,
                  textAlign: TextAlign.start,
                ),
              ),
            );

        return RepaintBoundary(
          child: ClipRect(
            child: SizedBox(
              width: maxWidth,
              height: widget.height,
              child: AnimatedBuilder(
                animation: _controller,
                child: OverflowBox(
                  alignment: Alignment.centerLeft,
                  minWidth: 0,
                  maxWidth: double.infinity,
                  child: SizedBox(
                    width: textWidth * 2 + widget.gapWidth,
                    child: Row(
                      children: [
                        buildCopy(),
                        SizedBox(width: widget.gapWidth),
                        buildCopy(),
                      ],
                    ),
                  ),
                ),
                builder: (_, child) => Transform.translate(
                  offset: Offset(
                    _initialPauseComplete
                        ? -scrollDistance * _controller.value
                        : 0.0,
                    0,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
