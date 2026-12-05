import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../services/playback_manager.dart';
import '../../utils/constants.dart';
import 'library_item_chrome.dart';
import 'playing_collection_builder.dart';

class AlbumGridItem extends StatelessWidget {
  const AlbumGridItem({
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
    this.artistLinkEnabled = true,
  });

  final AlbumModel album;
  final VoidCallback? onTap, onLongPress;
  final bool isAvailable,
      hasDownloadedSongs,
      isOfflineCopy,
      isPinned,
      isSelectionMode,
      isSelected,
      artistLinkEnabled;
  final String? genre;

  @override
  Widget build(BuildContext context) {
    final sourceId = PlaybackManager.albumSource(album.id);
    return libraryGridCard(
      context,
      sourceId: sourceId,
      opacity: isAvailable ? 1.0 : 0.4,
      onTap: isAvailable ? onTap : null,
      onLongPress: onLongPress,
      hasDownloadedSongs: hasDownloadedSongs,
      isOfflineCopy: isOfflineCopy,
      isPinned: isPinned,
      isSelectionMode: isSelectionMode,
      isSelected: isSelected,
      artwork: libraryAlbumArt(album, fallbackIconSize: 48),
      title: PlayingCollectionTitle(
        sourceId: sourceId,
        text: album.title,
        enabled: isAvailable && !isSelectionMode,
        style: AppTheme.heading(15, color: context.colors.textPrimary),
      ),
      subtitle: libraryArtistSubtitle(
        artist: album.artist,
        linkEnabled: artistLinkEnabled && !isSelectionMode,
        genre: genre,
        isOfflineCopy: isOfflineCopy,
        flexSuffixes: true,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: context.colors.textSecondary,
              fontSize: 13,
            ),
      ),
    );
  }
}
