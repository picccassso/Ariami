import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../../screens/playlist/create_playlist_screen.dart';
import '../../screens/playlist/widgets/playlist_cover_art.dart';
import '../../services/api/connection_service.dart';
import '../../services/playlist_service.dart';
import '../../utils/image_decode.dart';
import '../common/mini_player_aware_bottom_sheet.dart';

class AlbumPlaylistAddResult {
  final String playlistId, playlistName;
  final List<String> addedSongIds;

  const AlbumPlaylistAddResult({
    required this.playlistId,
    required this.playlistName,
    required this.addedSongIds,
  });

  int get addedCount => addedSongIds.length;
}

Future<AlbumPlaylistAddResult?> showAlbumPlaylistPicker({
  required BuildContext context,
  required AlbumModel album,
  required List<SongModel> songs,
  required ConnectionService connectionService,
}) {
  final url = connectionService.resolveServerUrl(album.coverArt);
  final placeholder = Container(color: Colors.grey[300], child: const Icon(Icons.album));

  return showAriamiSheet<AlbumPlaylistAddResult>(
    context: context,
    header: AriamiSheetHeader(
      title: 'Add Album to Playlist',
      subtitle: '${songs.length} songs from "${album.title}"',
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 44,
          height: 44,
          child: url != null && url.isNotEmpty
              ? Image(
                  image: resizedForDisplay(context, NetworkImage(url, headers: connectionService.authHeaders), 44),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => placeholder,
                )
              : placeholder,
        ),
      ),
    ),
    child: _AlbumPlaylistPickerBody(albumSongs: songs),
  );
}

class _AlbumPlaylistPickerBody extends StatefulWidget {
  final List<SongModel> albumSongs;
  const _AlbumPlaylistPickerBody({required this.albumSongs});

  @override
  State<_AlbumPlaylistPickerBody> createState() => _AlbumPlaylistPickerBodyState();
}

class _AlbumPlaylistPickerBodyState extends State<_AlbumPlaylistPickerBody> {
  final _playlistService = PlaylistService();
  bool _isAdding = false;

  @override
  void initState() {
    super.initState();
    _playlistService.loadPlaylists();
  }

  Future<void> _createNewPlaylist() async {
    final playlist = await CreatePlaylistScreen.show(context);
    if (playlist != null && mounted) await _addAlbumToPlaylist(playlist);
  }

  Future<void> _addAlbumToPlaylist(PlaylistModel playlist) async {
    setState(() => _isAdding = true);
    final addedSongIds = <String>[];
    for (final song in widget.albumSongs) {
      if (playlist.songIds.contains(song.id)) continue;
      await _playlistService.addSongToPlaylist(
        playlistId: playlist.id,
        songId: song.id,
        albumId: song.albumId,
        title: song.title,
        artist: song.artist,
        duration: song.duration,
      );
      addedSongIds.add(song.id);
    }
    if (!mounted) return;
    Navigator.pop(
      context,
      AlbumPlaylistAddResult(playlistId: playlist.id, playlistName: playlist.name, addedSongIds: addedSongIds),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isAdding) {
      return const Padding(padding: EdgeInsets.symmetric(vertical: 32), child: Center(child: CircularProgressIndicator()));
    }
    return ListenableBuilder(
      listenable: _playlistService,
      builder: (_, __) {
        final playlists = _playlistService.playlists;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(4)),
                child: const Icon(Icons.add, color: Colors.grey),
              ),
              title: const Text('Create New Playlist'),
              onTap: _createNewPlaylist,
            ),
            const Divider(height: 1),
            if (playlists.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.queue_music, size: 48, color: Colors.grey[400]),
                    const SizedBox(height: 8),
                    Text('No playlists yet', style: TextStyle(color: Colors.grey[600])),
                  ],
                ),
              )
            else
              for (final playlist in playlists) _buildPlaylistTile(playlist),
          ],
        );
      },
    );
  }

  Widget _buildPlaylistTile(PlaylistModel playlist) {
    final existing = widget.albumSongs.where((s) => playlist.songIds.contains(s.id)).length;
    final allIn = existing == widget.albumSongs.length;
    final subtitle = allIn
        ? 'All songs already in playlist'
        : existing > 0
            ? '$existing/${widget.albumSongs.length} songs already added'
            : '${playlist.songCount} song${playlist.songCount != 1 ? 's' : ''}';

    return ListTile(
      leading: PlaylistCoverArt(playlist: playlist),
      title: Text(playlist.name),
      subtitle: Text(subtitle),
      trailing: allIn ? const Icon(Icons.check, color: Colors.green) : const Icon(Icons.add),
      onTap: allIn ? null : () => _addAlbumToPlaylist(playlist),
    );
  }
}
