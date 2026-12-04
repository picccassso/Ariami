import 'dart:async';
import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../services/connection_controller.dart';
import '../../../../theme/player_theme.dart';
import '../../../record_tile.dart';
import 'wrapped_palettes.dart';
import 'wrapped_story_overlay.dart';

/// Tracks whether the user has already opened this year's Wrapped so the large
/// Home banner can step aside into a compact Recently Played cover tile.
class WrappedSeenState extends ChangeNotifier {
  WrappedSeenState._();
  static final WrappedSeenState instance = WrappedSeenState._();

  final Map<int, bool> _seenByYear = {};
  bool _loaded = false;

  static String _key(int year) => 'wrapped_seen_$year';

  bool isSeen(int year) => _seenByYear[year] ?? false;

  Future<bool> ensureLoaded(int year) async {
    if (_loaded && _seenByYear.containsKey(year)) return isSeen(year);
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool(_key(year)) ?? false;
    final changed = _seenByYear[year] != seen;
    _seenByYear[year] = seen;
    _loaded = true;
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
}

/// Eye-catching animated festival-poster banner that invites the user into
/// Ariami Wrapped. Used permanently in Listening Stats and seasonally (Dec 1 –
/// Jan 15, dismissible) on Home.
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

  String get _dismissKey =>
      'wrapped_home_banner_dismissed_${DateTime.now().year}';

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

  void _onSeenChanged() {
    if (mounted) setState(() {});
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
      await WrappedSeenState.instance.ensureLoaded(DateTime.now().year);
      if (prefs.getBool(_dismissKey) ?? false) {
        if (mounted) {
          setState(() {
            _dismissed = true;
            _loaded = true;
          });
        }
        return;
      }
    }

    if (!mounted) return;
    final client = context.read<ConnectionController>().client;
    if (client == null) {
      setState(() => _loaded = true);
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
    await WrappedSeenState.instance.markSeen(DateTime.now().year);
  }

  void _openWrapped() {
    final years = _years;
    if (years == null) return;
    unawaited(WrappedSeenState.instance.markSeen(years.currentYear));
    unawaited(
      showAriamiWrapped(
        context: context,
        yearsSummary: years,
        initialScope: WrappedScope.year,
        initialYear: years.currentYear,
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
    final years = _years;
    if (years == null) return const SizedBox.shrink();
    final displayYear = years.currentYear;
    final hasThisYear = years.currentYearPlays >= years.minPlaysThreshold;
    if (widget.seasonalOnly &&
        (!hasThisYear || WrappedSeenState.instance.isSeen(displayYear))) {
      return const SizedBox.shrink();
    }
    final subtitle = hasThisYear
        ? 'Quizzes, listening confessions, Genre DNA, Top 5 & Instagram-ready posters.'
        : 'Listen to ${math.max(1, years.minPlaysThreshold - years.currentYearPlays)} more tracks to unlock your $displayYear Ariami Wrapped.';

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

/// Compact square album-style cover tile that sits in Home's "Recently played"
/// rail once the user has already opened (or dismissed) the big seasonal banner.
class WrappedRecentlyPlayedTile extends StatefulWidget {
  const WrappedRecentlyPlayedTile({super.key});

  @override
  State<WrappedRecentlyPlayedTile> createState() =>
      _WrappedRecentlyPlayedTileState();
}

class _WrappedRecentlyPlayedTileState extends State<WrappedRecentlyPlayedTile> {
  static const _artSize = 160.0;

  WrappedYearsSummary? _years;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    WrappedSeenState.instance.addListener(_onSeenChanged);
    unawaited(_load());
  }

  void _onSeenChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (!isWrappedSeasonNow()) {
      if (mounted) setState(() => _loaded = true);
      return;
    }
    await WrappedSeenState.instance.ensureLoaded(DateTime.now().year);
    if (!mounted) return;
    final client = context.read<ConnectionController>().client;
    if (client == null) {
      setState(() => _loaded = true);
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

  @override
  void dispose() {
    WrappedSeenState.instance.removeListener(_onSeenChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const SizedBox.shrink();
    final years = _years;
    if (years == null) return const SizedBox.shrink();
    final displayYear = years.currentYear;
    final eligible = years.currentYearPlays >= years.minPlaysThreshold;
    if (!eligible || !WrappedSeenState.instance.isSeen(displayYear)) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(right: 20),
      child: SizedBox(
        width: _artSize,
        height: _artSize + 48,
        child: RecordTile(
          cover: (size) => Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(PlayerTheme.coverRadius),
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
                  right: -28,
                  top: -28,
                  child: Container(
                    width: 112,
                    height: 112,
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
                  right: -14,
                  top: -14,
                  child: Container(
                    width: 84,
                    height: 84,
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
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: Image.asset(
                          'assets/Ariami_icon.png',
                          width: 24,
                          height: 24,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '$displayYear',
                        style: WrappedType.poster(
                          52,
                          color: const Color(0xFFD6FF3F),
                        ),
                      ),
                      Text(
                        'WRAPPED',
                        style: WrappedType.heading(
                          13,
                          color: const Color(0xFFFFFAF2),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          title: 'Ariami Wrapped',
          subtitle: Text('$displayYear in review'),
          onOpen: () => unawaited(
            showAriamiWrapped(
              context: context,
              yearsSummary: years,
              initialScope: WrappedScope.year,
              initialYear: displayYear,
            ),
          ),
          onPlay: () => unawaited(
            showAriamiWrapped(
              context: context,
              yearsSummary: years,
              initialScope: WrappedScope.year,
              initialYear: displayYear,
            ),
          ),
        ),
      ),
    );
  }
}
