import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../../screens/playlist/add_to_playlist_screen.dart';
import '../../services/playback_manager.dart';
import '../../utils/artwork_url.dart';
import '../../utils/song_from_model.dart';
import '../common/cached_artwork.dart';
import '../common/mini_player_aware_bottom_sheet.dart';
import '../common/playing_bars.dart';
import '../common/queue_action_confirmation.dart';
import '../common/song_artwork.dart';
import '../common/song_overflow_menu.dart';
import '../common/swipe_to_queue.dart';
import '../common/track_badge.dart';
import '../player/progress_fill.dart' show ProgressFillRow;

class SearchResultSongItem extends StatefulWidget {
  final SongModel song;
  final VoidCallback onTap;
  final String? searchQuery, albumName, albumArtist, lyricSnippet;
  final bool isDownloaded, isCached, isAvailable, showRemoveFromRecent, isInRecentSearch;
  final VoidCallback? onRemove;

  const SearchResultSongItem({
    super.key,
    required this.song,
    required this.onTap,
    this.searchQuery,
    this.albumName,
    this.albumArtist,
    this.isDownloaded = false,
    this.isCached = false,
    this.isAvailable = true,
    this.onRemove,
    this.showRemoveFromRecent = false,
    this.isInRecentSearch = false,
    this.lyricSnippet,
  });

  @override
  State<SearchResultSongItem> createState() => _SearchResultSongItemState();
}

class _SearchResultSongItemState extends State<SearchResultSongItem> {
  static const _swipeEdgeGuard = 24.0;
  bool _dismissSwipeArmed = true;

  void _setDismissArmed(bool armed) {
    if (_dismissSwipeArmed != armed) setState(() => _dismissSwipeArmed = armed);
  }

  @override
  Widget build(BuildContext context) {
    final playback = PlaybackManager();
    final song = widget.song;

    return ProgressFillRow(
      songId: song.id,
      child: ListenableBuilder(
        listenable: playback,
        builder: (context, _) {
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final text = theme.textTheme;
          final isCurrent = widget.isAvailable && playback.currentSong?.id == song.id;
          final titleColor = !widget.isAvailable ? Colors.grey : (isCurrent ? scheme.primary : text.bodyLarge?.color);

          final content = Opacity(
            opacity: widget.isAvailable ? 1.0 : 0.5,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: widget.isAvailable ? widget.onTap : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(children: [
                    _buildLeading(theme, scheme),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Flexible(
                            child: Text(
                              song.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w500,
                                color: titleColor,
                              ),
                            ),
                          ),
                          TrackBadge(hasLyrics: song.hasLyrics, isInstrumental: song.isInstrumental),
                        ]),
                        const SizedBox(height: 4),
                        Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            color: text.bodyMedium?.color?.withValues(alpha: 0.7) ?? Colors.grey[600],
                          ),
                        ),
                        if (widget.lyricSnippet?.isNotEmpty ?? false) ...[
                          const SizedBox(height: 2),
                          Text(
                            '“${widget.lyricSnippet}”',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                              color: text.bodySmall?.color?.withValues(alpha: 0.7) ?? Colors.grey[600],
                            ),
                          ),
                        ],
                      ]),
                    ),
                    const SizedBox(width: 16),
                    Text(
                      formatMinSec(song.duration),
                      style: TextStyle(fontSize: 13, color: text.bodySmall?.color?.withValues(alpha: 0.5)),
                    ),
                    if (isCurrent) ...[
                      const SizedBox(width: 8),
                      PlayingBars(playing: playback.isPlaying || playback.isLoading, color: scheme.primary, size: 16),
                    ],
                    if (widget.isAvailable) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        icon: Icon(Icons.more_vert_rounded, size: 20, color: scheme.onSurface.withValues(alpha: 0.5)),
                        onPressed: () => _showSongMenu(context),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                      ),
                    ] else
                      const SizedBox(width: 48),
                  ]),
                ),
              ),
            ),
          );

          final swipeable = SwipeToQueue(
            itemKey: ValueKey('search_queue_${song.id}'),
            addToQueueEnabled: widget.isAvailable,
            onAddToQueue: () => _queueSong(context, playNext: false),
            onRemove: widget.onRemove != null && _dismissSwipeArmed ? widget.onRemove : null,
            child: content,
          );
          if (widget.onRemove == null) return swipeable;

          return LayoutBuilder(
            builder: (_, c) => Listener(
              onPointerDown: (e) => _setDismissArmed(
                e.localPosition.dx >= _swipeEdgeGuard && e.localPosition.dx <= c.maxWidth - _swipeEdgeGuard,
              ),
              onPointerUp: (_) => _setDismissArmed(true),
              onPointerCancel: (_) => _setDismissArmed(true),
              child: swipeable,
            ),
          );
        },
      ),
    );
  }

  void _showSongMenu(BuildContext context) {
    final song = widget.song;
    ListTile item(IconData icon, String label, VoidCallback action, {Color? color}) => ListTile(
          leading: Icon(icon, color: color),
          title: Text(label, style: color != null ? TextStyle(color: color) : null),
          onTap: () {
            Navigator.pop(context);
            action();
          },
        );

    showAriamiSheet<void>(
      context: context,
      header: AriamiSheetHeader(title: song.title, subtitle: song.artist, leading: SongArtwork(song: song)),
      items: [
        item(Icons.play_arrow, 'Play', widget.onTap),
        SongLikeMenuItem(song: song),
        item(Icons.skip_next, 'Play Next', () => _queueSong(context, playNext: true)),
        item(Icons.queue_music, 'Add to End of Queue', () => _queueSong(context, playNext: false)),
        item(Icons.playlist_add, 'Add to Playlist', () => AddToPlaylistScreen.showForSong(
          context,
          song.id,
          albumId: song.albumId,
          title: song.title,
          artist: song.artist,
          duration: song.duration,
        )),
        if (song.albumId != null)
          item(Icons.album_outlined, 'Show in album', () => Navigator.of(context).pushNamed(
            '/album',
            arguments: AlbumModel(
              id: song.albumId!,
              title: widget.albumName ?? 'Unknown Album',
              artist: widget.albumArtist ?? song.artist,
              songCount: 0,
              duration: 0,
            ),
          )),
        if (widget.showRemoveFromRecent && widget.onRemove != null)
          item(Icons.delete_outline, 'Remove from Recent', widget.onRemove!, color: Colors.red),
      ],
    );
  }

  void _queueSong(BuildContext context, {required bool playNext}) {
    final song = songFromModel(widget.song);
    final index = playNext ? PlaybackManager().playNext(song) : PlaybackManager().addToQueue(song);
    showQueueAdditionToast(context, message: playNext ? 'Playing next' : 'Added to end of queue', firstIndex: index);
  }

  Widget _badge({double? top, double? bottom, required Color? bg, required Color fg, required IconData icon}) =>
      Positioned(
        top: top,
        bottom: bottom,
        right: 0,
        child: Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
          child: Icon(icon, size: 10, color: fg),
        ),
      );

  Widget _buildLeading(ThemeData theme, ColorScheme scheme) {
    final artwork = resolveSongArtwork(songId: widget.song.id, albumId: widget.song.albumId);
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(children: [
        CachedArtwork(
          albumId: artwork.cacheId,
          artworkUrl: artwork.url,
          width: 48,
          height: 48,
          borderRadius: BorderRadius.circular(4),
          fallback: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: theme.primaryColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Icon(Icons.music_note, color: theme.primaryColor),
          ),
          fallbackIcon: Icons.music_note,
          fallbackIconSize: 24,
          sizeHint: ArtworkSizeHint.thumbnail,
        ),
        if (widget.isInRecentSearch)
          _badge(top: 0, bg: scheme.primaryContainer, fg: scheme.onPrimaryContainer, icon: Icons.history_rounded),
        if (widget.isDownloaded)
          _badge(bottom: 0, bg: Colors.green[600], fg: Colors.white, icon: Icons.download_done)
        else if (widget.isCached)
          _badge(bottom: 0, bg: Colors.grey[600], fg: Colors.white, icon: Icons.cloud_done),
      ]),
    );
  }
}
