import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../services/playback_manager.dart';
import 'library_item_chrome.dart';
import 'playing_collection_builder.dart';

class AlbumListItem extends StatelessWidget {
  const AlbumListItem({
    super.key,
    required this.album,
    this.onTap,
    this.onLongPress,
    this.isAvailable = true,
    this.hasDownloadedSongs = false,
    this.isOfflineCopy = false,
    this.isPinned = false,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.genre,
  });

  final AlbumModel album;
  final VoidCallback? onTap, onLongPress;
  final bool isAvailable,
      hasDownloadedSongs,
      isOfflineCopy,
      isPinned,
      isSelectionMode,
      isSelected;
  final String? genre;

  @override
  Widget build(BuildContext context) {
    final sourceId = PlaybackManager.albumSource(album.id);
    return libraryListRow(
      context,
      opacity: isAvailable ? 1.0 : 0.4,
      onTap: isAvailable ? onTap : null,
      onLongPress: onLongPress,
      isSelectionMode: isSelectionMode,
      isSelected: isSelected,
      leading: libraryListArtwork(
        context,
        isDownloaded: hasDownloadedSongs,
        isOfflineCopy: isOfflineCopy,
        child: libraryAlbumArt(album, fallbackIconSize: 24),
      ),
      title: libraryCollectionTitleRow(
        context,
        sourceId: sourceId,
        title: album.title,
        enabled: isAvailable && !isSelectionMode,
        showPin: isPinned,
        style: libraryListTitleStyle(
          context,
          color: isAvailable ? Theme.of(context).colorScheme.onSurface : Colors.grey,
        ),
      ),
      subtitle: libraryArtistSubtitle(
        artist: album.artist,
        linkEnabled: !isSelectionMode,
        genre: genre,
        isOfflineCopy: isOfflineCopy,
        style: libraryListSubtitleStyle(context, isOfflineCopy: isOfflineCopy),
      ),
      trailing: [
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Text('${album.songCount} songs', style: libraryTrailingMetaStyle(context)),
        ),
        PlayingCollectionIndicator(
          sourceId: sourceId,
          enabled: !isSelectionMode,
          leadingSpacing: 8,
        ),
        if (!isSelectionMode) ...[const SizedBox(width: 8), libraryChevron(context)],
      ],
    );
  }
}
