import 'dart:ui';

import 'package:flutter/foundation.dart';

class GradientColors {
  final Color primary;
  final Color secondary;
  final Color? accent;
  final Color? themeSeed;
  final List<Color>? ambientColors;

  const GradientColors({
    required this.primary,
    required this.secondary,
    this.accent,
    this.themeSeed,
    this.ambientColors,
  });

  static const GradientColors fallback = GradientColors(
    primary: Color(0xFF2A2A2A),
    secondary: Color(0xFF1A1A1A),
    accent: Color(0xFF3A3A3A),
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GradientColors &&
          other.primary == primary &&
          other.secondary == secondary &&
          other.accent == accent &&
          other.themeSeed == themeSeed &&
          listEquals(other.ambientColors, ambientColors);

  @override
  int get hashCode => Object.hash(
        primary,
        secondary,
        accent,
        themeSeed,
        ambientColors == null ? null : Object.hashAll(ambientColors!),
      );
}
