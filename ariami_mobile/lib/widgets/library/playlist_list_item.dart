import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../services/playback_manager.dart';
import 'library_item_chrome.dart';
import 'playing_collection_builder.dart';
import 'playlist_artwork.dart';

class PlaylistListItem extends StatelessWidget {
  const PlaylistListItem({
    super.key,
    required this.playlist,
    required this.onTap,
    this.onLongPress,
    this.albumIds = const [],
    this.isLikedSongs = false,
    this.isImportedFromServer = false,
    this.hasDownloadedSongs = false,
    this.isOfflineCopy = false,
    this.isPinned = false,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.sourceId,
  });

  final PlaylistModel playlist;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final List<String> albumIds;
  final bool isLikedSongs,
      isImportedFromServer,
      hasDownloadedSongs,
      isOfflineCopy,
      isPinned,
      isSelectionMode,
      isSelected;
  final String? sourceId;

  @override
  Widget build(BuildContext context) {
    final id = sourceId ?? PlaybackManager.playlistSource(playlist.id);
    return libraryListRow(
      context,
      onTap: onTap,
      onLongPress: onLongPress,
      isSelectionMode: isSelectionMode,
      isSelected: isSelected,
      leading: libraryListArtwork(
        context,
        isDownloaded: hasDownloadedSongs,
        isOfflineCopy: isOfflineCopy,
        child: PlaylistArtwork(
          playlistName: playlist.name,
          customImagePath: playlist.customImagePath,
          albumIds: albumIds,
          isLikedSongs: isLikedSongs,
          iconSize: 24,
          decodeWidth: 56,
        ),
      ),
      title: libraryCollectionTitleRow(
        context,
        sourceId: id,
        title: playlist.name,
        enabled: !isSelectionMode,
        showPin: isPinned,
        showServerIcon: isImportedFromServer,
        style: libraryListTitleStyle(context),
      ),
      subtitle: Text(
        '${playlist.songCount} songs${isOfflineCopy ? ' · Offline copy' : ''}',
        style: libraryListSubtitleStyle(context, isOfflineCopy: isOfflineCopy),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: [
        PlayingCollectionIndicator(
          sourceId: id,
          enabled: !isSelectionMode,
          leadingSpacing: 8,
          trailingSpacing: 8,
        ),
        if (!isSelectionMode) libraryChevron(context),
      ],
    );
  }
}
