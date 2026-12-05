import 'dart:math' as math;

import 'package:flutter/material.dart';

const double kTabletBreakpoint = 600.0;
const double kSplitPaneBreakpoint = 720.0;
const double kTabletRailWidth = 72.0;
const double kSetupContentMaxWidth = 480.0;
const double kListContentMaxWidth = 720.0;
const double kBottomSheetMaxWidth = 640.0;
const double kGridMaxTileExtent = 200.0;

bool isExpandedWidth(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kTabletBreakpoint;

bool canShowSplitPane(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kSplitPaneBreakpoint;

double tabletInspectorWidth(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= 1100.0) return 336.0;
  if (width >= 960.0) return 304.0;
  return 276.0;
}

double detailHeaderHeight(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return math.max(200.0, math.min(size.width.clamp(200.0, 600.0), size.height * 0.5));
}

SliverGridDelegate responsiveCardGridDelegate({
  double childAspectRatio = 0.75,
  double spacing = 16.0,
}) =>
    SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: kGridMaxTileExtent,
      childAspectRatio: childAspectRatio,
      crossAxisSpacing: spacing,
      mainAxisSpacing: spacing,
    );

class ContentWidthLimiter extends StatelessWidget {
  const ContentWidthLimiter({
    super.key,
    this.maxWidth = kListContentMaxWidth,
    required this.child,
  });

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      );
}
