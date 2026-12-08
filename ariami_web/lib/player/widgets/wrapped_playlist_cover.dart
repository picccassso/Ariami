import 'dart:math' as math;

import 'package:flutter/material.dart';

class WrappedPlaylistCover extends StatelessWidget {
  const WrappedPlaylistCover({
    super.key,
    this.year,
    this.isAllTime = false,
    this.size,
    this.borderRadius,
  });

  final int? year;
  final bool isAllTime;
  final double? size;
  final BorderRadius? borderRadius;

  static final _yearPattern =
      RegExp(r'^ariami wrapped (\d{4})$', caseSensitive: false);

  static WrappedPlaylistCover? forPlaylistName(
    String name, {
    double? size,
    BorderRadius? borderRadius,
  }) {
    final trimmed = name.trim();
    if (trimmed.toLowerCase() == 'ariami all-time dna') {
      return WrappedPlaylistCover(
        isAllTime: true,
        size: size,
        borderRadius: borderRadius,
      );
    }
    final match = _yearPattern.firstMatch(trimmed);
    if (match == null) return null;
    return WrappedPlaylistCover(
      year: int.tryParse(match.group(1)!),
      size: size,
      borderRadius: borderRadius,
    );
  }

  _CoverScheme get _scheme {
    if (isAllTime) {
      return const _CoverScheme(
        gradient: [Color(0xFF0A0D10), Color(0xFF1C2C24), Color(0xFF0F5E48)],
        ribbon: Color(0xFFFF4F9A),
        orbTop: Color(0xFFC5FF2E),
        orbBottom: Color(0xFF42F5E6),
        accent: Color(0xFFC5FF2E),
      );
    }
    return switch ((year ?? 2026) % 4) {
      1 => const _CoverScheme(
          gradient: [Color(0xFF061433), Color(0xFF1A4FE0), Color(0xFF0D8A8A)],
          ribbon: Color(0xFF56F2D6),
          orbTop: Color(0xFFFFD43B),
          orbBottom: Color(0xFF4CF4FF),
          accent: Color(0xFFFFD43B),
        ),
      3 => const _CoverScheme(
          gradient: [Color(0xFF061E18), Color(0xFF0D7A5C), Color(0xFFD95B1C)],
          ribbon: Color(0xFFFF9233),
          orbTop: Color(0xFFE7FF63),
          orbBottom: Color(0xFF56F2D6),
          accent: Color(0xFFE7FF63),
        ),
      0 => const _CoverScheme(
          gradient: [Color(0xFF1F061C), Color(0xFFC81D77), Color(0xFF4A1BC8)],
          ribbon: Color(0xFFFFE14D),
          orbTop: Color(0xFF42F5E6),
          orbBottom: Color(0xFFFF5C8A),
          accent: Color(0xFF42F5E6),
        ),
      _ => const _CoverScheme(
          gradient: [Color(0xFF14061F), Color(0xFF6B16B8), Color(0xFFDC2A1E)],
          ribbon: Color(0xFFFF5C8A),
          orbTop: Color(0xFFFF8A2B),
          orbBottom: Color(0xFF4CF4FF),
          accent: Color(0xFFD6FF3F),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = _scheme;
    final fullLabel = isAllTime ? 'DNA' : '${year ?? DateTime.now().year}';
    final compactLabel = isAllTime
        ? 'DNA'
        : "'${(year ?? DateTime.now().year).toString().substring(2)}";

    Widget content = LayoutBuilder(
      builder: (context, constraints) {
        final s = math.min(
          constraints.maxWidth.isFinite ? constraints.maxWidth : (size ?? 160),
          constraints.maxHeight.isFinite ? constraints.maxHeight : (size ?? 160),
        );
        final pad = (s * 0.092).clamp(3.0, 28.0);
        final iconSize = (s * 0.145).clamp(13.0, 38.0);

        return CustomPaint(
          painter: _WrappedCoverPainter(scheme: scheme),
          child: Padding(
            padding: EdgeInsets.all(pad),
            child: s < 52
                ? Align(
                    alignment: Alignment.bottomLeft,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        compactLabel,
                        style: TextStyle(
                          fontFamily: 'Archivo Extra Condensed',
                          fontSize: s * 0.56,
                          fontWeight: FontWeight.w700,
                          height: 0.85,
                          color: scheme.accent,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                (iconSize * 0.22).clamp(3.0, 8.0),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.32),
                                  blurRadius: iconSize * 0.35,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                (iconSize * 0.22).clamp(3.0, 8.0),
                              ),
                              child: Image.asset(
                                'assets/Ariami_icon.png',
                                width: iconSize,
                                height: iconSize,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (s >= 120)
                            Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: s * 0.048,
                                vertical: s * 0.02,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.28),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.2),
                                  width: 0.8,
                                ),
                              ),
                              child: Text(
                                'Top Songs',
                                style: TextStyle(
                                  fontFamily: 'Archivo Condensed',
                                  fontSize: (s * 0.062).clamp(9.0, 14.0),
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.4,
                                  color: const Color(0xFFFFFAF2),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const Spacer(),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.bottomLeft,
                        child: Text(
                          fullLabel,
                          style: TextStyle(
                            fontFamily: 'Archivo Extra Condensed',
                            fontSize: s < 96 ? s * 0.40 : s * 0.38,
                            fontWeight: FontWeight.w700,
                            height: 0.84,
                            letterSpacing: -s * 0.005,
                            color: scheme.accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            shadows: [
                              Shadow(
                                color: Colors.black.withValues(alpha: 0.32),
                                blurRadius: s * 0.06,
                                offset: Offset(0, s * 0.015),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (s >= 96) ...[
                        SizedBox(height: s * 0.022),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.bottomLeft,
                          child: Text(
                            isAllTime ? 'All-Time DNA' : 'Ariami Wrapped',
                            style: TextStyle(
                              fontFamily: 'Archivo Condensed',
                              fontSize: s * 0.102,
                              fontWeight: FontWeight.w700,
                              height: 1.05,
                              letterSpacing: 0.25,
                              color: const Color(0xFFFFFAF2),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        );
      },
    );

    if (size != null) {
      content = SizedBox(width: size, height: size, child: content);
    }
    if (borderRadius != null) {
      content = ClipRRect(borderRadius: borderRadius!, child: content);
    }
    return content;
  }
}

class _CoverScheme {
  const _CoverScheme({
    required this.gradient,
    required this.ribbon,
    required this.orbTop,
    required this.orbBottom,
    required this.accent,
  });

  final List<Color> gradient;
  final Color ribbon;
  final Color orbTop;
  final Color orbBottom;
  final Color accent;
}

class _WrappedCoverPainter extends CustomPainter {
  const _WrappedCoverPainter({required this.scheme});

  final _CoverScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final w = size.width;
    final h = size.height;

    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: const [0.0, 0.56, 1.0],
          colors: scheme.gradient,
        ).createShader(rect),
    );

    // Angled silkscreen ribbon for editorial poster geometry
    final ribbon = Path()
      ..moveTo(w * 0.48, 0)
      ..lineTo(w * 0.86, 0)
      ..lineTo(w * 0.58, h)
      ..lineTo(w * 0.20, h)
      ..close();
    canvas.drawPath(
      ribbon,
      Paint()..color = scheme.ribbon.withValues(alpha: 0.20),
    );

    // Warm upper-right & cool lower-left blooms
    void orb(Offset center, double radius, Color color, double alpha) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: alpha), Colors.transparent],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    orb(Offset(w * 0.92, h * 0.14), w * 0.62, scheme.orbTop, 0.32);
    orb(Offset(w * 0.12, h * 0.88), w * 0.55, scheme.orbBottom, 0.22);

    // Off-axis concentric vinyl grooves
    final center = Offset(w * 0.86, h * 0.22);
    final grooveStroke = math.max(0.75, w * 0.0055);
    const ringRatios = [0.22, 0.33, 0.44, 0.55, 0.66, 0.77];
    for (var i = 0; i < ringRatios.length; i++) {
      canvas.drawCircle(
        center,
        w * ringRatios[i],
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = grooveStroke
          ..color = Colors.white.withValues(alpha: i.isEven ? 0.16 : 0.08),
      );
    }

    // Signature accent arc along the vinyl groove
    final accentRadius = w * 0.44;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: accentRadius),
      math.pi * 0.62,
      math.pi * 0.48,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.4, w * 0.013)
        ..strokeCap = StrokeCap.round
        ..color = scheme.accent.withValues(alpha: 0.78),
    );

    // Subtle bottom scrim so type stays crisp across every theme
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.45, 1.0],
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.34)],
        ).createShader(rect),
    );

    // Hairline sleeve edge sheen
    canvas.drawRect(
      rect.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = Colors.white.withValues(alpha: 0.14),
    );
  }

  @override
  bool shouldRepaint(covariant _WrappedCoverPainter old) =>
      old.scheme.accent != scheme.accent ||
      old.scheme.gradient.first != scheme.gradient.first;
}
