import 'package:flutter/material.dart';

import '../../utils/constants.dart';

class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.radius = AppTheme.panelRadius,
    this.borderRadius,
  });

  final Widget child;
  final double radius;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final effectiveRadius = borderRadius ?? BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: effectiveRadius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.alphaBlend(
              colors.textPrimary.withValues(alpha: 0.025),
              colors.panel,
            ),
            colors.panel,
          ],
          stops: const [0, 0.35],
        ),
        border: Border.all(color: colors.border),
      ),
      child: ClipRRect(borderRadius: effectiveRadius, child: child),
    );
  }
}
