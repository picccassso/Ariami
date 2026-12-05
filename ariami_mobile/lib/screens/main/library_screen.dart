import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/api_models.dart';
import '../../models/song.dart';
import '../../services/ariami_connect_controller.dart';
import '../../services/curation/library_curation_service.dart';
import '../../services/offline/offline_manual_reconnect.dart';
import '../../services/playback_manager.dart';
import '../../services/quality/quality_settings_service.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../utils/song_from_model.dart';
import '../../widgets/common/bottom_chrome_metrics.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/common/queue_action_confirmation.dart';
import '../curation/curate_library_screen.dart';
import '../playlist/add_to_playlist_screen.dart';
import '../playlist/create_playlist_screen.dart';
import '../playlist/server_playlist_detail_screen.dart';
import 'library/library.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _controller = LibraryController();
  final _playback = PlaybackManager();
  final _quality = QualitySettingsService();
  final _scrollController = ScrollController();

  double _savedScrollOffset = 0;
  String? _promptedOnboardingUserId;
  bool _onboardingSheetOpen = false;

  @override
  void initState() {
    super.initState();
    _controller
      ..initialize()
      ..addListener(_onControllerChanged);
    LibraryCurationService().addListener(_maybeShowCurationOnboarding);
    _scrollController.addListener(_trackScrollOffset);
    _maybeShowCurationOnboarding();
  }

  void _trackScrollOffset() {
    if (_scrollController.hasClients) _savedScrollOffset = _scrollController.offset;
  }

  @override
  void dispose() {
    if (_controller.isSelectionModeActive) _controller.exitSelectionMode();
    _scrollController
      ..removeListener(_trackScrollOffset)
      ..dispose();
    _controller.removeListener(_onControllerChanged);
    LibraryCurationService().removeListener(_maybeShowCurationOnboarding);
    super.dispose();
  }

  void _maybeShowCurationOnboarding() {
    if (!mounted || _onboardingSheetOpen) return;
    final curation = LibraryCurationService();
    if (!curation.needsOnboarding || !_controller.hasRawCatalog || !_controller.connectionService.isConnected) {
      return;
    }
    final userId = curation.curation.userId;
    if (_promptedOnboardingUserId == userId) return;
    _promptedOnboardingUserId = userId;
    _onboardingSheetOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (mounted) await showMobileCurationOnboardingSheet(context);
      } finally {
        _onboardingSheetOpen = false;
      }
    });
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _maybeShowCurationOnboarding();
    final restoreScroll = _controller.consumeScrollRestorePending();
    setState(() {});
    if (restoreScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        _scrollController.jumpTo(
          _savedScrollOffset.clamp(0, _scrollController.position.maxScrollExtent),
        );
      });
    }
  }

  void _openPlaylist(PlaylistModel p) => Navigator.of(context).pushNamed('/playlist', arguments: p.id);
  void _openAlbum(AlbumModel a) => Navigator.of(context).pushNamed('/album', arguments: a);

  Future<void> _createNewPlaylist() async {
    final playlist = await CreatePlaylistScreen.show(context);
    if (playlist != null && mounted) _openPlaylist(playlist);
  }

  void _hapticToggle(VoidCallback toggle, {bool enter = false}) {
    HapticFeedback.lightImpact();
    if (enter) _controller.enterSelectionMode();
    toggle();
  }

  void Function(T) _selectOr<T>(
    bool sel,
    void Function(T) normal,
    void Function(String) toggle,
    String Function(T) idOf,
  ) =>
      sel ? (v) => _hapticToggle(() => toggle(idOf(v))) : normal;

  void _showAlbumContextMenu(AlbumModel album) => showAlbumContextMenu(
        context: context,
        album: album,
        connectionService: _controller.connectionService,
        isFullyDownloaded: _controller.state.isAlbumFullyDownloaded(album.id),
        isPinned: _controller.state.isAlbumPinned(album.id),
        onPlay: () => _openAlbum(album),
        onAddToQueue: () => _addAlbumToQueue(album),
        onDownload: () => _downloadAlbum(album),
        onTogglePin: () => _controller.togglePinAlbum(album.id),
        onSelectMultiple: () => _hapticToggle(
          () => _controller.toggleAlbumSelection(album.id),
          enter: true,
        ),
      );

  void _showPlaylistContextMenu(PlaylistModel playlist) {
    final libraryIds = {for (final s in _controller.state.songs) s.id};
    final matched = playlist.songIds
        .where((id) =>
            _controller.state.isSongDownloaded(id) ||
            libraryIds.isEmpty ||
            libraryIds.contains(id))
        .toList();
    showPlaylistContextMenu(
      context: context,
      playlist: playlist,
      isFullyDownloaded: matched.isNotEmpty && matched.every(_controller.state.isSongDownloaded),
      isPinned: _controller.state.isPlaylistPinned(playlist.id),
      onPlay: () => _openPlaylist(playlist),
      onAddToQueue: () => _addPlaylistToQueue(playlist),
      onDownload: () => _downloadPlaylist(playlist),
      onTogglePin: () => _controller.togglePinPlaylist(playlist.id),
      onSelectMultiple: () => _hapticToggle(
        () => _controller.togglePlaylistSelection(playlist.id),
        enter: true,
      ),
    );
  }

  void _showServerPlaylistsSheet() => showServerPlaylistsSheet(
        context: context,
        playlistService: _controller.playlistService,
        onOpenPlaylist: (sp) {
          Navigator.pop(context);
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => ServerPlaylistDetailScreen(playlistId: sp.id)),
          );
        },
        onImportPlaylist: (sp) => _runImport(
          () => _controller.playlistService.importServerPlaylist(sp, allSongs: _controller.state.songs),
        ),
        onImportAll: () => _runImport(
          () => _controller.playlistService.importAllServerPlaylists(
            _controller.playlistService.visibleServerPlaylists,
            allSongs: _controller.state.songs,
          ),
        ),
      );

  Future<void> _runImport(Future<void> Function() action) async {
    Navigator.pop(context);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    try {
      await action();
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    } catch (_) {
      if (mounted) Navigator.pop(context);
    }
  }

  void _enqueueWithToast(List<Song> songs, {String message = 'Added to end of queue'}) {
    final firstIndex = _playback.addAllToQueue(songs);
    if (mounted) {
      showQueueAdditionToast(context, message: message, firstIndex: firstIndex, count: songs.length);
    }
  }

  Future<void> _addAlbumToQueue(AlbumModel album) async {
    try {
      _enqueueWithToast([
        for (final t in _controller.albumSongsFor(album.id)) songFromModel(t, album: album.title),
      ]);
    } catch (_) {}
  }

  Future<void> _addPlaylistToQueue(PlaylistModel playlist) async {
    if (_controller.connectionService.apiClient == null) return;
    try {
      final songsById = {for (final s in _controller.state.songs) s.id: s};
      _enqueueWithToast([
        for (final id in playlist.songIds)
          songFromModel(
            songsById[id] ?? SongModel(id: id, title: 'Unknown', artist: 'Unknown', duration: 0),
          ),
      ]);
    } catch (_) {}
  }

  void _showBatchActionsSheet() {
    final count = _controller.resolveSelectedSongs().length;
    showAriamiSheet<void>(
      context: context,
      header: AriamiSheetHeader(
        title: '${_controller.totalSelectedCount} selected',
        subtitle: '$count song${count == 1 ? '' : 's'}',
        leading: const Icon(Icons.library_music_rounded, size: 28),
      ),
      items: [
        ListTile(
          leading: const Icon(Icons.queue_music),
          title: const Text('Add to End of Queue'),
          onTap: () {
            Navigator.pop(context);
            _addSelectionToQueue();
          },
        ),
        ListTile(
          leading: const Icon(Icons.playlist_add),
          title: const Text('Add to Playlist'),
          onTap: () {
            Navigator.pop(context);
            unawaited(_addSelectionToPlaylist());
          },
        ),
      ],
    );
  }

  void _addSelectionToQueue() {
    final songs = [for (final s in _controller.resolveSelectedSongs()) songFromModel(s)];
    if (songs.isEmpty) {
      showQueueActionConfirmation(context, message: 'Nothing to add to queue');
      return;
    }
    _controller.exitSelectionMode();
    _enqueueWithToast(
      songs,
      message: 'Added ${songs.length} song${songs.length == 1 ? '' : 's'} to end of queue',
    );
  }

  Future<void> _addSelectionToPlaylist() async {
    final songs = _controller.resolveSelectedSongs();
    if (songs.isEmpty) {
      showQueueActionConfirmation(context, message: 'Nothing to add');
      return;
    }
    await AddToPlaylistScreen.showForSongs(context, songs);
    if (mounted) _controller.exitSelectionMode();
  }

  Future<void> _downloadAlbum(AlbumModel album) async {
    try {
      await _controller.downloadManager.downloadAlbum(
        songs: _controller.albumSongsFor(album.id)
            .map((t) => {
                  'id': t.id,
                  'title': t.title,
                  'artist': t.artist,
                  'genre': t.genre,
                  'albumId': album.id,
                  'albumName': album.title,
                  'albumArtist': album.artist,
                  'albumArt': album.coverArt ?? '',
                  'duration': t.duration,
                  'trackNumber': t.trackNumber,
                  'fileSize': 0,
                })
            .toList(),
        albumId: album.id,
        albumName: album.title,
        albumArtist: album.artist,
        downloadQuality: _quality.getDownloadQuality(),
        downloadOriginal: _quality.getDownloadOriginal(),
      );
    } catch (_) {}
  }

  Future<void> _downloadPlaylist(PlaylistModel playlist) async {
    final apiClient = _controller.connectionService.apiClient;
    if (apiClient == null) return;
    try {
      final quality = _quality.getDownloadQuality();
      final original = _quality.getDownloadOriginal();
      final songsById = {for (final s in _controller.state.songs) s.id: s};
      final albumsById = {for (final a in _controller.state.albums) a.id: a};

      for (final songId in playlist.songIds) {
        final song = songsById[songId] ??
            SongModel(
              id: songId,
              title: playlist.songTitles[songId] ?? 'Unknown',
              artist: playlist.songArtists[songId] ?? 'Unknown',
              duration: playlist.songDurations[songId] ?? 0,
            );
        final albumId = playlist.songAlbumIds[songId];
        final album = albumId != null ? albumsById[albumId] : null;
        await _controller.downloadManager.downloadSong(
          songId: song.id,
          title: song.title,
          artist: song.artist,
          genre: song.genre,
          albumId: albumId,
          albumName: album?.title,
          albumArtist: album?.artist,
          albumArt: albumId != null ? '${apiClient.baseUrl}/artwork/$albumId' : '',
          downloadQuality: quality,
          downloadOriginal: original,
          duration: song.duration,
          trackNumber: song.trackNumber,
          totalBytes: 0,
        );
      }
    } catch (_) {}
  }

  Future<void> _handleLibraryRefresh() async {
    final connectRefresh = AriamiConnectController().refresh();
    final outcome = await _controller.refreshLibrary();
    await connectRefresh;
    if (mounted && outcome == LibraryRefreshOutcome.navigateToWelcomeScreen) {
      Navigator.pushNamedAndRemoveUntil(context, '/welcome', (_) => false);
    }
  }

  Widget _badge(String tooltip, VoidCallback onTap, Color bg, Color border, Widget child) => Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.tileRadius),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(AppTheme.tileRadius),
              border: Border.all(color: border),
            ),
            child: child,
          ),
        ),
      );

  PreferredSizeWidget _buildAppBar(BuildContext context, bool isOffline, bool isTablet) {
    final scheme = Theme.of(context).colorScheme;
    if (_controller.isSelectionModeActive) {
      return AppBar(
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: _controller.exitSelectionMode,
          tooltip: 'Cancel Selection',
        ),
        title: Text('${_controller.totalSelectedCount} selected', style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(icon: const Icon(Icons.select_all_rounded), onPressed: _controller.selectAllVisible, tooltip: 'Select All'),
          IconButton(icon: const Icon(Icons.deselect_rounded), onPressed: _controller.clearSelection, tooltip: 'Deselect All'),
        ],
      );
    }

    return AppBar(
      automaticallyImplyLeading: false,
      centerTitle: !isTablet,
      titleTextStyle: AppTheme.display(isTablet ? 28 : 36, color: context.colors.textPrimary),
      toolbarHeight: isTablet ? 56 : 68,
      title: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Library'),
            if (isOffline) ...[
              const SizedBox(width: 8),
              _badge(
                'Tap to reconnect',
                _handleLibraryRefresh,
                scheme.onSurface.withValues(alpha: 0.08),
                scheme.onSurface.withValues(alpha: 0.16),
                Text(
                  'Offline',
                  style: TextStyle(fontFamily: AppTheme.bodyFamily, fontSize: 10, color: scheme.onSurface, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            if (_controller.state.showDownloadedOnly) ...[
              const SizedBox(width: 8),
              _badge(
                'Show all items',
                _controller.toggleShowDownloadedOnly,
                scheme.primaryContainer,
                scheme.primary.withValues(alpha: 0.24),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Downloaded',
                      style: TextStyle(fontFamily: AppTheme.bodyFamily, fontSize: 11, fontWeight: FontWeight.w600, color: scheme.onPrimaryContainer),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.close_rounded, size: 14, color: scheme.onPrimaryContainer),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (isTablet)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: TextButton.icon(
              key: const ValueKey('tablet-new-playlist-button'),
              onPressed: _createNewPlaylist,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New playlist'),
              style: TextButton.styleFrom(
                foregroundColor: context.colors.textPrimary,
                backgroundColor: context.colors.surfaceHigh,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                shape: const StadiumBorder(),
                textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        IconButton(
          icon: _controller.state.showDownloadedOnly
              ? Badge(backgroundColor: scheme.primary, smallSize: 8, child: const Icon(Icons.more_vert_rounded))
              : const Icon(Icons.more_vert_rounded),
          tooltip: 'Library Options',
          onPressed: () => showLibraryOptionsSheet(
            context: context,
            controller: _controller,
            isOffline: isOffline,
            onRefresh: _handleLibraryRefresh,
          ),
        ),
      ],
    );
  }

  Widget _buildBatchBar(BuildContext context, double bottomPadding) {
    final scheme = Theme.of(context).colorScheme;
    final isVisible = _controller.isSelectionModeActive && _controller.totalSelectedCount > 0;
    final summary = _controller.batchDownloadSummary;
    final canDownload = _controller.hasBatchItemsToDownload;
    final subtitle = summary.allSaved
        ? 'Already downloaded'
        : summary.hasPartialSkip
            ? '${summary.containerCount} items · ${summary.toDownloadCount} to download'
            : '${summary.containerCount} items selected';

    return AnimatedPositioned(
      duration: const Duration(milliseconds: 300),
      curve: isVisible ? Curves.easeOutBack : Curves.easeInOut,
      left: 16,
      right: 16,
      bottom: isVisible ? bottomPadding + kBatchDownloadBarBottomGap : -150,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: isVisible ? 1 : 0,
        child: IgnorePointer(
          ignoring: !isVisible,
          child: Container(
            decoration: BoxDecoration(
              color: context.colors.popover,
              borderRadius: BorderRadius.circular(AppTheme.panelRadius),
              border: Border.all(color: context.colors.border),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 12, offset: const Offset(0, 4))],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Batch Actions', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.bold, fontSize: 14)),
                      const SizedBox(height: 2),
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.7), fontSize: 12)),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _showBatchActionsSheet,
                  icon: const Icon(Icons.more_horiz_rounded),
                  tooltip: 'More Actions',
                  color: scheme.onSurface,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  onPressed: canDownload ? () => unawaited(_controller.downloadSelectedItems()) : null,
                  icon: Icon(canDownload ? Icons.download_rounded : Icons.download_done, color: canDownload ? null : Colors.green),
                  label: Text(canDownload ? 'Download' : 'Downloaded', style: const TextStyle(fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: canDownload ? scheme.primary : scheme.surfaceContainerHighest,
                    foregroundColor: canDownload ? scheme.onPrimary : scheme.onSurface.withValues(alpha: 0.6),
                    disabledBackgroundColor: scheme.surfaceContainerHighest,
                    disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.tileRadius)),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOffline = _controller.offlineService.isOffline;
    final selecting = _controller.isSelectionModeActive;

    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && selecting) _controller.exitSelectionMode();
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: _buildAppBar(context, isOffline, isExpandedWidth(context)),
        body: Stack(
          children: [
            AnimatedBuilder(
              animation: _controller,
              builder: (_, __) {
                final sel = _controller.isSelectionModeActive;
                return LibraryBody(
                  state: _controller.state,
                  isOffline: isOffline,
                  scrollController: _scrollController,
                  onRefresh: _handleLibraryRefresh,
                  onRetry: () => unawaited(_handleLibraryRefresh()),
                  onToggleAlbumsExpanded: _controller.toggleAlbumsExpanded,
                  onToggleSongsExpanded: _controller.toggleSongsExpanded,
                  onGenreFilterChanged: _controller.setGenreFilter,
                  playlistService: _controller.playlistService,
                  isGridView: _controller.state.isGridView,
                  onCreatePlaylist: _createNewPlaylist,
                  onShowServerPlaylists: _showServerPlaylistsSheet,
                  onPlaylistTap: _selectOr(sel, _openPlaylist, _controller.togglePlaylistSelection, (p) => p.id),
                  onPlaylistLongPress: _selectOr(sel, _showPlaylistContextMenu, _controller.togglePlaylistSelection, (p) => p.id),
                  onAlbumTap: _selectOr(sel, _openAlbum, _controller.toggleAlbumSelection, (a) => a.id),
                  onAlbumLongPress: _selectOr(sel, _showAlbumContextMenu, _controller.toggleAlbumSelection, (a) => a.id),
                  onSongTap: _selectOr(sel, (s) => unawaited(_playback.playSong(songFromModel(s))), _controller.toggleSongSelection, (s) => s.id),
                  onSongLongPress: (s) => _hapticToggle(() => _controller.toggleSongSelection(s.id), enter: !sel),
                  onOfflineSongTap: _selectOr(sel, (s) => unawaited(_playback.playSong(s)), _controller.toggleSongSelection, (s) => s.id),
                  onOfflineSongLongPress: (s) => _hapticToggle(() => _controller.toggleSongSelection(s.id), enter: !sel),
                  isSelectionMode: sel,
                  isBatchBarVisible: sel && _controller.totalSelectedCount > 0,
                  selectedPlaylistIds: _controller.selectedPlaylistIds,
                  selectedAlbumIds: _controller.selectedAlbumIds,
                  selectedSongIds: _controller.selectedSongIds,
                );
              },
            ),
            MiniPlayerScrollPaddingBuilder(
              builder: (ctx, bottomPadding) => AnimatedBuilder(
                animation: _controller,
                builder: (_, __) => _buildBatchBar(ctx, bottomPadding),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
