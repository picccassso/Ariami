import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../screens/playlist/add_to_playlist_screen.dart';
import '../../services/api/connection_service.dart';
import '../../services/download/download_manager.dart';
import '../../services/playback_manager.dart';
import '../../utils/artwork_url.dart';
import '../../utils/song_from_model.dart';
import '../common/cached_artwork.dart';
import '../common/mini_player_aware_bottom_sheet.dart';
import '../common/queue_action_confirmation.dart';
import '../common/song_artwork.dart';
import '../common/song_overflow_menu.dart';
import '../common/swipe_to_queue.dart';
import '../common/track_badge.dart';
import '../player/progress_fill.dart' show ProgressFillRow;
import 'library_item_chrome.dart';

class SongListItem extends StatelessWidget {
  const SongListItem({
    super.key,
    required this.song,
    this.onTap,
    this.onLongPress,
    this.isDownloaded = false,
    this.isCached = false,
    this.isAvailable = true,
    this.isOfflineCopy = false,
    this.albumName,
    this.albumArtist,
    this.isSelectionMode = false,
    this.isSelected = false,
    this.artistLinkEnabled = true,
  });

  final SongModel song;
  final VoidCallback? onTap, onLongPress;
  final bool isDownloaded,
      isCached,
      isAvailable,
      isOfflineCopy,
      isSelectionMode,
      isSelected,
      artistLinkEnabled;
  final String? albumName, albumArtist;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final artwork = resolveSongArtwork(songId: song.id, albumId: song.albumId);

    return ProgressFillRow(
      songId: song.id,
      child: SwipeToQueue(
        itemKey: ValueKey('library_queue_${song.id}'),
        addToQueueEnabled: isAvailable && !isSelectionMode,
        onAddToQueue: () => _enqueue(context, playNext: false),
        child: libraryListRow(
          context,
          opacity: isAvailable ? 1.0 : 0.5,
          onTap: isAvailable ? onTap : null,
          onLongPress: onLongPress,
          isSelectionMode: isSelectionMode,
          isSelected: isSelected,
          leading: libraryListArtwork(
            context,
            isDownloaded: isDownloaded,
            isOfflineCopy: isOfflineCopy,
            isCached: isCached,
            useCheckIcon: true,
            child: AspectRatio(
              aspectRatio: 1,
              child: CachedArtwork(
                albumId: artwork.cacheId,
                artworkUrl: artwork.url,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                borderRadius: BorderRadius.zero,
                fallback: ColoredBox(
                  color: Colors.grey[200]!,
                  child: const Icon(Icons.music_note, color: Colors.grey),
                ),
                fallbackIcon: Icons.music_note,
                fallbackIconSize: 24,
                sizeHint: ArtworkSizeHint.thumbnail,
              ),
            ),
          ),
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  song.title,
                  style: libraryListTitleStyle(
                    context,
                    color: isAvailable ? cs.onSurface : Colors.grey,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TrackBadge(
                hasLyrics: song.hasLyrics,
                isInstrumental: song.isInstrumental,
              ),
            ],
          ),
          subtitle: libraryArtistSubtitle(
            artist: song.artist,
            linkEnabled: artistLinkEnabled && !isSelectionMode,
            isOfflineCopy: isOfflineCopy,
            style: libraryListSubtitleStyle(context, isOfflineCopy: isOfflineCopy),
          ),
          trailing: [
            Text(formatMinSec(song.duration), style: libraryTrailingMetaStyle(context)),
            if (!isSelectionMode) ...[
              const SizedBox(width: 4),
              IconButton(
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: cs.onSurface.withValues(alpha: 0.5),
                  size: 20,
                ),
                onPressed: () => _showSongMenu(context),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showSongMenu(BuildContext context) {
    ListTile item(IconData icon, String label, VoidCallback? action, {Color? color}) =>
        ListTile(
          leading: Icon(icon, color: color),
          title: Text(label),
          onTap: action == null
              ? null
              : () {
                  Navigator.pop(context);
                  action();
                },
        );

    showAriamiSheet<void>(
      context: context,
      header: AriamiSheetHeader(
        title: song.title,
        subtitle: song.artist,
        leading: SongArtwork(song: song),
      ),
      items: [
        item(Icons.play_arrow, 'Play', onTap),
        SongLikeMenuItem(song: song),
        item(Icons.skip_next, 'Play Next', () => _enqueue(context, playNext: true)),
        item(Icons.queue_music, 'Add to End of Queue',
            () => _enqueue(context, playNext: false)),
        item(
          Icons.playlist_add,
          'Add to Playlist',
          () => AddToPlaylistScreen.showForSong(
            context,
            song.id,
            albumId: song.albumId,
            title: song.title,
            artist: song.artist,
            duration: song.duration,
          ),
        ),
        item(
          isDownloaded ? Icons.download_done : Icons.download,
          isDownloaded ? 'Downloaded' : 'Download',
          isDownloaded ? null : _handleDownload,
          color: isDownloaded ? Colors.green : null,
        ),
      ],
    );
  }

  void _enqueue(BuildContext context, {required bool playNext}) {
    final s = songFromModel(song);
    final index =
        playNext ? PlaybackManager().playNext(s) : PlaybackManager().addToQueue(s);
    showQueueAdditionToast(
      context,
      message: playNext ? 'Playing next' : 'Added to end of queue',
      firstIndex: index,
    );
  }

  void _handleDownload() {
    if (isDownloaded || ConnectionService().apiClient == null) return;
    DownloadManager().downloadSong(
      songId: song.id,
      title: song.title,
      artist: song.artist,
      albumId: song.albumId,
      albumName: albumName,
      albumArtist: albumArtist,
      albumArt: '',
      duration: song.duration,
      trackNumber: song.trackNumber,
      totalBytes: 0,
    );
  }
}
