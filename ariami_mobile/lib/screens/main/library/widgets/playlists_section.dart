import 'package:flutter/material.dart';
import '../../../../models/api_models.dart';
import '../../../../services/playback_manager.dart';
import '../../../../services/playlist_service.dart';
import '../../../../utils/responsive.dart';
import '../../../../widgets/library/playlist_card.dart';
import '../../../../widgets/library/playlist_list_item.dart';
import '../../../../widgets/library/special_list_items.dart';
import '../library_state.dart';

List<String> playlistArtworkIds(PlaylistModel playlist) {
  final ids = <String>[];
  final seen = <String>{};
  for (final songId in playlist.songIds) {
    final albumId = playlist.songAlbumIds[songId];
    final hasAlbum = albumId != null && albumId.isNotEmpty;
    final primary = hasAlbum ? 'a:$albumId' : 's:$songId';
    if (seen.add(primary)) {
      ids.add(hasAlbum ? '$primary|s:$songId' : primary);
      if (ids.length >= 4) break;
    }
  }
  return ids;
}

Widget buildLibraryPlaylistWidget({
  required PlaylistModel playlist,
  required LibraryState state,
  required PlaylistService playlistService,
  required bool isGridView,
  required VoidCallback onTap,
  required VoidCallback onLongPress,
  bool isLikedSongs = false,
  bool isSelectionMode = false,
  bool isSelected = false,
  bool? isPinnedOverride,
}) {
  final key = ValueKey('playlist-${playlist.id}');
  final sourceId = PlaybackManager.playlistSource(
    playlistService.getServerPlaylistId(playlist.id) ?? playlist.id,
  );
  final albumIds = playlistArtworkIds(playlist);
  final isImported = !isLikedSongs && playlistService.isRecentlyImported(playlist.id);
  final hasDownloads = state.hasPlaylistDownloads(playlist.id);
  final isOfflineCopy = !isLikedSongs && state.isOfflineCopyPlaylist(playlist.id);
  final isPinned = isPinnedOverride ?? state.isPlaylistPinned(playlist.id);

  return isGridView
      ? PlaylistCard(
          key: key,
          playlist: playlist,
          sourceId: sourceId,
          onTap: onTap,
          onLongPress: onLongPress,
          albumIds: albumIds,
          isLikedSongs: isLikedSongs,
          isImportedFromServer: isImported,
          hasDownloadedSongs: hasDownloads,
          isOfflineCopy: isOfflineCopy,
          isPinned: isPinned,
          isSelectionMode: isSelectionMode,
          isSelected: isSelected,
        )
      : PlaylistListItem(
          key: key,
          playlist: playlist,
          sourceId: sourceId,
          onTap: onTap,
          onLongPress: onLongPress,
          albumIds: albumIds,
          isLikedSongs: isLikedSongs,
          isImportedFromServer: isImported,
          hasDownloadedSongs: hasDownloads,
          isOfflineCopy: isOfflineCopy,
          isPinned: isPinned,
          isSelectionMode: isSelectionMode,
          isSelected: isSelected,
        );
}

class PlaylistsSection extends StatelessWidget {
  final LibraryState state;
  final PlaylistService playlistService;
  final bool isGridView;
  final VoidCallback onCreatePlaylist;
  final VoidCallback onShowServerPlaylists;
  final Function(PlaylistModel) onPlaylistTap;
  final Function(PlaylistModel) onPlaylistLongPress;
  final bool isSelectionMode;
  final Set<String> selectedPlaylistIds;

  const PlaylistsSection({
    super.key,
    required this.state,
    required this.playlistService,
    required this.isGridView,
    required this.onCreatePlaylist,
    required this.onShowServerPlaylists,
    required this.onPlaylistTap,
    required this.onPlaylistLongPress,
    this.isSelectionMode = false,
    this.selectedPlaylistIds = const {},
  });

  Widget _tile(PlaylistModel p, {bool isLiked = false}) =>
      buildLibraryPlaylistWidget(
        playlist: p,
        state: state,
        playlistService: playlistService,
        isGridView: isGridView,
        onTap: () => onPlaylistTap(p),
        onLongPress: () => onPlaylistLongPress(p),
        isLikedSongs: isLiked,
        isSelectionMode: isSelectionMode,
        isSelected: selectedPlaylistIds.contains(p.id),
      );

  @override
  Widget build(BuildContext context) {
    final liked = playlistService.getPlaylist(PlaylistService.likedSongsId);
    final hasLiked = liked != null && liked.songIds.isNotEmpty;
    final regular = playlistService.playlists
        .where((p) => p.id != PlaylistService.likedSongsId)
        .toList()
      ..sort((a, b) {
        final aPin = state.isPlaylistPinned(a.id);
        final bPin = state.isPlaylistPinned(b.id);
        return aPin == bPin ? 0 : (aPin ? -1 : 1);
      });
    final hasServer = playlistService.hasVisibleServerPlaylists;
    final serverCount = playlistService.visibleServerPlaylists.length;
    final isEmpty = !isSelectionMode && regular.isEmpty && liked == null;

    final children = <Widget>[
      if (!isSelectionMode && (!isGridView || isEmpty || !isExpandedWidth(context)))
        isGridView
            ? CreatePlaylistCard(onTap: onCreatePlaylist)
            : CreatePlaylistListItem(onTap: onCreatePlaylist),
      if (!isSelectionMode && hasServer)
        isGridView
            ? ImportFromServerCard(
                serverPlaylistCount: serverCount,
                onTap: onShowServerPlaylists,
              )
            : ImportFromServerListItem(
                serverPlaylistCount: serverCount,
                onTap: onShowServerPlaylists,
              ),
      if (hasLiked) _tile(liked, isLiked: true),
      for (final p in regular) _tile(p),
    ];

    if (isGridView) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: responsiveCardGridDelegate(),
          children: children,
        ),
      );
    }
    if (isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(children: children),
      );
    }
    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: children.length,
      itemBuilder: (_, i) => children[i],
    );
  }
}
