import 'dart:async';
import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../services/connection_controller.dart';
import '../../../../theme/player_theme.dart';
import 'wrapped_palettes.dart';
import 'wrapped_story_overlay.dart';

class WrappedSeenState extends ChangeNotifier {
  WrappedSeenState._();
  static final WrappedSeenState instance = WrappedSeenState._();

  final Map<int, bool> _seenByYear = {};

  static String _key(int year) => 'wrapped_seen_$year';
  static String _playlistSavedKey(int year) => 'wrapped_playlist_saved_$year';

  bool isSeen(int year) => _seenByYear[year] ?? false;

  Future<bool> ensureLoaded(int year) async {
    if (_seenByYear.containsKey(year)) return isSeen(year);
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool(_key(year)) ?? false;
    final changed = _seenByYear[year] != seen;
    _seenByYear[year] = seen;
    if (changed && seen) notifyListeners();
    return seen;
  }

  Future<void> markSeen(int year) async {
    if (_seenByYear[year] == true) return;
    _seenByYear[year] = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(year), true);
  }

  Future<bool> isPlaylistAutoSaved(int year) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_playlistSavedKey(year)) ?? false;
  }

  Future<void> markPlaylistAutoSaved(int year) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_playlistSavedKey(year), true);
  }
}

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
  bool _hovered = false;

  int get _targetYear => wrappedTargetYear();
  String get _dismissKey => 'wrapped_home_banner_dismissed_$_targetYear';

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    );
    WrappedSeenState.instance.addListener(_onSeenChanged);
    unawaited(_load());
  }

  bool get _showsBanner {
    final years = _years;
    if (!_loaded || _dismissed || years == null) return false;
    if (WrappedSeenState.instance.isSeen(_targetYear)) return false;
    if (widget.seasonalOnly) {
      return years.playsForYear(_targetYear) >= years.minPlaysThreshold;
    }
    return true;
  }

  void _syncAnimation() {
    if (!mounted) return;
    final disableMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!disableMotion && _showsBanner) {
      if (!_controller.isAnimating) unawaited(_controller.repeat());
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  void _onSeenChanged() {
    if (!mounted) return;
    setState(() {});
    _syncAnimation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  Future<void> _load() async {
    final targetYear = _targetYear;
    if (widget.seasonalOnly && !isWrappedSeasonNow()) {
      if (mounted) {
        setState(() => _loaded = true);
        _syncAnimation();
      }
      return;
    }
    final seen = await WrappedSeenState.instance.ensureLoaded(targetYear);
    if (widget.seasonalOnly) {
      final prefs = await SharedPreferences.getInstance();
      _dismissed = prefs.getBool(_dismissKey) ?? false;
      if (seen || _dismissed) {
        if (mounted) {
          setState(() => _loaded = true);
          _syncAnimation();
        }
        return;
      }
    } else if (seen) {
      if (mounted) {
        setState(() => _loaded = true);
        _syncAnimation();
      }
      return;
    }

    if (!mounted) return;
    final client = context.read<ConnectionController>().client;
    if (client == null) {
      setState(() => _loaded = true);
      _syncAnimation();
      return;
    }
    try {
      final summary = await client.getWrappedYears();
      if (!mounted) return;
      setState(() {
        _years = summary;
        _loaded = true;
      });
      _syncAnimation();
    } catch (_) {
      if (mounted) {
        setState(() => _loaded = true);
        _syncAnimation();
      }
    }
  }

  Future<void> _dismiss() async {
    setState(() => _dismissed = true);
    _syncAnimation();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_dismissKey, true);
  }

  void _openWrapped() {
    unawaited(
      showAriamiWrapped(
        context: context,
        yearsSummary: _years,
        initialScope: WrappedScope.year,
        initialYear: _targetYear,
      ),
    );
  }

  Widget _buildCompactCard(BuildContext context, int year) {
    final colors = context.colors;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: _openWrapped,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.only(bottom: 18),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          decoration: BoxDecoration(
            color: _hovered ? colors.surfaceHover : colors.surfaceHigh,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Image.asset(
                  'assets/Ariami_icon.png',
                  width: 28,
                  height: 28,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$year Ariami Wrapped',
                      style: PlayerTheme.heading(15, color: colors.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isWrappedSeasonNow()
                          ? 'Rewatch your story, share posters & playlist'
                          : 'Revisit your $year Wrapped or replay the story',
                      style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Open',
                style: PlayerTheme.heading(13, color: colors.textSecondary),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 18, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WrappedSeenState.instance.removeListener(_onSeenChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _dismissed) return const SizedBox.shrink();
    final displayYear = _targetYear;
    if (WrappedSeenState.instance.isSeen(displayYear)) {
      if (widget.seasonalOnly || context.watch<ConnectionController>().client == null) {
        return const SizedBox.shrink();
      }
      return _buildCompactCard(context, displayYear);
    }
    final years = _years;
    if (years == null) return const SizedBox.shrink();
    final targetPlays = years.playsForYear(displayYear);
    final hasThisYear = targetPlays >= years.minPlaysThreshold;
    if (widget.seasonalOnly && !hasThisYear) {
      return const SizedBox.shrink();
    }
    final subtitle = hasThisYear
        ? 'Quizzes, listening confessions, Genre DNA, Top 5 & Instagram-ready posters.'
        : 'Listen to ${math.max(1, years.minPlaysThreshold - targetPlays)} more tracks to unlock your $displayYear Ariami Wrapped.';

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: _openWrapped,
        child: AnimatedScale(
          scale: _hovered ? 1.008 : 1.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: Container(
            margin: EdgeInsets.only(bottom: widget.seasonalOnly ? 28 : 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFD92B1C)
                      .withValues(alpha: _hovered ? 0.36 : 0.22),
                  blurRadius: _hovered ? 28 : 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) => CustomPaint(
                painter: _FestivalBannerPainter(
                  progress: _controller.value,
                  hovered: _hovered,
                ),
                child: child,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 20, 20),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(5),
                                child: Image.asset(
                                  'assets/Ariami_icon.png',
                                  width: 20,
                                  height: 20,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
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
                                    11,
                                    color: const Color(0xFF14160A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'UNWRAP YOUR $displayYear',
                            style: WrappedType.poster(
                              42,
                              color: const Color(0xFFFFFAF2),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            subtitle,
                            style: WrappedType.body(
                              13.5,
                              color: const Color(0xFFFFF2E2).withValues(alpha: 0.92),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (widget.seasonalOnly)
                          IconButton(
                            onPressed: _dismiss,
                            tooltip: 'Dismiss banner',
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: Color(0xCCFFFFFF),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: _hovered
                                ? const Color(0xFFFFFAF2)
                                : const Color(0xFFD6FF3F),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                hasThisYear ? 'UNWRAP $displayYear' : 'PREVIEW',
                                style: WrappedType.heading(
                                  14,
                                  color: const Color(0xFF14160A),
                                ),
                              ),
                              const SizedBox(width: 6),
                              const Icon(
                                Icons.arrow_forward_rounded,
                                size: 17,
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
      ),
    );
  }
}

class _FestivalBannerPainter extends CustomPainter {
  _FestivalBannerPainter({
    required this.progress,
    required this.hovered,
  });

  final double progress;
  final bool hovered;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final phase = progress * math.pi * 2;

    // Vibrant festival base gradient
    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-1 + 0.35 * math.sin(phase), -1),
        end: Alignment(1, 1 + 0.3 * math.cos(phase)),
        colors: const [
          Color(0xFF1A0724),
          Color(0xFF7B19C7),
          Color(0xFFD92B1C),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    // Kinetic poster color-block ribbons
    final ribbon1 = Path()
      ..moveTo(size.width * (0.52 + 0.08 * math.sin(phase)), 0)
      ..lineTo(size.width * (0.76 + 0.06 * math.cos(phase)), 0)
      ..lineTo(size.width * (0.60 + 0.06 * math.sin(phase)), size.height)
      ..lineTo(size.width * (0.36 + 0.08 * math.cos(phase)), size.height)
      ..close();
    canvas.drawPath(
      ribbon1,
      Paint()..color = const Color(0xFFFF5C8A).withValues(alpha: 0.34),
    );

    final ribbon2 = Path()
      ..moveTo(size.width * (0.78 + 0.05 * math.cos(phase)), 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width * (0.66 + 0.05 * math.sin(phase)), size.height)
      ..close();
    canvas.drawPath(
      ribbon2,
      Paint()..color = const Color(0xFFFF8A2B).withValues(alpha: 0.36),
    );

    // Drifting glowing festival orbs
    final orb1 = Offset(
      size.width * (0.18 + 0.1 * math.cos(phase)),
      size.height * (0.25 + 0.2 * math.sin(phase)),
    );
    canvas.drawCircle(
      orb1,
      size.height * 0.65,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF4CF4FF).withValues(alpha: 0.28),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: orb1, radius: size.height * 0.65)),
    );

    // Sweeping shimmer highlight
    final sweepX = ((progress * 1.6) % 1.6 - 0.3) * size.width;
    final shimmerRect = Rect.fromLTWH(sweepX - 70, 0, 140, size.height);
    canvas.drawRect(
      shimmerRect,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            Colors.white.withValues(alpha: hovered ? 0.16 : 0.09),
            Colors.transparent,
          ],
        ).createShader(shimmerRect),
    );
  }

  @override
  bool shouldRepaint(covariant _FestivalBannerPainter old) =>
      old.progress != progress || old.hovered != hovered;
}
