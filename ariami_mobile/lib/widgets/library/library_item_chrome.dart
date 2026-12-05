import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../utils/artwork_url.dart';
import '../../utils/constants.dart';
import '../common/artist_link.dart';
import '../common/cached_artwork.dart';
import 'playing_collection_builder.dart';

Widget libraryListRow(
  BuildContext context, {
  required Widget leading,
  required Widget title,
  Widget? subtitle,
  List<Widget> trailing = const [],
  VoidCallback? onTap,
  VoidCallback? onLongPress,
  double opacity = 1.0,
  bool isSelectionMode = false,
  bool isSelected = false,
}) {
  final content = subtitle == null
      ? title
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [title, const SizedBox(height: 4), subtitle],
        );
  final row = Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      onLongPress: isSelectionMode ? null : onLongPress,
      child: ColoredBox(
        color: isSelected ? Colors.white.withValues(alpha: 0.05) : Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              if (isSelectionMode) ...[
                _selectionDot(context, isSelected: isSelected),
                const SizedBox(width: 16),
              ],
              leading,
              const SizedBox(width: 16),
              Expanded(child: content),
              ...trailing,
            ],
          ),
        ),
      ),
    ),
  );
  return opacity == 1.0 ? row : Opacity(opacity: opacity, child: row);
}

Widget libraryListArtwork(
  BuildContext context, {
  required Widget child,
  bool isDownloaded = false,
  bool isOfflineCopy = false,
  bool isCached = false,
  bool useCheckIcon = false,
}) {
  final (IconData? icon, Color? color) = isDownloaded
      ? (
          isOfflineCopy
              ? Icons.cloud_off_rounded
              : (useCheckIcon ? Icons.check : Icons.download_done),
          isOfflineCopy ? Theme.of(context).colorScheme.secondary : Colors.green,
        )
      : isCached
          ? (Icons.cloud_done, Colors.grey[600])
          : (null, null);

  return Container(
    width: 56,
    height: 56,
    decoration: BoxDecoration(
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.2),
          blurRadius: 4,
          offset: const Offset(0, 2),
        ),
      ],
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        ClipRect(child: child),
        if (icon != null && color != null)
          Positioned(
            bottom: -2,
            right: -2,
            child: _circleBadge(
              color: color,
              icon: icon,
              iconColor: Colors.white,
              iconSize: 10,
              borderColor: Theme.of(context).scaffoldBackgroundColor,
              borderWidth: 2,
              shadow: false,
            ),
          ),
      ],
    ),
  );
}

Widget libraryGridCard(
  BuildContext context, {
  required Widget artwork,
  required Widget title,
  Widget? subtitle,
  String? sourceId,
  VoidCallback? onTap,
  VoidCallback? onLongPress,
  double opacity = 1.0,
  bool hasDownloadedSongs = false,
  bool isOfflineCopy = false,
  bool isPinned = false,
  bool isSelectionMode = false,
  bool isSelected = false,
  bool expandCaption = false,
  double captionTopGap = 10,
  double titleGap = 2,
}) {
  final radius = BorderRadius.circular(AppTheme.coverRadius);
  final theme = Theme.of(context);
  final caption = Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [title, if (subtitle != null) ...[SizedBox(height: titleGap), subtitle]],
    ),
  );

  final card = GestureDetector(
    onTap: onTap,
    onLongPress: isSelectionMode ? null : onLongPress,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: expandCaption ? MainAxisSize.max : MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(borderRadius: radius, child: artwork),
              if (isSelected)
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: radius,
                    child: const ColoredBox(color: Colors.black26),
                  ),
                ),
              if (sourceId != null)
                Positioned(
                  left: 8,
                  bottom: 8,
                  child: PlayingCollectionIndicator(
                    sourceId: sourceId,
                    enabled: !isSelectionMode,
                    size: 16,
                    artworkBadge: true,
                  ),
                ),
              if (hasDownloadedSongs && !isSelectionMode)
                Positioned(
                  top: 8,
                  right: 8,
                  child: _circleBadge(
                    color: isOfflineCopy ? theme.colorScheme.secondary : Colors.green,
                    borderColor: theme.scaffoldBackgroundColor,
                    icon: isOfflineCopy ? Icons.cloud_off_rounded : Icons.download_done,
                    iconColor: Colors.white,
                  ),
                ),
              if (isPinned && !isSelectionMode)
                Positioned(
                  top: 8,
                  left: 8,
                  child: _circleBadge(
                    color: Colors.white.withValues(alpha: 0.85),
                    icon: Icons.push_pin,
                    iconColor: Colors.black87,
                  ),
                ),
              if (isSelectionMode)
                Positioned(
                  top: 8,
                  right: 8,
                  child: _selectionDot(context, isSelected: isSelected, onArtwork: true),
                ),
            ],
          ),
        ),
        SizedBox(height: captionTopGap),
        if (expandCaption) Expanded(child: caption) else caption,
      ],
    ),
  );
  return opacity == 1.0 ? card : Opacity(opacity: opacity, child: card);
}

Widget _selectionDot(
  BuildContext context, {
  required bool isSelected,
  bool onArtwork = false,
}) {
  final cs = Theme.of(context).colorScheme;
  return AnimatedContainer(
    duration: const Duration(milliseconds: 200),
    width: 24,
    height: 24,
    decoration: BoxDecoration(
      color: isSelected
          ? cs.primary
          : onArtwork
              ? Colors.black.withValues(alpha: 0.4)
              : Colors.transparent,
      shape: BoxShape.circle,
      border: Border.all(
        color: onArtwork
            ? Colors.white
            : isSelected
                ? cs.primary
                : cs.onSurface.withValues(alpha: 0.4),
        width: 1.5,
      ),
    ),
    child: isSelected ? Icon(Icons.check, size: 14, color: cs.onPrimary) : null,
  );
}

Widget _circleBadge({
  required Color color,
  required IconData icon,
  required Color iconColor,
  double iconSize = 12,
  Color? borderColor,
  double borderWidth = 1.5,
  bool shadow = true,
}) =>
    Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: borderColor != null ? Border.all(color: borderColor, width: borderWidth) : null,
        boxShadow: shadow
            ? [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 4)]
            : null,
      ),
      child: Icon(icon, size: iconSize, color: iconColor),
    );

Widget libraryCollectionTitleRow(
  BuildContext context, {
  required String sourceId,
  required String title,
  required bool enabled,
  required TextStyle? style,
  bool showPin = false,
  bool showServerIcon = false,
}) {
  final cs = Theme.of(context).colorScheme;
  return Row(
    children: [
      if (showPin) ...[
        Icon(Icons.push_pin, size: 14, color: cs.onSurface.withValues(alpha: 0.5)),
        const SizedBox(width: 4),
      ],
      if (showServerIcon) ...[
        Icon(Icons.cloud_done_rounded, size: 16, color: cs.secondary),
        const SizedBox(width: 4),
      ],
      Expanded(
        child: PlayingCollectionTitle(
          sourceId: sourceId,
          text: title,
          enabled: enabled,
          style: style,
        ),
      ),
    ],
  );
}

Widget libraryAlbumArt(AlbumModel album, {required double fallbackIconSize}) => CachedArtwork(
      albumId: album.id,
      artworkUrl: resolveAlbumArtworkUrl(albumId: album.id, coverArt: album.coverArt),
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      fallbackIconSize: fallbackIconSize,
      sizeHint: ArtworkSizeHint.thumbnail,
    );

Widget libraryArtistSubtitle({
  required String artist,
  required bool linkEnabled,
  required TextStyle? style,
  String? genre,
  bool isOfflineCopy = false,
  bool flexSuffixes = false,
}) {
  Widget suffix(String text) {
    final label = Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
    return flexSuffixes ? Flexible(child: label) : label;
  }

  return Row(
    children: [
      Flexible(child: ArtistLink(name: artist, enabled: linkEnabled, style: style)),
      if (genre != null) suffix(' · $genre'),
      if (isOfflineCopy) suffix(' · Offline copy'),
    ],
  );
}

Icon libraryChevron(BuildContext context) => Icon(
      Icons.chevron_right_rounded,
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.3),
    );

TextStyle? libraryListTitleStyle(BuildContext context, {Color? color}) =>
    Theme.of(context).textTheme.titleMedium?.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: color,
        );

TextStyle? libraryListSubtitleStyle(BuildContext context, {bool isOfflineCopy = false}) {
  final cs = Theme.of(context).colorScheme;
  return Theme.of(context).textTheme.bodyMedium?.copyWith(
        fontSize: 14,
        color: isOfflineCopy ? cs.secondary : cs.onSurface.withValues(alpha: 0.6),
      );
}

TextStyle? libraryTrailingMetaStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.4),
        );
