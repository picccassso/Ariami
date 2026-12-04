import 'dart:async';
import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../services/api/connection_service.dart';
import 'wrapped_palettes.dart';
import 'wrapped_story_screen.dart';

class WrappedEntryBanner extends StatefulWidget {
  const WrappedEntryBanner({
    super.key,
    this.seasonalOnly = false,
  });

  final bool seasonalOnly;

  @override
  State<WrappedEntryBanner> createState() => _WrappedEntryBannerState();
}

class _WrappedEntryBannerState extends State<WrappedEntryBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  WrappedYearsSummary? _years;
  bool _loaded = false;
  bool _dismissed = false;
  bool _seen = false;

  String get _dismissKey =>
      'wrapped_home_banner_dismissed_${DateTime.now().year}';
  String get _seenKey => 'wrapped_seen_${DateTime.now().year}';

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (disableMotion) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      unawaited(_controller.repeat());
    }
  }

  Future<void> _load() async {
    if (widget.seasonalOnly) {
      if (!isWrappedSeasonNow()) {
        if (mounted) setState(() => _loaded = true);
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getBool(_seenKey) ?? false;
      final dismissed = prefs.getBool(_dismissKey) ?? false;
      _seen = seen;
      _dismissed = dismissed;
    }

    final client = ConnectionService().apiClient;
    if (client == null || !ConnectionService().isConnected) {
      if (mounted) setState(() => _loaded = true);
      return;
    }
    try {
      final summary = await client.getWrappedYears();
      if (!mounted) return;
      setState(() {
        _years = summary;
        _loaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _dismiss() async {
    setState(() => _dismissed = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_dismissKey, true);
  }

  Future<void> _openWrapped() async {
    final years = _years;
    if (years == null) return;
    if (!_seen && widget.seasonalOnly) {
      setState(() => _seen = true);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_seenKey, true);
    }
    if (!mounted) return;
    unawaited(
      openAriamiWrapped(
        context: context,
        yearsSummary: years,
        initialScope: WrappedScope.year,
        initialYear: years.currentYear,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final years = _years;
    if (years == null) return const SizedBox.shrink();
    final displayYear = years.currentYear;
    final hasThisYear = years.currentYearPlays >= years.minPlaysThreshold;
    if (widget.seasonalOnly && !hasThisYear) {
      return const SizedBox.shrink();
    }

    // Once the user has already seen (or dismissed) Wrapped, show the compact
    // square "Ariami Wrapped" cover tile under "Recently played", matching Desktop.
    if (widget.seasonalOnly && (_seen || _dismissed)) {
      final cs = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Recently played',
              style: WrappedType.heading(20, color: cs.onSurface),
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: _openWrapped,
              child: SizedBox(
                width: 140,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 140,
                      height: 140,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF1A0724),
                            Color(0xFF7B19C7),
                            Color(0xFFD92B1C),
                          ],
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        children: [
                          Positioned(
                            right: -24,
                            top: -24,
                            child: Container(
                              width: 98,
                              height: 98,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  width: 1.2,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            right: -12,
                            top: -12,
                            child: Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  width: 1.2,
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(5),
                                  child: Image.asset(
                                    'assets/Ariami_icon.png',
                                    width: 22,
                                    height: 22,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '$displayYear',
                                  style: WrappedType.poster(
                                    46,
                                    color: const Color(0xFFD6FF3F),
                                  ),
                                ),
                                Text(
                                  'WRAPPED',
                                  style: WrappedType.heading(
                                    12,
                                    color: const Color(0xFFFFFAF2),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Ariami Wrapped',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedType.heading(14.5, color: cs.onSurface),
                    ),
                    Text(
                      '$displayYear in review',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedType.body(12, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final subtitle = hasThisYear
        ? 'Quizzes, confessions, Genre DNA, Top 5 & IG posters.'
        : 'Play ${math.max(1, years.minPlaysThreshold - years.currentYearPlays)} more tracks to unlock $displayYear Wrapped.';

    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        widget.seasonalOnly ? 12 : 8,
        16,
        widget.seasonalOnly ? 8 : 10,
      ),
      child: GestureDetector(
        onTap: _openWrapped,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFD92B1C).withValues(alpha: 0.28),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) => CustomPaint(
              painter: _MobileFestivalBannerPainter(_controller.value),
              child: child,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Image.asset(
                          'assets/Ariami_icon.png',
                          width: 18,
                          height: 18,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD6FF3F),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isWrappedSeasonNow()
                              ? 'ARIAMI WRAPPED'
                              : 'ARIAMI WRAPPED · LIVE',
                          style: WrappedType.heading(
                            10.5,
                            color: const Color(0xFF14160A),
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (widget.seasonalOnly)
                        GestureDetector(
                          onTap: _dismiss,
                          child: const Padding(
                            padding: EdgeInsets.all(2),
                            child: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: Color(0xCCFFFFFF),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'UNWRAP YOUR $displayYear',
                              style: WrappedType.poster(
                                32,
                                color: const Color(0xFFFFFAF2),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              style: WrappedType.body(
                                12.5,
                                color: const Color(0xFFFFF2E2)
                                    .withValues(alpha: 0.92),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD6FF3F),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              hasThisYear ? 'UNWRAP' : 'VIEW',
                              style: WrappedType.heading(
                                13,
                                color: const Color(0xFF14160A),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.arrow_forward_rounded,
                              size: 15,
                              color: Color(0xFF14160A),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileFestivalBannerPainter extends CustomPainter {
  _MobileFestivalBannerPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final phase = progress * math.pi * 2;

    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(-1 + 0.35 * math.sin(phase), -1),
          end: Alignment(1, 1 + 0.3 * math.cos(phase)),
          colors: const [
            Color(0xFF1A0724),
            Color(0xFF7B19C7),
            Color(0xFFD92B1C),
          ],
        ).createShader(rect),
    );

    final ribbon = Path()
      ..moveTo(size.width * (0.55 + 0.08 * math.sin(phase)), 0)
      ..lineTo(size.width * (0.82 + 0.06 * math.cos(phase)), 0)
      ..lineTo(size.width * (0.66 + 0.06 * math.sin(phase)), size.height)
      ..lineTo(size.width * (0.38 + 0.08 * math.cos(phase)), size.height)
      ..close();
    canvas.drawPath(
      ribbon,
      Paint()..color = const Color(0xFFFF5C8A).withValues(alpha: 0.34),
    );

    final orb = Offset(
      size.width * (0.16 + 0.1 * math.cos(phase)),
      size.height * (0.25 + 0.2 * math.sin(phase)),
    );
    canvas.drawCircle(
      orb,
      size.height * 0.7,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF4CF4FF).withValues(alpha: 0.28),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: orb, radius: size.height * 0.7)),
    );

    final sweepX = ((progress * 1.6) % 1.6 - 0.3) * size.width;
    final shimmerRect = Rect.fromLTWH(sweepX - 60, 0, 120, size.height);
    canvas.drawRect(
      shimmerRect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            Colors.white.withValues(alpha: 0.11),
            Colors.transparent,
          ],
        ).createShader(shimmerRect),
    );
  }

  @override
  bool shouldRepaint(covariant _MobileFestivalBannerPainter old) =>
      old.progress != progress;
}
