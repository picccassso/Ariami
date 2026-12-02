import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/api_models.dart';
import '../../models/song.dart';
import '../../services/ariami_connect_controller.dart';
import '../../services/curation/library_curation_service.dart';
import '../../services/offline/offline_manual_reconnect.dart';
import '../curation/curate_library_screen.dart';
import '../../services/playback_manager.dart';
import '../../services/quality/quality_settings_service.dart';
import '../../widgets/common/bottom_chrome_metrics.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/common/queue_action_confirmation.dart';
import '../playlist/add_to_playlist_screen.dart';
import '../playlist/create_playlist_screen.dart';
import '../playlist/server_playlist_detail_screen.dart';
import 'library/library.dart';
import '../../utils/song_from_model.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final LibraryController _controller;
  final PlaybackManager _playbackManager = PlaybackManager();
  final QualitySettingsService _qualityService = QualitySettingsService();
  final ScrollController _scrollController = ScrollController();
  double _savedScrollOffset = 0;
  String? _promptedOnboardingUserId;
  bool _onboardingSheetOpen = false;

  @override
  void initState() {
    super.initState();
    _controller = LibraryController();
    _controller.initialize();
    _controller.addListener(_onControllerChanged);
    LibraryCurationService().addListener(_maybeShowCurationOnboarding);
    _scrollController.addListener(_trackScrollOffset);
    _maybeShowCurationOnboarding();
  }

  void _trackScrollOffset() {
    if (_scrollController.hasClients) {
      _savedScrollOffset = _scrollController.offset;
    }
  }

  @override
  void dispose() {
    if (_controller.isSelectionModeActive) {
      _controller.exitSelectionMode();
    }
    _scrollController.removeListener(_trackScrollOffset);
    _scrollController.dispose();
    _controller.removeListener(_onControllerChanged);
    LibraryCurationService().removeListener(_maybeShowCurationOnboarding);
    super.dispose();
  }

  void _maybeShowCurationOnboarding() {
    if (!mounted || _onboardingSheetOpen) return;
    final curationService = LibraryCurationService();
    if (!curationService.needsOnboarding || !_controller.hasRawCatalog) return;
    if (_controller.connectionService.isConnected == false) return;
    final userId = curationService.curation.userId;
    if (_promptedOnboardingUserId == userId) return;
    _promptedOnboardingUserId = userId;
    _onboardingSheetOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (mounted) {
          await showMobileCurationOnboardingSheet(context);
        }
      } finally {
        _onboardingSheetOpen = false;
      }
    });
  }

  void _onControllerChanged() {
    if (!mounted) return;
    _maybeShowCurationOnboarding();

    final shouldRestoreScroll = _controller.consumeScrollRestorePending();
    setState(() {});

    if (shouldRestoreScroll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final maxExtent = _scrollController.position.maxScrollExtent;
        _scrollController.jumpTo(_savedScrollOffset.clamp(0, maxExtent));
      });
    }
  }

  void _openPlaylist(PlaylistModel playlist) {
    Navigator.of(context).pushNamed('/playlist', arguments: playlist.id);
  }

  void _openAlbum(AlbumModel album) {
    Navigator.of(context).pushNamed('/album', arguments: album);
  }

  void _playSong(SongModel song) async {
    await _playbackManager.playSong(songFromModel(song));
  }

  void _playSongDirect(Song song) async {
    await _playbackManager.playSong(song);
  }

  Future<void> _createNewPlaylist() async {
    final playlist = await CreatePlaylistScreen.show(context);
    if (playlist != null && mounted) {
      Navigator.of(context).pushNamed('/playlist', arguments: playlist.id);
    }
  }

  void _showAlbumContextMenu(AlbumModel album) {
    showAlbumContextMenu(
      context: context,
      album: album,
      connectionService: _controller.connectionService,
      isFullyDownloaded: _controller.state.isAlbumFullyDownloaded(album.id),
      isPinned: _controller.state.isAlbumPinned(album.id),
      onPlay: () => _openAlbum(album),
      onAddToQueue: () => _addAlbumToQueue(album),
      onDownload: () => _downloadAlbum(album),
      onTogglePin: () => _controller.togglePinAlbum(album.id),
      onSelectMultiple: () {
        HapticFeedback.lightImpact();
        _controller.enterSelectionMode();
        _controller.toggleAlbumSelection(album.id);
      },
    );
  }

  void _showPlaylistContextMenu(PlaylistModel playlist) {
    // Ignore stale playlist entries with no matching library song — they can
    // never download, so they mustn't block the fully-downloaded state.
    final librarySongIds = {
      for (final song in _controller.state.songs) song.id
    };
    final matchedSongIds = playlist.songIds
        .where((id) =>
            _controller.state.isSongDownloaded(id) ||
            librarySongIds.isEmpty ||
            librarySongIds.contains(id))
        .toList();
    final isFullyDownloaded = matchedSongIds.isNotEmpty &&
        matchedSongIds.every(_controller.state.isSongDownloaded);

    showPlaylistContextMenu(
      context: context,
      playlist: playlist,
      isFullyDownloaded: isFullyDownloaded,
      isPinned: _controller.state.isPlaylistPinned(playlist.id),
      onPlay: () => _openPlaylist(playlist),
      onAddToQueue: () => _addPlaylistToQueue(playlist),
      onDownload: () => _downloadPlaylist(playlist),
      onTogglePin: () => _controller.togglePinPlaylist(playlist.id),
      onSelectMultiple: () {
        HapticFeedback.lightImpact();
        _controller.enterSelectionMode();
        _controller.togglePlaylistSelection(playlist.id);
      },
    );
  }

  void _showServerPlaylistsSheet() {
    showServerPlaylistsSheet(
      context: context,
      playlistService: _controller.playlistService,
      onOpenPlaylist: _openServerPlaylist,
      onImportPlaylist: _importServerPlaylist,
      onImportAll: () => _importAllServerPlaylists(
        _controller.playlistService.visibleServerPlaylists,
      ),
    );
  }

  void _openServerPlaylist(ServerPlaylist serverPlaylist) {
    Navigator.pop(context);
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ServerPlaylistDetailScreen(
          playlistId: serverPlaylist.id,
        ),
      ),
    );
  }

  Future<void> _importServerPlaylist(ServerPlaylist serverPlaylist) async {
    Navigator.pop(context);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      await _controller.playlistService.importServerPlaylist(
        serverPlaylist,
        allSongs: _controller.state.songs,
      );

      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
      }
    }
  }

  Future<void> _importAllServerPlaylists(
      List<ServerPlaylist> serverPlaylists) async {
    Navigator.pop(context);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      await _controller.playlistService.importAllServerPlaylists(
        serverPlaylists,
        allSongs: _controller.state.songs,
      );

      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
      }
    }
  }

  Future<void> _addAlbumToQueue(AlbumModel album) async {
    try {
      final albumSongs = _controller.albumSongsFor(album.id);
      final songs = <Song>[
        for (final track in albumSongs)
          songFromModel(track, album: album.title),
      ];
      final firstIndex = _playbackManager.addAllToQueue(songs);
      if (mounted) {
        showQueueAdditionToast(
          context,
          message: 'Added to end of queue',
          firstIndex: firstIndex,
          count: songs.length,
        );
      }
    } catch (e) {
      // Best-effort; the failure is not surfaced to the user.
    }
  }

  Future<void> _addPlaylistToQueue(PlaylistModel playlist) async {
    if (_controller.connectionService.apiClient == null) return;

    try {
      final songs = <Song>[];
      for (final songId in playlist.songIds) {
        final song = _controller.state.songs.firstWhere(
          (s) => s.id == songId,
          orElse: () => SongModel(
              id: songId, title: 'Unknown', artist: 'Unknown', duration: 0),
        );
        songs.add(songFromModel(song));
      }
      final firstIndex = _playbackManager.addAllToQueue(songs);
      if (mounted) {
        showQueueAdditionToast(
          context,
          message: 'Added to end of queue',
          firstIndex: firstIndex,
          count: songs.length,
        );
      }
    } catch (e) {
      // Best-effort; the failure is not surfaced to the user.
    }
  }

  List<Song> _selectedPlayableSongs() => [
        for (final song in _controller.resolveSelectedSongs())
          songFromModel(song),
      ];

  void _showBatchActionsSheet() {
    final songCount = _controller.resolveSelectedSongs().length;

    showAriamiSheet<void>(
      context: context,
      header: AriamiSheetHeader(
        title: '${_controller.totalSelectedCount} selected',
        subtitle: '$songCount song${songCount == 1 ? '' : 's'}',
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
    final songs = _selectedPlayableSongs();
    if (songs.isEmpty) {
      showQueueActionConfirmation(context, message: 'Nothing to add to queue');
      return;
    }

    final firstIndex = _playbackManager.addAllToQueue(songs);
    _controller.exitSelectionMode();
    showQueueAdditionToast(
      context,
      message:
          'Added ${songs.length} song${songs.length == 1 ? '' : 's'} to end of queue',
      firstIndex: firstIndex,
      count: songs.length,
    );
  }

  Future<void> _addSelectionToPlaylist() async {
    final songs = _controller.resolveSelectedSongs();
    if (songs.isEmpty) {
      showQueueActionConfirmation(context, message: 'Nothing to add');
      return;
    }

    await AddToPlaylistScreen.showForSongs(context, songs);
    if (!mounted) return;
    _controller.exitSelectionMode();
  }

  Future<void> _downloadAlbum(AlbumModel album) async {
    try {
      final downloadQuality = _qualityService.getDownloadQuality();
      final downloadOriginal = _qualityService.getDownloadOriginal();
      final albumSongs = _controller.albumSongsFor(album.id);

      final songDataList = albumSongs.map((track) {
        return {
          'id': track.id,
          'title': track.title,
          'artist': track.artist,
          'genre': track.genre,
          'albumId': album.id,
          'albumName': album.title,
          'albumArtist': album.artist,
          'albumArt': album.coverArt ?? '',
          'duration': track.duration,
          'trackNumber': track.trackNumber,
          'fileSize': 0,
        };
      }).toList();

      await _controller.downloadManager.downloadAlbum(
        songs: songDataList,
        albumId: album.id,
        albumName: album.title,
        albumArtist: album.artist,
        downloadQuality: downloadQuality,
        downloadOriginal: downloadOriginal,
      );
    } catch (e) {
      // Silently fail
    }
  }

  Future<void> _downloadPlaylist(PlaylistModel playlist) async {
    if (_controller.connectionService.apiClient == null) return;

    try {
      final downloadQuality = _qualityService.getDownloadQuality();
      final downloadOriginal = _qualityService.getDownloadOriginal();

      for (final songId in playlist.songIds) {
        final song = _controller.state.songs.firstWhere(
          (s) => s.id == songId,
          orElse: () => SongModel(
            id: songId,
            title: playlist.songTitles[songId] ?? 'Unknown',
            artist: playlist.songArtists[songId] ?? 'Unknown',
            duration: playlist.songDurations[songId] ?? 0,
          ),
        );

        final albumId = playlist.songAlbumIds[songId];
        String? albumName;
        String? albumArtist;

        if (albumId != null) {
          final albumMatch =
              _controller.state.albums.where((a) => a.id == albumId);
          if (albumMatch.isNotEmpty) {
            albumName = albumMatch.first.title;
            albumArtist = albumMatch.first.artist;
          }
        }

        await _controller.downloadManager.downloadSong(
          songId: song.id,
          title: song.title,
          artist: song.artist,
          genre: song.genre,
          albumId: albumId,
          albumName: albumName,
          albumArtist: albumArtist,
          albumArt: albumId != null
              ? '${_controller.connectionService.apiClient!.baseUrl}/artwork/$albumId'
              : '',
          downloadQuality: downloadQuality,
          downloadOriginal: downloadOriginal,
          duration: song.duration,
          trackNumber: song.trackNumber,
          totalBytes: 0,
        );
      }
    } catch (e) {
      // Silently fail
    }
  }

  // Retry/Refresh (same reconnect + load path as pull-to-refresh and Settings)

  Future<void> _handleLibraryRefresh() async {
    final connectRefresh = AriamiConnectController().refresh();
    final outcome = await _controller.refreshLibrary();
    await connectRefresh;
    if (!mounted) return;
    if (outcome == LibraryRefreshOutcome.navigateToWelcomeScreen) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/welcome',
        (route) => false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOffline = _controller.offlineService.isOffline;
    final isTablet = isExpandedWidth(context);

    return PopScope(
      canPop: !_controller.isSelectionModeActive,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_controller.isSelectionModeActive) {
          _controller.exitSelectionMode();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: _controller.isSelectionModeActive
            ? AppBar(
                leading: IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _controller.exitSelectionMode,
                  tooltip: 'Cancel Selection',
                ),
                title: Text(
                  '${_controller.totalSelectedCount} selected',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.select_all_rounded),
                    onPressed: _controller.selectAllVisible,
                    tooltip: 'Select All',
                  ),
                  IconButton(
                    icon: const Icon(Icons.deselect_rounded),
                    onPressed: _controller.clearSelection,
                    tooltip: 'Deselect All',
                  ),
                ],
              )
            : AppBar(
                automaticallyImplyLeading: false,
                centerTitle: !isTablet,
                titleTextStyle: AppTheme.display(
                  isTablet ? 28 : 36,
                  color: context.colors.textPrimary,
                ),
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
                        Tooltip(
                          message: 'Tap to reconnect',
                          child: InkWell(
                            onTap: _handleLibraryRefresh,
                            borderRadius:
                                BorderRadius.circular(AppTheme.tileRadius),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurface
                                    .withValues(alpha: 0.08),
                                borderRadius:
                                    BorderRadius.circular(AppTheme.tileRadius),
                                border: Border.all(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface
                                      .withValues(alpha: 0.16),
                                  width: 1,
                                ),
                              ),
                              child: Text(
                                'Offline',
                                style: TextStyle(
                                  fontFamily: AppTheme.bodyFamily,
                                  fontSize: 10,
                                  color:
                                      Theme.of(context).colorScheme.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                      if (_controller.state.showDownloadedOnly) ...[
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Show all items',
                          child: InkWell(
                            onTap: _controller.toggleShowDownloadedOnly,
                            borderRadius:
                                BorderRadius.circular(AppTheme.tileRadius),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primaryContainer,
                                borderRadius:
                                    BorderRadius.circular(AppTheme.tileRadius),
                                border: Border.all(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .primary
                                      .withValues(alpha: 0.24),
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Downloaded',
                                    style: TextStyle(
                                      fontFamily: AppTheme.bodyFamily,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onPrimaryContainer,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimaryContainer,
                                  ),
                                ],
                              ),
                            ),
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
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: const StadiumBorder(),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  IconButton(
                    icon: _controller.state.showDownloadedOnly
                        ? Badge(
                            backgroundColor:
                                Theme.of(context).colorScheme.primary,
                            smallSize: 8,
                            child: const Icon(Icons.more_vert_rounded),
                          )
                        : const Icon(Icons.more_vert_rounded),
                    tooltip: 'Library Options',
                    onPressed: () {
                      showLibraryOptionsSheet(
                        context: context,
                        controller: _controller,
                        isOffline: isOffline,
                        onRefresh: _handleLibraryRefresh,
                      );
                    },
                  ),
                ],
              ),
        body: Stack(
          children: [
            AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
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
                  onPlaylistTap: _controller.isSelectionModeActive
                      ? (playlist) {
                          HapticFeedback.lightImpact();
                          _controller.togglePlaylistSelection(playlist.id);
                        }
                      : _openPlaylist,
                  onPlaylistLongPress: _controller.isSelectionModeActive
                      ? (playlist) {
                          HapticFeedback.lightImpact();
                          _controller.togglePlaylistSelection(playlist.id);
                        }
                      : _showPlaylistContextMenu,
                  onAlbumTap: _controller.isSelectionModeActive
                      ? (album) {
                          HapticFeedback.lightImpact();
                          _controller.toggleAlbumSelection(album.id);
                        }
                      : _openAlbum,
                  onAlbumLongPress: _controller.isSelectionModeActive
                      ? (album) {
                          HapticFeedback.lightImpact();
                          _controller.toggleAlbumSelection(album.id);
                        }
                      : _showAlbumContextMenu,
                  onSongTap: _controller.isSelectionModeActive
                      ? (song) {
                          HapticFeedback.lightImpact();
                          _controller.toggleSongSelection(song.id);
                        }
                      : _playSong,
                  onSongLongPress: _controller.isSelectionModeActive
                      ? (song) {
                          HapticFeedback.lightImpact();
                          _controller.toggleSongSelection(song.id);
                        }
                      : (song) {
                          HapticFeedback.lightImpact();
                          _controller.enterSelectionMode();
                          _controller.toggleSongSelection(song.id);
                        },
                  onOfflineSongTap: _controller.isSelectionModeActive
                      ? (song) {
                          HapticFeedback.lightImpact();
                          _controller.toggleSongSelection(song.id);
                        }
                      : _playSongDirect,
                  onOfflineSongLongPress: _controller.isSelectionModeActive
                      ? (song) {
                          HapticFeedback.lightImpact();
                          _controller.toggleSongSelection(song.id);
                        }
                      : (song) {
                          HapticFeedback.lightImpact();
                          _controller.enterSelectionMode();
                          _controller.toggleSongSelection(song.id);
                        },
                  isSelectionMode: _controller.isSelectionModeActive,
                  isBatchBarVisible: _controller.isSelectionModeActive &&
                      _controller.totalSelectedCount > 0,
                  selectedPlaylistIds: _controller.selectedPlaylistIds,
                  selectedAlbumIds: _controller.selectedAlbumIds,
                  selectedSongIds: _controller.selectedSongIds,
                );
              },
            ),
            MiniPlayerScrollPaddingBuilder(
              builder: (context, bottomPadding) {
                return AnimatedBuilder(
                  animation: _controller,
                  builder: (context, child) {
                    final isVisible = _controller.isSelectionModeActive &&
                        _controller.totalSelectedCount > 0;
                    final batchSummary = _controller.batchDownloadSummary;
                    final hasItemsToDownload =
                        _controller.hasBatchItemsToDownload;
                    final subtitle = batchSummary.allSaved
                        ? 'Already downloaded'
                        : batchSummary.hasPartialSkip
                            ? '${batchSummary.containerCount} items · ${batchSummary.toDownloadCount} to download'
                            : '${batchSummary.containerCount} items selected';
                    return AnimatedPositioned(
                      duration: const Duration(milliseconds: 300),
                      curve: isVisible ? Curves.easeOutBack : Curves.easeInOut,
                      left: 16,
                      right: 16,
                      bottom: isVisible
                          ? bottomPadding + kBatchDownloadBarBottomGap
                          : -150,
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 200),
                        opacity: isVisible ? 1.0 : 0.0,
                        child: IgnorePointer(
                          ignoring: !isVisible,
                          child: Container(
                            decoration: BoxDecoration(
                              color: context.colors.popover,
                              borderRadius:
                                  BorderRadius.circular(AppTheme.panelRadius),
                              border: Border.all(color: context.colors.border),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.3),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 14),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        'Batch Actions',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withValues(alpha: 0.7),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  onPressed: _showBatchActionsSheet,
                                  icon: const Icon(Icons.more_horiz_rounded),
                                  tooltip: 'More Actions',
                                  color:
                                      Theme.of(context).colorScheme.onSurface,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                      minWidth: 40, minHeight: 40),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  onPressed: hasItemsToDownload
                                      ? () async {
                                          await _controller
                                              .downloadSelectedItems();
                                        }
                                      : null,
                                  icon: Icon(
                                    hasItemsToDownload
                                        ? Icons.download_rounded
                                        : Icons.download_done,
                                    color: hasItemsToDownload
                                        ? null
                                        : Colors.green,
                                  ),
                                  label: Text(
                                    hasItemsToDownload
                                        ? 'Download'
                                        : 'Downloaded',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: hasItemsToDownload
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(context)
                                            .colorScheme
                                            .surfaceContainerHighest,
                                    foregroundColor: hasItemsToDownload
                                        ? Theme.of(context)
                                            .colorScheme
                                            .onPrimary
                                        : Theme.of(context)
                                            .colorScheme
                                            .onSurface
                                            .withValues(alpha: 0.6),
                                    disabledBackgroundColor: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    disabledForegroundColor: Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                        .withValues(alpha: 0.6),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(
                                          AppTheme.tileRadius),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 10),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
