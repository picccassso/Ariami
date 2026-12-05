import 'package:flutter/widgets.dart';

const _kDecodeWidthBuckets = [128, 256, 384, 512, 768, 1024];

ImageProvider resizedForDisplay(
  BuildContext context,
  ImageProvider provider,
  double? logicalWidth, {
  int maxWidth = 1024,
}) {
  if (logicalWidth == null || !logicalWidth.isFinite) return provider;
  final raw = (logicalWidth * MediaQuery.devicePixelRatioOf(context) * 1.25)
      .round()
      .clamp(96, maxWidth);
  final width = _kDecodeWidthBuckets
      .firstWhere((b) => b >= raw, orElse: () => maxWidth)
      .clamp(0, maxWidth);
  return ResizeImage.resizeIfNeeded(width, null, provider);
}

ImageProvider avatarImage(ImageProvider provider) =>
    ResizeImage(provider, width: 256);
