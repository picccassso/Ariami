import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Minimum window width at which the app switches to tablet ("expanded")
/// layouts: navigation rail, denser grids, width-capped content columns.
const double kTabletBreakpoint = 600.0;

/// Minimum window width at which the right-hand Now Playing split-pane can
/// sit beside the slim navigation rail and library content (covers 8" tablets
/// like Fire HD 8 in landscape as well as 10–13" tablets).
const double kSplitPaneBreakpoint = 720.0;

/// Width of the slim icon navigation rail on tablet layouts.
const double kTabletRailWidth = 72.0;

/// Maximum width of setup/auth form columns on wide screens.
const double kSetupContentMaxWidth = 480.0;

/// Maximum width of list-style content (settings, search, queue) on wide
/// screens.
const double kListContentMaxWidth = 720.0;

/// Maximum width of modal bottom sheets on wide screens.
const double kBottomSheetMaxWidth = 640.0;

/// Upper bound on album/playlist grid tile width. Grids derive their column
/// count from this, so wider screens gain columns instead of bigger cards.
const double kGridMaxTileExtent = 200.0;

/// Whether the window is wide enough for tablet layouts (navigation rail,
/// side-by-side player).
bool isExpandedWidth(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kTabletBreakpoint;

/// Whether the window is wide enough to show the right-hand Now Playing
/// split-pane alongside the slim rail and main content.
bool canShowSplitPane(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kSplitPaneBreakpoint;

/// Responsive width for the right-hand Now Playing inspector pane on tablets.
double tabletInspectorWidth(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  if (width >= 1100.0) return 336.0;
  if (width >= 960.0) return 304.0;
  return 276.0;
}

/// Expanded height for the square-ish artwork headers on the album/playlist
/// detail screens. Tracks screen width on phones (unchanged behavior), but
/// never exceeds half the viewport height, so landscape/tablet headers don't
/// swallow the whole screen.
double detailHeaderHeight(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  final byWidth = size.width.clamp(200.0, 600.0);
  return math.max(200.0, math.min(byWidth, size.height * 0.5));
}

/// Grid delegate for album/playlist card grids that scales the column count
/// with the available width instead of hard-coding 2-3 columns.
SliverGridDelegate responsiveCardGridDelegate({
  double childAspectRatio = 0.75,
  double spacing = 16.0,
}) {
  return SliverGridDelegateWithMaxCrossAxisExtent(
    maxCrossAxisExtent: kGridMaxTileExtent,
    childAspectRatio: childAspectRatio,
    crossAxisSpacing: spacing,
    mainAxisSpacing: spacing,
  );
}

/// Centers [child] horizontally and caps its width on wide screens. On phones
/// (available width <= [maxWidth]) this is a pass-through.
class ContentWidthLimiter extends StatelessWidget {
  const ContentWidthLimiter({
    super.key,
    this.maxWidth = kListContentMaxWidth,
    required this.child,
  });

  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
