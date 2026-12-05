import 'package:flutter/material.dart';
import '../../../../models/api_models.dart';
import '../../../../utils/responsive.dart';
import '../../../../widgets/library/album_grid_item.dart';
import '../../../../widgets/library/album_list_item.dart';
import '../../../../widgets/library/genre_label.dart';
import '../library_state.dart';

Widget buildLibraryAlbumWidget({
  required AlbumModel album,
  required LibraryState state,
  required bool isOffline,
  required bool isGridView,
  required Function(AlbumModel) onAlbumTap,
  required Function(AlbumModel) onAlbumLongPress,
  required bool isSelectionMode,
  required Set<String> selectedAlbumIds,
  bool? isPinnedOverride,
}) {
  final hasDownloads = state.hasAlbumDownloads(album.id);
  final isOfflineCopy = state.isOfflineCopyAlbum(album.id);
  final isAvailable = !isOffline || hasDownloads;
  final key = ValueKey('album-${album.id}');
  final genre = genreSummary(state.albumGenres(album.id));
  final isPinned = isPinnedOverride ?? state.isAlbumPinned(album.id);
  final isSelected = selectedAlbumIds.contains(album.id);

  return isGridView
      ? AlbumGridItem(
          key: key,
          album: album,
          onTap: isAvailable ? () => onAlbumTap(album) : null,
          onLongPress: () => onAlbumLongPress(album),
          isAvailable: isAvailable,
          hasDownloadedSongs: hasDownloads,
          isOfflineCopy: isOfflineCopy,
          isPinned: isPinned,
          isSelectionMode: isSelectionMode,
          isSelected: isSelected,
          genre: genre,
        )
      : AlbumListItem(
          key: key,
          album: album,
          onTap: isAvailable ? () => onAlbumTap(album) : null,
          onLongPress: () => onAlbumLongPress(album),
          isAvailable: isAvailable,
          hasDownloadedSongs: hasDownloads,
          isOfflineCopy: isOfflineCopy,
          isPinned: isPinned,
          isSelectionMode: isSelectionMode,
          isSelected: isSelected,
          genre: genre,
        );
}

class AlbumsSection extends StatelessWidget {
  final LibraryState state;
  final bool isOffline;
  final Function(AlbumModel) onAlbumTap;
  final Function(AlbumModel) onAlbumLongPress;
  final bool isSelectionMode;
  final Set<String> selectedAlbumIds;

  const AlbumsSection({
    super.key,
    required this.state,
    required this.isOffline,
    required this.onAlbumTap,
    required this.onAlbumLongPress,
    this.isSelectionMode = false,
    this.selectedAlbumIds = const {},
  });

  @override
  Widget build(BuildContext context) {
    final albums = List<AlbumModel>.of(state.albumsToShow)
      ..sort((a, b) {
        final aPin = state.isAlbumPinned(a.id);
        final bPin = state.isAlbumPinned(b.id);
        return aPin == bPin ? 0 : (aPin ? -1 : 1);
      });

    if (albums.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            state.showDownloadedOnly
                ? 'No albums with downloaded songs'
                : 'No albums found',
            style: const TextStyle(color: Colors.grey),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final delegate = SliverChildBuilderDelegate(
      (_, i) => buildLibraryAlbumWidget(
        album: albums[i],
        state: state,
        isOffline: isOffline,
        isGridView: state.isGridView,
        onAlbumTap: onAlbumTap,
        onAlbumLongPress: onAlbumLongPress,
        isSelectionMode: isSelectionMode,
        selectedAlbumIds: selectedAlbumIds,
      ),
      childCount: albums.length,
    );

    return state.isGridView
        ? SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverGrid(
              gridDelegate: responsiveCardGridDelegate(),
              delegate: delegate,
            ),
          )
        : SliverList(delegate: delegate);
  }
}
