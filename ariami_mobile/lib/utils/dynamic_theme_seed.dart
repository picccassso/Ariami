import 'dart:math' as math;

import 'package:flutter/painting.dart';

Color? selectDynamicThemeSeed(
  Iterable<({Color color, int population})> swatches,
) {
  final candidates = swatches.where((s) => s.population > 0).toList();
  if (candidates.isEmpty) return null;

  final maxPop = candidates.map((s) => s.population).reduce(math.max).toDouble();
  Color? best;
  var bestScore = -1.0;

  for (final swatch in candidates) {
    final hsl = HSLColor.fromColor(swatch.color);
    final pop = math.sqrt(swatch.population / maxPop);
    final colorfulness = 0.30 + (0.70 * hsl.saturation);
    final distFromMid = ((hsl.lightness - 0.5).abs() * 2).clamp(0, 1);
    final score = pop * colorfulness * (0.65 + (0.35 * (1 - distFromMid)));
    if (score > bestScore) {
      best = swatch.color;
      bestScore = score;
    }
  }

  final hsl = HSLColor.fromColor(best!);
  return hsl.withLightness(hsl.lightness.clamp(0.30, 0.70)).toColor();
}

List<Color> selectAmbientColors(
  Iterable<({Color color, int population})> swatches,
  Color seed,
) {
  final candidates = swatches.where((s) => s.population > 0).toList();
  if (candidates.isEmpty) return <Color>[seed];
  final maxPop = candidates.map((s) => s.population).reduce(math.max).toDouble();

  double score(({Color color, int population}) s) {
    final hsl = HSLColor.fromColor(s.color);
    return math.sqrt(s.population / maxPop) * (0.15 + 0.85 * hsl.saturation);
  }

  bool distinct(Color a, Color b) {
    final ha = HSLColor.fromColor(a);
    final hb = HSLColor.fromColor(b);
    final hueGap = (ha.hue - hb.hue).abs();
    final hueDist = math.min(hueGap, 360 - hueGap);
    return (ha.saturation > 0.18 && hb.saturation > 0.18 && hueDist > 24) ||
        (ha.lightness - hb.lightness).abs() > 0.28;
  }

  final ranked = [...candidates]..sort((a, b) => score(b).compareTo(score(a)));
  final picked = <Color>[seed];
  for (final swatch in ranked) {
    if (picked.length == 3) break;
    if (picked.every((c) => distinct(c, swatch.color))) {
      picked.add(swatch.color);
    }
  }
  return picked;
}
