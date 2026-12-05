import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../services/playback_manager.dart';
import '../../utils/constants.dart';
import 'library_item_chrome.dart';
import 'playlist_artwork.dart';

class PlaylistCard extends StatelessWidget {
  const PlaylistCard({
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
    return libraryGridCard(
      context,
      sourceId: id,
      onTap: onTap,
      onLongPress: onLongPress,
      hasDownloadedSongs: hasDownloadedSongs,
      isOfflineCopy: isOfflineCopy,
      isPinned: isPinned,
      isSelectionMode: isSelectionMode,
      isSelected: isSelected,
      expandCaption: true,
      captionTopGap: 12,
      titleGap: 4,
      artwork: PlaylistArtwork(
        playlistName: playlist.name,
        customImagePath: playlist.customImagePath,
        albumIds: albumIds,
        isLikedSongs: isLikedSongs,
        iconSize: 48,
      ),
      title: libraryCollectionTitleRow(
        context,
        sourceId: id,
        title: playlist.name,
        enabled: !isSelectionMode,
        showServerIcon: isImportedFromServer,
        style: AppTheme.heading(15, color: context.colors.textPrimary),
      ),
      subtitle: Text(
        '${playlist.songCount} songs${isOfflineCopy ? ' · Offline copy' : ''}',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              color: context.colors.textSecondary,
            ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class CreatePlaylistCard extends StatelessWidget {
  const CreatePlaylistCard({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) =>
      _actionTile(context, onTap: onTap, title: 'Create Playlist', icon: Icons.add_rounded);
}

class ImportFromServerCard extends StatelessWidget {
  const ImportFromServerCard({
    super.key,
    required this.serverPlaylistCount,
    required this.onTap,
  });
  final int serverPlaylistCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _actionTile(
        context,
        onTap: onTap,
        title: 'Import from Server',
        subtitle: '$serverPlaylistCount new available',
        icon: Icons.cloud_download_rounded,
      );
}

Widget _actionTile(
  BuildContext context, {
  required VoidCallback onTap,
  required String title,
  required IconData icon,
  String? subtitle,
}) {
  final colors = context.colors;
  return libraryGridCard(
    context,
    onTap: onTap,
    artwork: DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: BorderRadius.circular(AppTheme.coverRadius),
      ),
      child: Center(child: Icon(icon, size: 32, color: colors.textPrimary)),
    ),
    title: Text(
      title,
      style: AppTheme.heading(15, color: colors.textPrimary),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: subtitle == null
        ? null
        : Text(
            subtitle,
            style: TextStyle(fontSize: 13, color: colors.textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
  );
}
