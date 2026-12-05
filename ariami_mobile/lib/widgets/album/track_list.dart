import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../../services/api/connection_service.dart';
import '../../services/playback_manager.dart';
import '../../utils/song_from_model.dart';
import '../common/cached_artwork.dart';
import '../common/queue_action_confirmation.dart';
import '../common/song_overflow_menu.dart';
import '../common/swipe_to_queue.dart';
import '../common/track_badge.dart';
import '../player/progress_fill.dart' show ProgressFillRow;

class TrackListItem extends StatelessWidget {
  final SongModel track;
  final VoidCallback? onTap;
  final bool isCurrentTrack, isDownloaded, isCached, isAvailable;
  final String? albumName, albumArtist;

  const TrackListItem({
    super.key,
    required this.track,
    this.onTap,
    this.isCurrentTrack = false,
    this.isDownloaded = false,
    this.isCached = false,
    this.isAvailable = true,
    this.albumName,
    this.albumArtist,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final titleColor = isCurrentTrack ? theme.primaryColor : (isAvailable ? text.bodyLarge?.color : Colors.grey);

    return ProgressFillRow(
      songId: track.id,
      child: SwipeToQueue(
        itemKey: ValueKey('album_queue_${track.id}'),
        addToQueueEnabled: isAvailable,
        onAddToQueue: () => showQueueAdditionToast(
          context,
          message: 'Added to end of queue',
          firstIndex: PlaybackManager().addToQueue(songFromModel(track)),
        ),
        child: Opacity(
          opacity: isAvailable ? 1.0 : 0.4,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: isAvailable ? onTap : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(children: [
                  _buildLeading(),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Flexible(
                          child: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: isCurrentTrack ? FontWeight.w600 : FontWeight.w500,
                              color: titleColor,
                            ),
                          ),
                        ),
                        TrackBadge(hasLyrics: track.hasLyrics, isInstrumental: track.isInstrumental),
                      ]),
                      const SizedBox(height: 4),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: text.bodyMedium?.color?.withValues(alpha: 0.7) ?? Colors.grey[600],
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    formatMinSec(track.duration),
                    style: TextStyle(fontSize: 13, color: text.bodySmall?.color?.withValues(alpha: 0.5)),
                  ),
                  if (isAvailable) ...[
                    const SizedBox(width: 8),
                    SongOverflowMenu(
                      song: track,
                      onPlay: onTap,
                      isDownloaded: isDownloaded,
                      albumName: albumName,
                      albumArtist: albumArtist,
                    ),
                  ] else
                    const SizedBox(width: 48),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLeading() {
    final badge = isDownloaded
        ? (Colors.green[600], Icons.download_done)
        : (isCached ? (Colors.blue[400], Icons.cloud_done) : null);
    final placeholder = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(4)),
      child: const Icon(Icons.music_note, color: Colors.grey),
    );
    final baseUrl = ConnectionService().apiClient?.baseUrl;

    return Stack(children: [
      track.albumId != null
          ? CachedArtwork(
              albumId: track.albumId!,
              artworkUrl: baseUrl != null ? '$baseUrl/artwork/${track.albumId}' : null,
              width: 48,
              height: 48,
              borderRadius: BorderRadius.circular(4),
              fallback: placeholder,
              fallbackIcon: Icons.music_note,
              fallbackIconSize: 24,
              sizeHint: ArtworkSizeHint.thumbnail,
            )
          : placeholder,
      if (badge != null)
        Positioned(
          bottom: 0,
          right: 0,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(color: badge.$1, shape: BoxShape.circle),
            child: Icon(badge.$2, size: 10, color: Colors.white),
          ),
        ),
    ]);
  }
}
