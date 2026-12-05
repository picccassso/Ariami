import 'package:flutter/material.dart';
import '../../../../models/api_models.dart';
import '../../../../models/song.dart';
import '../../../../widgets/library/song_list_item.dart';
import '../library_state.dart';

class SongsSection extends StatelessWidget {
  final LibraryState state;
  final bool isOffline;
  final Function(SongModel) onSongTap;
  final Function(SongModel) onSongLongPress;
  final Function(Song) onOfflineSongTap;
  final Function(Song) onOfflineSongLongPress;
  final bool isSelectionMode;
  final Set<String> selectedSongIds;

  const SongsSection({
    super.key,
    required this.state,
    required this.isOffline,
    required this.onSongTap,
    required this.onSongLongPress,
    required this.onOfflineSongTap,
    required this.onOfflineSongLongPress,
    this.isSelectionMode = false,
    this.selectedSongIds = const {},
  });

  Widget _emptySliver(String message) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            message,
            style: const TextStyle(color: Colors.grey),
            textAlign: TextAlign.center,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (state.isOfflineMode) {
      if (state.offlineSongs.isEmpty) {
        return _emptySliver('No downloaded standalone songs');
      }
      return SliverList(
        delegate: SliverChildBuilderDelegate(
          (_, index) {
            final song = state.offlineSongs[index];
            return SongListItem(
              key: ValueKey('song-${song.id}'),
              song: SongModel(
                id: song.id,
                title: song.title,
                artist: song.artist,
                albumId: song.albumId,
                duration: song.duration.inSeconds,
                trackNumber: song.trackNumber,
              ),
              onTap: () => onOfflineSongTap(song),
              onLongPress: () => onOfflineSongLongPress(song),
              isDownloaded: state.isSongDownloaded(song.id),
              isCached: state.isSongCached(song.id),
              isAvailable: true,
              albumName: song.album,
              albumArtist: song.albumArtist,
              isSelectionMode: isSelectionMode,
              isSelected: selectedSongIds.contains(song.id),
            );
          },
          childCount: state.offlineSongs.length,
        ),
      );
    }

    final songs = state.onlineSongsToShow;
    if (songs.isEmpty) return _emptySliver('No songs found');

    final albumById = {for (final a in state.albums) a.id: a};
    return SliverList(
      delegate: SliverChildBuilderDelegate(
        (_, index) {
          final song = songs[index];
          final isDownloaded = state.isSongDownloaded(song.id);
          final isCached = state.isSongCached(song.id);
          final isAvailable = !isOffline || isDownloaded || isCached;
          final album = song.albumId == null ? null : albumById[song.albumId!];

          return SongListItem(
            key: ValueKey('song-${song.id}'),
            song: song,
            onTap: isAvailable ? () => onSongTap(song) : null,
            onLongPress: () => onSongLongPress(song),
            isDownloaded: isDownloaded,
            isCached: isCached,
            isAvailable: isAvailable,
            isOfflineCopy: state.isOfflineCopySong(song.id),
            albumName: album?.title,
            albumArtist: album?.artist,
            isSelectionMode: isSelectionMode,
            isSelected: selectedSongIds.contains(song.id),
          );
        },
        childCount: songs.length,
      ),
    );
  }
}
