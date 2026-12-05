import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';
import '../../../models/api_models.dart';
import '../../../services/api/connection_service.dart';
import '../../../services/playback_manager.dart';
import '../../../utils/song_from_model.dart';
import '../../../widgets/common/queue_action_confirmation.dart';
import '../../../widgets/common/song_overflow_menu.dart';
import '../../../widgets/common/swipe_to_queue.dart';
import '../../../widgets/common/track_badge.dart';
import '../../../widgets/player/progress_fill.dart';
import 'album_art_with_badge.dart';

class SongListItem extends StatefulWidget {
  final SongModel song;
  final int index;
  final bool isAvailable, isDownloaded;
  final ConnectionService connectionService;
  final VoidCallback? onTap, onRemove;
  final String? albumName, albumArtist;

  const SongListItem({
    super.key,
    required this.song,
    required this.index,
    required this.isAvailable,
    required this.isDownloaded,
    required this.connectionService,
    this.onTap,
    this.onRemove,
    this.albumName,
    this.albumArtist,
  });

  @override
  State<SongListItem> createState() => _SongListItemState();
}

class _SongListItemState extends State<SongListItem> {
  static const _swipeEdgeGuard = 24.0;
  bool _dismissSwipeArmed = true;

  void _setSwipeArmed(bool armed) {
    if (_dismissSwipeArmed != armed) setState(() => _dismissSwipeArmed = armed);
  }

  void _addSongToQueue() {
    final idx = PlaybackManager().addToQueue(songFromModel(widget.song));
    if (mounted) showQueueAdditionToast(context, message: 'Added to end of queue', firstIndex: idx);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.song;
    return LayoutBuilder(
      builder: (_, constraints) => ProgressFillRow(
        songId: s.id,
        child: Listener(
          onPointerDown: (e) => _setSwipeArmed(
            e.localPosition.dx >= _swipeEdgeGuard &&
                e.localPosition.dx <= constraints.maxWidth - _swipeEdgeGuard,
          ),
          onPointerUp: (_) => _setSwipeArmed(true),
          onPointerCancel: (_) => _setSwipeArmed(true),
          child: SwipeToQueue(
            itemKey: ValueKey('playlist_queue_${s.id}_${widget.index}'),
            addToQueueEnabled: widget.isAvailable,
            onAddToQueue: _addSongToQueue,
            onRemove: _dismissSwipeArmed ? widget.onRemove : null,
            child: Opacity(
              opacity: widget.isAvailable ? 1.0 : 0.4,
              child: ListTile(
                leading: AlbumArtWithBadge(
                  song: s,
                  isDownloaded: widget.isDownloaded,
                  connectionService: widget.connectionService,
                ),
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        s.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: widget.isAvailable ? null : Colors.grey),
                      ),
                    ),
                    TrackBadge(hasLyrics: s.hasLyrics, isInstrumental: s.isInstrumental),
                  ],
                ),
                subtitle: Text(
                  s.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.grey[600]),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(formatMinSec(s.duration), style: TextStyle(color: Colors.grey[600])),
                    if (widget.isAvailable) ...[
                      const SizedBox(width: 8),
                      SongOverflowMenu(
                        song: s,
                        onPlay: widget.onTap,
                        isDownloaded: widget.isDownloaded,
                        albumName: widget.albumName,
                        albumArtist: widget.albumArtist,
                        onRemoveFromPlaylist: widget.onRemove,
                      ),
                    ] else
                      const SizedBox(width: 48),
                  ],
                ),
                onTap: widget.isAvailable ? widget.onTap : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
