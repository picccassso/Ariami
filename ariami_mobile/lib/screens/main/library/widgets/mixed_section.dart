import 'package:flutter/material.dart';
import '../../../../models/api_models.dart';
import '../../../../services/playlist_service.dart';
import '../../../../utils/responsive.dart';
import '../library_state.dart';
import 'albums_section.dart';
import 'genre_filter_bar.dart';
import 'playlists_section.dart';
import 'section_header.dart';

typedef _MixedItem = ({
  PlaylistModel? playlist,
  AlbumModel? album,
  DateTime sortAt,
  bool isPinned,
});

class MixedSection extends StatefulWidget {
  final LibraryState state;
  final bool isOffline;
  final PlaylistService playlistService;
  final bool isGridView;
  final VoidCallback onCreatePlaylist;
  final VoidCallback onShowServerPlaylists;
  final void Function(PlaylistModel) onPlaylistTap;
  final void Function(PlaylistModel) onPlaylistLongPress;
  final void Function(AlbumModel) onAlbumTap;
  final void Function(AlbumModel) onAlbumLongPress;
  final bool isSelectionMode;
  final Set<String> selectedPlaylistIds;
  final Set<String> selectedAlbumIds;
  final ValueChanged<String?>? onGenreFilterChanged;

  const MixedSection({
    super.key,
    required this.state,
    required this.isOffline,
    required this.playlistService,
    required this.isGridView,
    required this.onCreatePlaylist,
    required this.onShowServerPlaylists,
    required this.onPlaylistTap,
    required this.onPlaylistLongPress,
    required this.onAlbumTap,
    required this.onAlbumLongPress,
    this.isSelectionMode = false,
    this.selectedPlaylistIds = const {},
    this.selectedAlbumIds = const {},
    this.onGenreFilterChanged,
  });

  @override
  State<MixedSection> createState() => _MixedSectionState();
}

class _MixedSectionState extends State<MixedSection> {
  bool _isExpanded = true;

  List<_MixedItem> _buildItems() => [
        for (final p in widget.playlistService.playlists)
          (
            playlist: p,
            album: null,
            sortAt: widget.state.lastPlayedForPlaylist(p.id) ?? p.modifiedAt,
            isPinned: widget.state.isPlaylistPinned(p.id),
          ),
        for (final a in widget.state.albumsToShow)
          (
            playlist: null,
            album: a,
            sortAt: widget.state.lastPlayedForAlbum(a.id) ??
                a.modifiedAt ??
                a.createdAt ??
                DateTime(1970),
            isPinned: widget.state.isAlbumPinned(a.id),
          ),
      ]..sort((a, b) => a.isPinned != b.isPinned
          ? (a.isPinned ? -1 : 1)
          : b.sortAt.compareTo(a.sortAt));

  Widget _buildItem(_MixedItem item) {
    if (item.playlist case final p?) {
      return buildLibraryPlaylistWidget(
        playlist: p,
        state: widget.state,
        playlistService: widget.playlistService,
        isGridView: widget.isGridView,
        onTap: () => widget.onPlaylistTap(p),
        onLongPress: () => widget.onPlaylistLongPress(p),
        isLikedSongs: p.id == PlaylistService.likedSongsId,
        isSelectionMode: widget.isSelectionMode,
        isSelected: widget.selectedPlaylistIds.contains(p.id),
        isPinnedOverride: item.isPinned,
      );
    }
    return buildLibraryAlbumWidget(
      album: item.album!,
      state: widget.state,
      isOffline: widget.isOffline,
      isGridView: widget.isGridView,
      onAlbumTap: widget.onAlbumTap,
      onAlbumLongPress: widget.onAlbumLongPress,
      isSelectionMode: widget.isSelectionMode,
      selectedAlbumIds: widget.selectedAlbumIds,
      isPinnedOverride: item.isPinned,
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildItems();
    if (items.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());

    final delegate = SliverChildBuilderDelegate(
      (_, i) => _buildItem(items[i]),
      childCount: items.length,
    );

    return SliverMainAxisGroup(
      slivers: [
        SectionHeader(
          title: 'Library',
          isExpanded: _isExpanded,
          onTap: () => setState(() => _isExpanded = !_isExpanded),
        ),
        if (_isExpanded) ...[
          SliverToBoxAdapter(
            child: GenreFilterBar(
              state: widget.state,
              onChanged: widget.onGenreFilterChanged ?? (_) {},
            ),
          ),
          if (widget.isGridView)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid(
                gridDelegate: responsiveCardGridDelegate(),
                delegate: delegate,
              ),
            )
          else
            SliverList(delegate: delegate),
        ],
      ],
    );
  }
}
