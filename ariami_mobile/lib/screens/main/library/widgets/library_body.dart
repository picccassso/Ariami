import 'package:ariami_core/models/library_curation.dart';
import 'package:flutter/material.dart';
import '../../../../models/api_models.dart';
import '../../../../models/song.dart';
import '../../../../services/curation/library_curation_service.dart';
import '../../../../services/playlist_service.dart';
import '../../../../widgets/common/bottom_chrome_metrics.dart';
import '../../../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../../../widgets/library/collapsible_section.dart';
import '../../../curation/curate_library_screen.dart';
import '../../../playlist/widgets/error_state.dart';
import '../../../settings/stats/wrapped/wrapped_entry_banner.dart';
import '../library_state.dart';
import 'albums_section.dart';
import 'empty_state.dart';
import 'genre_filter_bar.dart';
import 'mixed_section.dart';
import 'playlists_section.dart';
import 'section_header.dart';
import 'songs_section.dart';

class LibraryBody extends StatelessWidget {
  final LibraryState state;
  final bool isOffline;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;
  final VoidCallback onToggleAlbumsExpanded;
  final VoidCallback onToggleSongsExpanded;
  final PlaylistService playlistService;
  final bool isGridView;
  final VoidCallback onCreatePlaylist;
  final VoidCallback onShowServerPlaylists;
  final void Function(PlaylistModel) onPlaylistTap;
  final void Function(PlaylistModel) onPlaylistLongPress;
  final void Function(AlbumModel) onAlbumTap;
  final void Function(AlbumModel) onAlbumLongPress;
  final void Function(SongModel) onSongTap;
  final void Function(SongModel) onSongLongPress;
  final void Function(Song) onOfflineSongTap;
  final void Function(Song) onOfflineSongLongPress;
  final bool isSelectionMode;
  final bool isBatchBarVisible;
  final Set<String> selectedPlaylistIds;
  final Set<String> selectedAlbumIds;
  final Set<String> selectedSongIds;
  final ScrollController scrollController;
  final ValueChanged<String?>? onGenreFilterChanged;

  const LibraryBody({
    super.key,
    required this.state,
    required this.isOffline,
    required this.scrollController,
    this.onGenreFilterChanged,
    required this.onRefresh,
    required this.onRetry,
    required this.onToggleAlbumsExpanded,
    required this.onToggleSongsExpanded,
    required this.playlistService,
    required this.isGridView,
    required this.onCreatePlaylist,
    required this.onShowServerPlaylists,
    required this.onPlaylistTap,
    required this.onPlaylistLongPress,
    required this.onAlbumTap,
    required this.onAlbumLongPress,
    required this.onSongTap,
    required this.onSongLongPress,
    required this.onOfflineSongTap,
    required this.onOfflineSongLongPress,
    this.isSelectionMode = false,
    this.isBatchBarVisible = false,
    this.selectedPlaylistIds = const {},
    this.selectedAlbumIds = const {},
    this.selectedSongIds = const {},
  });

  @override
  Widget build(BuildContext context) {
    final isEmpty = state.isLibraryEmpty && playlistService.playlists.isEmpty;
    if (isEmpty && state.isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              'Loading your library…',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ),
      );
    }
    if (isEmpty && state.errorMessage != null) {
      return ErrorState(
        message: state.errorMessage!,
        onRetry: onRetry,
        roomy: true,
      );
    }
    if (isEmpty &&
        !isOffline &&
        LibraryCurationService().curation.mode == LibraryCurationMode.curated) {
      return _buildCuratedEmptyState(context);
    }

    return MiniPlayerScrollPaddingBuilder(
      builder: (context, bottomPadding) {
        final effectiveBottom = bottomPadding +
            (isBatchBarVisible ? kBatchDownloadBarScrollInset : 0);
        return RefreshIndicator(
          onRefresh: onRefresh,
          child: CustomScrollView(
            controller: scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (state.isRefreshing)
                const SliverToBoxAdapter(
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              if (state.syncWarningMessage != null)
                SliverToBoxAdapter(
                  child: _SyncWarningBanner(message: state.syncWarningMessage!),
                ),
              if (!isOffline && !state.isOfflineMode)
                const SliverToBoxAdapter(
                  child: WrappedEntryBanner(seasonalOnly: true),
                ),
              if (isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: bottomPadding),
                    child: LibraryEmptyState(
                      isOfflineMode: state.isOfflineMode || isOffline,
                    ),
                  ),
                )
              else ...[
                if (state.isMixedMode)
                  MixedSection(
                    state: state,
                    isOffline: isOffline,
                    playlistService: playlistService,
                    isGridView: isGridView,
                    onCreatePlaylist: onCreatePlaylist,
                    onShowServerPlaylists: onShowServerPlaylists,
                    onPlaylistTap: onPlaylistTap,
                    onPlaylistLongPress: onPlaylistLongPress,
                    onAlbumTap: onAlbumTap,
                    onAlbumLongPress: onAlbumLongPress,
                    isSelectionMode: isSelectionMode,
                    selectedPlaylistIds: selectedPlaylistIds,
                    selectedAlbumIds: selectedAlbumIds,
                    onGenreFilterChanged: onGenreFilterChanged,
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: CollapsibleSection(
                      title: 'Playlists',
                      initiallyExpanded: true,
                      persistenceKey: 'library_section_playlists',
                      child: PlaylistsSection(
                        state: state,
                        playlistService: playlistService,
                        isGridView: isGridView,
                        onCreatePlaylist: onCreatePlaylist,
                        onShowServerPlaylists: onShowServerPlaylists,
                        onPlaylistTap: onPlaylistTap,
                        onPlaylistLongPress: onPlaylistLongPress,
                        isSelectionMode: isSelectionMode,
                        selectedPlaylistIds: selectedPlaylistIds,
                      ),
                    ),
                  ),
                  SectionHeader(
                    title: 'Albums',
                    isExpanded: state.albumsExpanded,
                    onTap: onToggleAlbumsExpanded,
                  ),
                  if (state.albumsExpanded) ...[
                    SliverToBoxAdapter(
                      child: GenreFilterBar(
                        state: state,
                        onChanged: onGenreFilterChanged ?? (_) {},
                      ),
                    ),
                    AlbumsSection(
                      state: state,
                      isOffline: isOffline,
                      onAlbumTap: onAlbumTap,
                      onAlbumLongPress: onAlbumLongPress,
                      isSelectionMode: isSelectionMode,
                      selectedAlbumIds: selectedAlbumIds,
                    ),
                  ],
                ],
                SectionHeader(
                  title: 'Songs',
                  isExpanded: state.songsExpanded,
                  onTap: onToggleSongsExpanded,
                ),
                if (state.songsExpanded)
                  SongsSection(
                    state: state,
                    isOffline: isOffline,
                    onSongTap: onSongTap,
                    onSongLongPress: onSongLongPress,
                    onOfflineSongTap: onOfflineSongTap,
                    onOfflineSongLongPress: onOfflineSongLongPress,
                    isSelectionMode: isSelectionMode,
                    selectedSongIds: selectedSongIds,
                  ),
                SliverPadding(
                  padding: EdgeInsets.only(bottom: effectiveBottom),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildCuratedEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.tune_rounded, size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              'Your curated library is empty',
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Pick the artists, albums, server playlists, or songs you want '
              'in your library, or switch to Include Everything.',
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: () => CurateLibraryScreen.open(context),
                  icon: const Icon(Icons.tune_rounded),
                  label: const Text('Curate My Library…'),
                ),
                OutlinedButton(
                  onPressed: () =>
                      LibraryCurationService().completeOnboardingFull(),
                  child: const Text('Include Everything'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SyncWarningBanner extends StatelessWidget {
  const _SyncWarningBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.amber.withValues(alpha: 0.12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.sync_problem_rounded,
                size: 18,
                color: Colors.amber.shade700,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: Colors.amber.shade100, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      );
}
