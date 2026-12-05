import 'package:flutter/material.dart';
import '../../services/playback_manager.dart';
import '../collection_play_buttons.dart';
import '../download/collection_download_button.dart';

class AlbumActionButtons extends StatelessWidget {
  final String albumId;
  final bool isAlbumFullyDownloaded, hasSongs, isPinned;
  final List<String> songIds;
  final VoidCallback? onDownloadAlbum, onCancelDownload;
  final VoidCallback onAddToPlaylist, onAddToQueue, onShuffleAll, onPlayAll, onTogglePin;

  const AlbumActionButtons({
    super.key,
    required this.albumId,
    required this.isAlbumFullyDownloaded,
    required this.hasSongs,
    required this.isPinned,
    required this.songIds,
    required this.onDownloadAlbum,
    this.onCancelDownload,
    required this.onAddToPlaylist,
    required this.onAddToQueue,
    required this.onShuffleAll,
    required this.onPlayAll,
    required this.onTogglePin,
  });

  @override
  Widget build(BuildContext context) {
    final sourceId = PlaybackManager.albumSource(albumId);
    final pinColor = isPinned ? Theme.of(context).colorScheme.primary : null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(children: [
            CollectionDownloadButton(
              songIds: songIds,
              isFullyDownloaded: isAlbumFullyDownloaded,
              onPressed: onDownloadAlbum,
              onCancel: onCancelDownload,
              collectionLabel: 'album',
              iconSize: 28,
            ),
            IconButton(icon: const Icon(Icons.playlist_add_rounded), onPressed: onAddToPlaylist, iconSize: 28),
            IconButton(icon: const Icon(Icons.queue_music_rounded), onPressed: onAddToQueue, iconSize: 28),
            IconButton(
              icon: Icon(isPinned ? Icons.push_pin : Icons.push_pin_outlined, color: pinColor),
              onPressed: onTogglePin,
              iconSize: 28,
              tooltip: isPinned ? 'Unpin album' : 'Pin album',
            ),
          ]),
          Row(children: [
            CollectionShuffleButton(sourceId: sourceId, onShuffle: hasSongs ? onShuffleAll : null),
            const SizedBox(width: 8),
            CollectionPlayButton(sourceId: sourceId, onPlay: hasSongs ? onPlayAll : null),
          ]),
        ],
      ),
    );
  }
}
