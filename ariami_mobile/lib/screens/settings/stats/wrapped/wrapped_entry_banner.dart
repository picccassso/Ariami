import 'dart:async';
import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../services/api/connection_service.dart';
import '../../../../utils/constants.dart';
import 'wrapped_palettes.dart';
import 'wrapped_story_screen.dart';
import 'wrapped_ui.dart';

class WrappedSeenState extends ChangeNotifier {
  WrappedSeenState._();
  static final WrappedSeenState instance = WrappedSeenState._();

  final Map<int, bool> _seenByYear = {};

  static String _seenKey(int year) => 'wrapped_seen_$year';
  static String _playlistSavedKey(int year) => 'wrapped_playlist_saved_$year';

  bool isSeen(int year) => _seenByYear[year] ?? false;

  Future<bool> ensureLoaded(int year) async {
    if (_seenByYear.containsKey(year)) return isSeen(year);
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool(_seenKey(year)) ?? false;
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
    await prefs.setBool(_seenKey(year), true);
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
  const WrappedEntryBanner({super.key, this.seasonalOnly = false});

  final bool seasonalOnly;

  @override
  State<WrappedEntryBanner> createState() => _WrappedEntryBannerState();
}

class _WrappedEntryBannerState extends State<WrappedEntryBanner>
    with SingleTickerProviderStateMixin {
  static const _gradientColors = [Color(0xFF1A0724), Color(0xFF7B19C7), Color(0xFFD92B1C)];

  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(seconds: 9));
  WrappedYearsSummary? _years;
  bool _loaded = false;
  bool _dismissed = false;

  int get _targetYear => wrappedTargetYear();
  String get _dismissKey => 'wrapped_home_banner_dismissed_$_targetYear';

  bool get _showsAnimatedBanner {
    final years = _years;
    if (!_loaded || years == null) return false;
    if (WrappedSeenState.instance.isSeen(_targetYear)) return false;
    if (!widget.seasonalOnly) return true;
    final hasTargetYear = years.playsForYear(_targetYear) >= years.minPlaysThreshold;
    return hasTargetYear && !_dismissed;
  }

  void _syncAnimation() {
    if (!mounted) return;
    if (_showsAnimatedBanner) {
      syncReducedMotion(context, _controller);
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
  void initState() {
    super.initState();
    WrappedSeenState.instance.addListener(_onSeenChanged);
    unawaited(_load());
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

    final client = ConnectionService().apiClient;
    if (client == null || !ConnectionService().isConnected) {
      if (mounted) {
        setState(() => _loaded = true);
        _syncAnimation();
      }
      return;
    }
    try {
      final summary = await client.getWrappedYears();
      if (mounted) {
        setState(() {
          _years = summary;
          _loaded = true;
        });
        _syncAnimation();
      }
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
    await (await SharedPreferences.getInstance()).setBool(_dismissKey, true);
  }

  Future<void> _openWrapped() async {
    if (!mounted) return;
    unawaited(openAriamiWrapped(
      context: context,
      yearsSummary: _years,
      initialScope: WrappedScope.year,
      initialYear: _targetYear,
    ));
  }

  Widget _buildCompactCard(BuildContext context, int year) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: GestureDetector(
        onTap: _openWrapped,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: colors.surfaceHigh,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              wrappedAppIcon(size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$year Ariami Wrapped',
                      style: AppTheme.heading(15, color: colors.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isWrappedSeasonNow()
                          ? 'Rewatch your story, share posters & playlist'
                          : 'Revisit your $year Wrapped or replay the story',
                      style: TextStyle(fontSize: 12, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, size: 20, color: colors.textSecondary),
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
    if (!_loaded) return const SizedBox.shrink();
    final year = _targetYear;
    if (WrappedSeenState.instance.isSeen(year)) {
      if (widget.seasonalOnly || !ConnectionService().isConnected) {
        return const SizedBox.shrink();
      }
      return _buildCompactCard(context, year);
    }
    final years = _years;
    if (years == null) return const SizedBox.shrink();
    final targetPlays = years.playsForYear(year);
    final hasThisYear = targetPlays >= years.minPlaysThreshold;
    if (widget.seasonalOnly && (!hasThisYear || _dismissed)) {
      return const SizedBox.shrink();
    }

    final subtitle = hasThisYear
        ? 'Quizzes, confessions, Genre DNA, Top 5 & IG posters.'
        : 'Play ${math.max(1, years.minPlaysThreshold - targetPlays)} more tracks to unlock $year Wrapped.';
    const acid = Color(0xFFD6FF3F);
    const inkOnAcid = Color(0xFF14160A);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, widget.seasonalOnly ? 12 : 8, 16, widget.seasonalOnly ? 8 : 10),
      child: GestureDetector(
        onTap: _openWrapped,
        child: Container(
          clipBehavior: Clip.antiAlias,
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
          child: AnimatedBuilder(
            animation: _controller,
            builder: (_, child) => CustomPaint(
              painter: _MobileFestivalBannerPainter(_controller.value, _gradientColors),
              child: child,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: wrappedCol([
                Row(
                  children: [
                    wrappedAppIcon(size: 18),
                    const SizedBox(width: 7),
                    wrappedPill(
                      isWrappedSeasonNow() ? 'ARIAMI WRAPPED' : 'ARIAMI WRAPPED · LIVE',
                      bg: acid,
                      fg: inkOnAcid,
                      fontSize: 10.5,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    ),
                    const Spacer(),
                    if (widget.seasonalOnly)
                      GestureDetector(
                        onTap: _dismiss,
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(Icons.close_rounded, size: 18, color: Color(0xCCFFFFFF)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: wrappedCol([
                        Text('UNWRAP YOUR $year',
                            style: WrappedType.poster(32, color: const Color(0xFFFFFAF2))),
                        const SizedBox(height: 4),
                        Text(subtitle,
                            style: WrappedType.body(12.5,
                                color: const Color(0xFFFFF2E2).withValues(alpha: 0.92))),
                      ]),
                    ),
                    const SizedBox(width: 10),
                    wrappedBox(
                      color: acid,
                      fullWidth: false,
                      radius: 8,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(hasThisYear ? 'UNWRAP' : 'VIEW',
                              style: WrappedType.heading(13, color: inkOnAcid)),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_forward_rounded, size: 15, color: inkOnAcid),
                        ],
                      ),
                    ),
                  ],
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileFestivalBannerPainter extends CustomPainter {
  _MobileFestivalBannerPainter(this.progress, this.colors);

  final double progress;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final phase = progress * math.pi * 2;
    canvas
      ..drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment(-1 + 0.35 * math.sin(phase), -1),
            end: Alignment(1, 1 + 0.3 * math.cos(phase)),
            colors: colors,
          ).createShader(rect),
      )
      ..drawPath(
        Path()
          ..moveTo(size.width * (0.55 + 0.08 * math.sin(phase)), 0)
          ..lineTo(size.width * (0.82 + 0.06 * math.cos(phase)), 0)
          ..lineTo(size.width * (0.66 + 0.06 * math.sin(phase)), size.height)
          ..lineTo(size.width * (0.38 + 0.08 * math.cos(phase)), size.height)
          ..close(),
        Paint()..color = const Color(0xFFFF5C8A).withValues(alpha: 0.34),
      );
    drawRadialOrb(
      canvas,
      Offset(size.width * (0.16 + 0.1 * math.cos(phase)), size.height * (0.25 + 0.2 * math.sin(phase))),
      size.height * 0.7,
      const Color(0xFF4CF4FF),
      0.28,
    );
    final sweepX = ((progress * 1.6) % 1.6 - 0.3) * size.width;
    final shimmer = Rect.fromLTWH(sweepX - 60, 0, 120, size.height);
    canvas.drawRect(
      shimmer,
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.transparent, Colors.white.withValues(alpha: 0.11), Colors.transparent],
        ).createShader(shimmer),
    );
  }

  @override
  bool shouldRepaint(covariant _MobileFestivalBannerPainter old) => old.progress != progress;
}
