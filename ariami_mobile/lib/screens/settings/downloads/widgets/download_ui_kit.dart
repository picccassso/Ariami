import 'package:flutter/material.dart';

import '../../../../utils/constants.dart';
import '../../../../widgets/common/cached_artwork.dart';

abstract final class DownloadColors {
  static const danger = Color(0xFFFF4B4B);
  static const amber = Color(0xFFFFB300);

  static Color fg(bool isDark) => isDark ? Colors.white : Colors.black;
  static Color surface(bool isDark) =>
      isDark ? const Color(0xFF1A1A1A) : const Color(0xFFF5F5F5);
  static Color track(bool isDark) =>
      isDark ? const Color(0xFF1A1A1A) : const Color(0xFFEEEEEE);
  static Color expandedBg(bool isDark) =>
      isDark ? Colors.black.withValues(alpha: 0.3) : Colors.grey[50]!;
  static Color muted(bool isDark) =>
      isDark ? Colors.grey[500]! : Colors.grey[600]!;
  static Color secondary(bool isDark) =>
      isDark ? Colors.grey[400]! : Colors.grey[600]!;

  static TextStyle text(
    bool isDark,
    double size,
    FontWeight weight, {
    Color? color,
    double? spacing,
    double? height,
  }) =>
      TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color ?? fg(isDark),
        letterSpacing: spacing,
        height: height,
      );
}

ButtonStyle downloadTileButtonStyle(
  bool isDark, {
  Color? foregroundColor,
  EdgeInsetsGeometry? padding,
  Size? minimumSize,
  TextStyle? textStyle,
}) =>
    ElevatedButton.styleFrom(
      backgroundColor: DownloadColors.surface(isDark),
      foregroundColor: foregroundColor ?? DownloadColors.fg(isDark),
      elevation: 0,
      padding: padding,
      minimumSize: minimumSize,
      textStyle: textStyle,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppTheme.tileRadius)),
      ),
    );

Widget downloadDivider(bool isDark, {double left = 16, bool subtle = false}) {
  final base = DownloadColors.track(isDark);
  return Padding(
    padding: EdgeInsets.only(left: left, right: 16),
    child: Divider(
      height: 1,
      thickness: 0.5,
      color: subtle && isDark ? base.withValues(alpha: 0.5) : base,
    ),
  );
}

Widget downloadProgressBar(
  bool isDark, {
  double? value,
  double height = 6,
  double radius = 10,
}) =>
    ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: LinearProgressIndicator(
        value: value,
        minHeight: height,
        backgroundColor: DownloadColors.track(isDark),
        valueColor: AlwaysStoppedAnimation<Color>(DownloadColors.fg(isDark)),
      ),
    );

Widget circleActionButton({
  required IconData icon,
  required bool isDark,
  required VoidCallback onPressed,
  double size = 32,
  double iconSize = 16,
  Color? tint,
  String? tooltip,
}) =>
    SizedBox(
      width: size,
      height: size,
      child: IconButton(
        padding: EdgeInsets.zero,
        icon: Icon(
          icon,
          size: iconSize,
          color: tint ?? DownloadColors.fg(isDark).withValues(alpha: 0.85),
        ),
        onPressed: onPressed,
        tooltip: tooltip,
        style: IconButton.styleFrom(
          backgroundColor: DownloadColors.surface(isDark),
          shape: const CircleBorder(),
        ),
      ),
    );

Widget sectionTitleRow(IconData icon, String title, bool isDark) => Row(
      children: [
        Icon(icon, size: 20, color: DownloadColors.fg(isDark)),
        const SizedBox(width: 10),
        Text(
          title,
          style: DownloadColors.text(isDark, 15, FontWeight.w700, spacing: 0.2),
        ),
      ],
    );

Widget downloadToggleTile({
  required IconData icon,
  required String title,
  required String subtitle,
  required bool value,
  required bool isDark,
  required ValueChanged<bool> onChanged,
}) =>
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: DownloadColors.fg(isDark)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: DownloadColors.text(isDark, 14, FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: DownloadColors.text(
                    isDark,
                    12,
                    FontWeight.w500,
                    color: DownloadColors.muted(isDark),
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: DownloadColors.fg(isDark),
          ),
        ],
      ),
    );

Widget downloadThumbArt({
  required String cacheId,
  required String? artworkUrl,
  required IconData fallbackIcon,
  required bool isDark,
  double size = 50,
  double fallbackIconSize = 24,
  bool isEmpty = false,
}) =>
    ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: size,
        height: size,
        child: isEmpty
            ? Container(
                color: DownloadColors.surface(isDark),
                child: Icon(
                  fallbackIcon,
                  color: isDark ? Colors.grey[700] : Colors.grey[400],
                  size: fallbackIconSize,
                ),
              )
            : CachedArtwork(
                albumId: cacheId,
                artworkUrl: artworkUrl != null && artworkUrl.isNotEmpty
                    ? artworkUrl
                    : null,
                width: size,
                height: size,
                fit: BoxFit.cover,
                fallbackIcon: fallbackIcon,
                fallbackIconSize: fallbackIconSize,
                sizeHint: ArtworkSizeHint.thumbnail,
              ),
      ),
    );

class CollapsibleAlbumTile extends StatelessWidget {
  const CollapsibleAlbumTile({
    super.key,
    required this.isDark,
    required this.isLast,
    required this.isExpanded,
    required this.onToggleExpand,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.statusText,
    this.statusColor,
    this.statusFontWeight = FontWeight.w600,
    this.statusLetterSpacing = 0.2,
    this.trailing,
    this.headerBottom,
    this.expandedChild,
    this.useRepaintBoundary = false,
  });

  final bool isDark;
  final bool isLast;
  final bool isExpanded;
  final VoidCallback onToggleExpand;
  final Widget leading;
  final String title;
  final String subtitle;
  final String statusText;
  final Color? statusColor;
  final FontWeight statusFontWeight;
  final double statusLetterSpacing;
  final Widget? trailing;
  final Widget? headerBottom;
  final Widget? expandedChild;
  final bool useRepaintBoundary;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      children: [
        InkWell(
          onTap: onToggleExpand,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    leading,
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DownloadColors.text(isDark, 15, FontWeight.w800, spacing: 0.1),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DownloadColors.text(
                              isDark,
                              12,
                              FontWeight.w500,
                              color: DownloadColors.secondary(isDark),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            statusText,
                            style: DownloadColors.text(
                              isDark,
                              11,
                              statusFontWeight,
                              color: statusColor ?? Colors.grey[500],
                              spacing: statusLetterSpacing,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (trailing != null) trailing!,
                    const SizedBox(width: 8),
                    Icon(
                      isExpanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: DownloadColors.secondary(isDark),
                      size: 24,
                    ),
                  ],
                ),
                if (headerBottom != null) headerBottom!,
              ],
            ),
          ),
        ),
        if (isExpanded && expandedChild != null)
          Container(color: DownloadColors.expandedBg(isDark), child: expandedChild),
        if (!isLast) downloadDivider(isDark),
      ],
    );

    return useRepaintBoundary ? RepaintBoundary(child: content) : content;
  }
}
