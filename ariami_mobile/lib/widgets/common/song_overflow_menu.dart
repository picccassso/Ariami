import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../screens/playlist/add_to_playlist_screen.dart';
import '../../services/api/connection_service.dart';
import '../../services/download/download_manager.dart';
import '../../services/playback_manager.dart';
import '../../services/playlist_service.dart';
import '../../utils/song_from_model.dart';
import 'mini_player_aware_bottom_sheet.dart';
import 'queue_action_confirmation.dart';
import 'song_artwork.dart';

class SongOverflowMenu extends StatelessWidget {
  final SongModel song;
  final bool enabled;
  final bool isDownloaded;
  final VoidCallback? onPlay;
  final String? albumName;
  final String? albumArtist;
  final VoidCallback? onRemoveFromPlaylist;

  const SongOverflowMenu({
    super.key,
    required this.song,
    this.enabled = true,
    this.isDownloaded = false,
    this.onPlay,
    this.albumName,
    this.albumArtist,
    this.onRemoveFromPlaylist,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return const SizedBox(width: 48);
    return IconButton(
      icon: Icon(
        Icons.more_vert_rounded,
        size: 20,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5),
      ),
      onPressed: () => _showSongMenu(context),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
    );
  }

  ListTile _item(
    BuildContext context, {
    required IconData icon,
    required String label,
    Color? color,
    VoidCallback? onTap,
  }) =>
      ListTile(
        leading: Icon(icon, color: color),
        title: Text(label, style: color == null ? null : TextStyle(color: color)),
        onTap: onTap == null
            ? null
            : () {
                Navigator.pop(context);
                onTap();
              },
      );

  void _showSongMenu(BuildContext context) {
    showAriamiSheet<void>(
      context: context,
      header: AriamiSheetHeader(
        title: song.title,
        subtitle: song.artist,
        leading: SongArtwork(song: song),
      ),
      items: [
        _item(context, icon: Icons.play_arrow, label: 'Play', onTap: onPlay),
        SongLikeMenuItem(song: song),
        _item(
          context,
          icon: Icons.skip_next,
          label: 'Play Next',
          onTap: () => showQueueAdditionToast(
            context,
            message: 'Playing next',
            firstIndex: PlaybackManager().playNext(songFromModel(song)),
          ),
        ),
        _item(
          context,
          icon: Icons.queue_music,
          label: 'Add to End of Queue',
          onTap: () => showQueueAdditionToast(
            context,
            message: 'Added to end of queue',
            firstIndex: PlaybackManager().addToQueue(songFromModel(song)),
          ),
        ),
        _item(
          context,
          icon: Icons.playlist_add,
          label: 'Add to Playlist',
          onTap: () => AddToPlaylistScreen.showForSong(
            context,
            song.id,
            albumId: song.albumId,
            title: song.title,
            artist: song.artist,
            duration: song.duration,
          ),
        ),
        ListTile(
          leading: Icon(
            isDownloaded ? Icons.download_done : Icons.download,
            color: isDownloaded ? Colors.green : null,
          ),
          title: Text(isDownloaded ? 'Downloaded' : 'Download'),
          onTap: isDownloaded
              ? null
              : () {
                  Navigator.pop(context);
                  _handleDownload();
                },
        ),
        if (onRemoveFromPlaylist != null)
          _item(
            context,
            icon: Icons.playlist_remove,
            label: 'Remove from Playlist',
            color: Colors.red,
            onTap: onRemoveFromPlaylist,
          ),
      ],
    );
  }

  void _handleDownload() {
    if (ConnectionService().apiClient == null) return;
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

class SongLikeMenuItem extends StatefulWidget {
  final SongModel song;

  const SongLikeMenuItem({super.key, required this.song});

  @override
  State<SongLikeMenuItem> createState() => _SongLikeMenuItemState();
}

class _SongLikeMenuItemState extends State<SongLikeMenuItem> {
  final _playlistService = PlaylistService();
  late final _playlistsLoaded = _playlistService.loadPlaylists();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _playlistService,
        builder: (context, _) {
          final isLiked = _playlistService.isLikedSong(widget.song.id);
          return ListTile(
            leading: Icon(
              isLiked
                  ? Icons.thumb_down_alt_outlined
                  : Icons.thumb_up_alt_outlined,
            ),
            title: Text(isLiked ? 'Dislike song' : 'Like song'),
            onTap: () {
              final before = _playlistService
                  .getPlaylist(PlaylistService.likedSongsId)
                  ?.songIds;
              showUndoToast(
                context,
                isLiked ? 'Removed from Liked Songs' : 'Added to Liked Songs',
                onUndo: () => unawaited(
                  before == null
                      ? _toggleLike()
                      : _playlistService.restorePlaylistSongs(
                          PlaylistService.likedSongsId,
                          before,
                        ),
                ),
              );
              Navigator.pop(context);
              unawaited(_toggleLike());
            },
          );
        },
      );

  Future<void> _toggleLike() async {
    await _playlistsLoaded;
    await _playlistService.toggleLikedSong(
      widget.song.id,
      widget.song.albumId,
      title: widget.song.title,
      artist: widget.song.artist,
      duration: widget.song.duration,
    );
  }
}
