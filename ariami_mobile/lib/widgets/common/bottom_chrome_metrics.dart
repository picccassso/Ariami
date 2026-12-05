import 'package:flutter/material.dart';

import '../../utils/responsive.dart';

const double kMiniPlayerHeight = 64.0;
const double kDownloadBarHeight = 4.0;
const double kBatchDownloadBarContentHeight = 76.0;
const double kBatchDownloadBarBottomGap = 16.0;
const double kBatchDownloadBarScrollInset =
    kBatchDownloadBarContentHeight + kBatchDownloadBarBottomGap;

T? _tryOrNull<T>(T Function() fn) {
  try {
    return fn();
  } catch (_) {
    return null;
  }
}

bool isKeyboardOpen(BuildContext context) {
  final mq = _tryOrNull(() => MediaQuery.viewInsetsOf(context).bottom) ?? 0.0;
  final raw = _tryOrNull(
        () => MediaQueryData.fromView(View.of(context)).viewInsets.bottom,
      ) ??
      0.0;
  return mq > 0 || raw > 0;
}

bool useNavigationRail(BuildContext context) {
  final width = _tryOrNull(() => MediaQuery.sizeOf(context).width) ??
      _tryOrNull(() => MediaQueryData.fromView(View.of(context)).size.width);
  return width != null && width >= kTabletBreakpoint;
}

double getBottomNavigationBarTotalHeight(BuildContext context) {
  final viewPaddingBottom = _tryOrNull(
        () => MediaQueryData.fromView(View.of(context)).viewPadding.bottom,
      ) ??
      MediaQuery.viewPaddingOf(context).bottom;
  if (isKeyboardOpen(context)) return 0.0;
  if (useNavigationRail(context)) return viewPaddingBottom;
  return kBottomNavigationBarHeight + viewPaddingBottom;
}

double getBottomChromeHeight(
  BuildContext context, {
  required bool isMiniPlayerVisible,
  required bool isDownloadBarVisible,
}) {
  if (isKeyboardOpen(context)) return 0.0;
  final bottomNavHeight = getBottomNavigationBarTotalHeight(context);
  if (useNavigationRail(context) || !isMiniPlayerVisible) {
    return bottomNavHeight;
  }
  return bottomNavHeight +
      kMiniPlayerHeight +
      (isDownloadBarVisible ? kDownloadBarHeight : 0.0);
}
