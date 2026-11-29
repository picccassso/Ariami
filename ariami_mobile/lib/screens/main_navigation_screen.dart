import '../widgets/music_availability_banner.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/api_models.dart';
import 'main/album_page_opener.dart';
import 'main/artist_page_opener.dart';
import 'main/library_navigator.dart';
import 'main/search_navigator.dart';
import 'main/settings_navigator.dart';
import '../widgets/player/mini_player.dart';
import '../widgets/player/player_output_button.dart';
import '../widgets/player/tablet_now_playing_pane.dart';
import '../widgets/common/cached_artwork.dart';
import '../widgets/download/download_progress_bar.dart';
import '../widgets/common/bottom_chrome_metrics.dart';
import '../screens/full_player_screen.dart';
import '../screens/settings/downloads/downloads_screen.dart';
import '../services/cast/chrome_cast_service.dart';
import '../services/playback_manager.dart';
import '../services/theme_service.dart';
import '../widgets/common/ambient_backdrop.dart';
import '../services/ariami_connect_controller.dart';
import '../utils/artwork_url.dart';
import '../utils/constants.dart';
import '../utils/responsive.dart';
import '../widgets/common/queue_action_confirmation.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen>
    with WidgetsBindingObserver {
  int _currentIndex = 0;
  final List<bool> _visitedTabs = <bool>[true, false, false];
  final PlaybackManager _playbackManager = PlaybackManager();
  final ChromeCastService _castService = ChromeCastService();
  final AriamiConnectController _connect = AriamiConnectController();
  final ValueNotifier<int> _searchTabReselections = ValueNotifier<int>(0);
  bool _refreshConnectOnResume = false;
  bool _isRightPaneCollapsed = false;
  StreamSubscription<Future<void> Function()>? _queueReplacedSubscription;

  void _selectTab(int index) {
    if (_currentIndex == index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _currentIndex = index;
      _visitedTabs[index] = true;
    });
  }

  void _goToLibrary() => _selectTab(0);

  GlobalKey<NavigatorState> get _currentNavigatorKey {
    switch (_currentIndex) {
      case 0:
        return libraryNavigatorKey;
      case 1:
        return searchNavigatorKey;
      case 2:
        return settingsNavigatorKey;
      default:
        return libraryNavigatorKey;
    }
  }

  /// Opens an artist's page in the currently active tab's nested navigator so
  /// returning keeps the user's tab context intact.
  void _openArtistPage(String artistName) {
    final nav = _currentNavigatorKey.currentState;
    if (nav != null) {
      nav.pushNamed('/artist', arguments: artistName);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _currentNavigatorKey.currentState
            ?.pushNamed('/artist', arguments: artistName);
      });
    }
  }

  /// Opens an album's page in the currently active tab's nested navigator so
  /// returning keeps the user's tab context intact.
  void _openAlbumPage(AlbumModel album) {
    final nav = _currentNavigatorKey.currentState;
    if (nav != null) {
      nav.pushNamed('/album', arguments: album);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _currentNavigatorKey.currentState
            ?.pushNamed('/album', arguments: album);
      });
    }
  }

  Future<void> _exitApp() async {
    await _connect.leave();
    await SystemNavigator.pop();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ArtistPageOpener().register(_openArtistPage);
    AlbumPageOpener().register(_openAlbumPage);
    _playbackManager.initialize();
    unawaited(_connect.start(_playbackManager));
    _playbackManager.addListener(_onPlaybackStateChanged);
    _queueReplacedSubscription =
        _playbackManager.queueReplacedStream.listen((undo) {
      if (!mounted) return;
      showUndoToast(
        context,
        'Queue replaced',
        onUndo: () => unawaited(undo()),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playbackManager.removeListener(_onPlaybackStateChanged);
    _queueReplacedSubscription?.cancel();
    ArtistPageOpener().unregister(_openArtistPage);
    AlbumPageOpener().unregister(_openAlbumPage);
    _searchTabReselections.dispose();
    // Widget/view teardown is not proof that the Android process or its
    // background audio service is exiting. Keep local playback untouched.
    unawaited(_connect.stop());
    _playbackManager.dispose();
    super.dispose();
  }

  void _onPlaybackStateChanged() {
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      unawaited(
        _castService.stopForAppTermination(reason: 'flutter-detached'),
      );
      // Flutter reports detached when all views are detached, including
      // Android activity recreation. The Connect socket itself is the
      // authoritative process-death signal, so do not pause playback here.
    }

    // Persist playback state when app goes to background/closed
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(_playbackManager.saveStateImmediately());
    }

    // A mobile OS may suspend the Connect socket without closing it. Only a
    // real background transition should trigger the authoritative refresh;
    // transient inactive states (dialogs, notification shade) should not.
    if (state == AppLifecycleState.paused) {
      _refreshConnectOnResume = true;
    } else if (state == AppLifecycleState.resumed && _refreshConnectOnResume) {
      _refreshConnectOnResume = false;
      unawaited(_connect.refresh());
    }
  }

  void _onTabTapped(int index) {
    if (index == _currentIndex) {
      switch (index) {
        case 0:
          libraryNavigatorKey.currentState?.popUntil((route) => route.isFirst);
          break;
        case 1:
          final navigator = searchNavigatorKey.currentState;
          if (navigator?.canPop() ?? false) {
            navigator?.popUntil((route) => route.isFirst);
          } else {
            _searchTabReselections.value++;
          }
          break;
        case 2:
          settingsNavigatorKey.currentState?.popUntil((route) => route.isFirst);
          break;
      }
    } else {
      _selectTab(index);
    }
  }

  void _openFullPlayer() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => const FullPlayerScreen(),
      ),
    );
  }

  Widget _tabSlot(int index, Widget child) {
    final isActive = _currentIndex == index;
    return TickerMode(
      enabled: isActive,
      child: ExcludeFocus(
        excluding: !isActive,
        child: child,
      ),
    );
  }

  Widget _buildCurrentScreen() {
    return IndexedStack(
      index: _currentIndex,
      children: [
        _tabSlot(
          0,
          LibraryNavigator(
            onBackAtRoot: _exitApp,
            isActive: _currentIndex == 0,
          ),
        ),
        if (_visitedTabs[1])
          _tabSlot(
            1,
            SearchNavigator(
              onBackAtRoot: _goToLibrary,
              reselectionRequests: _searchTabReselections,
              isActive: _currentIndex == 1,
            ),
          )
        else
          const SizedBox.shrink(),
        if (_visitedTabs[2])
          _tabSlot(
            2,
            SettingsNavigator(
              onBackAtRoot: _goToLibrary,
              isActive: _currentIndex == 2,
            ),
          )
        else
          const SizedBox.shrink(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Wide (tablet/landscape) layouts navigate with an extended sidebar
    // instead of a bottom bar; the mini player docks at the bottom of that
    // sidebar (Spotify-style), so the content overlay is phone-only.
    final useRail = useNavigationRail(context);
    final colors = context.colors;
    final content = Stack(
      children: [
        Column(
          children: [
            const MusicAvailabilityBanner(),
            Expanded(child: _buildCurrentScreen()),
          ],
        ),
        // Mini player and download bar - positioned above nav bar.
        // Hidden while the keyboard is open so it doesn't hover above it.
        if (!useRail)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _KeyboardAwareMiniPlayerOverlay(
              child: _buildMiniPlayerChrome(),
            ),
          ),
      ],
    );
    return Scaffold(
      extendBody: true,
      // Don't shrink the body when the keyboard opens. The nested screens
      // (e.g. search) handle their own keyboard avoidance, while the mini
      // player overlay is hidden entirely so it never hovers above the
      // keyboard.
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // The sleeve's two-ink ground, or the glow while the moving
          // background is on.
          Positioned.fill(
            child: ListenableBuilder(
              listenable: Listenable.merge([ThemeService(), _playbackManager]),
              builder: (context, _) {
                if (!ThemeService().movingBackdrop) {
                  return DecoratedBox(
                    decoration: BoxDecoration(gradient: colors.groundGradient),
                  );
                }
                final song = _playbackManager.currentSong;
                return PlayerBackdrop(
                  layoutSeed: (song?.albumId ?? song?.id ?? '').hashCode,
                );
              },
            ),
          ),
          useRail
              ? Row(
                  children: [
                    _buildNavigationRail(context),
                    VerticalDivider(
                      width: 0.5,
                      thickness: 0.5,
                      color: colors.border,
                    ),
                    Expanded(child: RepaintBoundary(child: content)),
                  ],
                )
              : content,
          if (useRail && canShowSplitPane(context))
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              child: _buildAnimatedRightPane(context),
            ),
          if (useRail &&
              canShowSplitPane(context) &&
              _playbackManager.currentSong != null)
            Positioned(
              right: 0,
              bottom: 24,
              child: SafeArea(
                left: false,
                top: false,
                child: _buildAnimatedCollapsedRightHandle(context),
              ),
            ),
        ],
      ),
      bottomNavigationBar: useRail
          ? null
          // The same band as the mini player above it, so the bottom chrome
          // reads as one transport bar.
          : DecoratedBox(
              decoration: BoxDecoration(
                color: colors.band,
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: SafeArea(
                top: false,
                child: BottomNavigationBar(
                  currentIndex: _currentIndex,
                  onTap: _onTabTapped,
                  items: const [
                    BottomNavigationBarItem(
                      icon: Icon(Icons.library_music),
                      label: 'Library',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.search),
                      label: 'Search',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.settings),
                      label: 'Settings',
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  /// Mini player + download progress bar. Overlaid above the bottom nav on
  /// phones; docked at the bottom of the navigation sidebar on wide layouts.
  Widget _buildMiniPlayerChrome() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MiniPlayer(
          currentSong: _playbackManager.currentSong,
          isPlaying: _playbackManager.isPlaying,
          isVisible: _playbackManager.currentSong != null,
          onTap: _openFullPlayer,
          onPlayPause: _playbackManager.togglePlayPause,
          onSkipNext: _playbackManager.skipNext,
          onSkipPrevious: _playbackManager.skipPrevious,
          hasNext: _playbackManager.hasNext,
          hasPrevious: _playbackManager.hasPrevious,
          playbackManager: _playbackManager,
        ),
        const DownloadProgressBar(),
      ],
    );
  }

  bool _shouldShowRightPane(BuildContext context) {
    return canShowSplitPane(context) &&
        !_isRightPaneCollapsed &&
        _playbackManager.currentSong != null;
  }

  bool _shouldShowCollapsedRightHandle(BuildContext context) {
    return canShowSplitPane(context) &&
        _isRightPaneCollapsed &&
        _playbackManager.currentSong != null;
  }

  void _setRightPaneCollapsed(bool collapsed) {
    if (_isRightPaneCollapsed == collapsed) return;
    setState(() => _isRightPaneCollapsed = collapsed);
  }

  /// Floating Slide-Over Now Playing panel: slides on a pure GPU transform
  /// over the right edge so the library grid never reflows or jumps.
  Widget _buildAnimatedRightPane(BuildContext context) {
    final isOpen = _shouldShowRightPane(context);
    final paneWidth = tabletInspectorWidth(context);
    final colors = context.colors;
    final radius = BorderRadius.circular(18);

    return IgnorePointer(
      ignoring: !isOpen,
      child: ExcludeFocus(
        excluding: !isOpen,
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          offset: isOpen ? Offset.zero : const Offset(1.15, 0.0),
          child: SafeArea(
            left: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
              child: RepaintBoundary(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(color: colors.border, width: 0.75),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 24,
                        offset: const Offset(-4, 6),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: TickerMode(
                      enabled: isOpen,
                      child: TabletNowPlayingPane(
                        playbackManager: _playbackManager,
                        width: paneWidth,
                        onOpenFullPlayer: _openFullPlayer,
                        onCollapse: () => _setRightPaneCollapsed(true),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAnimatedCollapsedRightHandle(BuildContext context) {
    final showHandle = _shouldShowCollapsedRightHandle(context);
    return IgnorePointer(
      ignoring: !showHandle,
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        offset: showHandle ? Offset.zero : const Offset(1.15, 0),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          opacity: showHandle ? 1.0 : 0.0,
          child: _buildCollapsedRightPaneHandle(context),
        ),
      ),
    );
  }

  /// Right-edge pull tab shown when the Now Playing split-pane is collapsed,
  /// so the pane reappears from the same right side it hid into.
  Widget _buildCollapsedRightPaneHandle(BuildContext context) {
    final song = _playbackManager.currentSong;
    if (song == null) return const SizedBox.shrink();
    final colors = context.colors;
    final artwork = resolveSongArtwork(songId: song.id, albumId: song.albumId);
    const radius = BorderRadius.horizontal(left: Radius.circular(16));

    return GestureDetector(
      onHorizontalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -120) {
          _setRightPaneCollapsed(false);
        }
      },
      child: Tooltip(
        message: 'Show Now Playing pane',
        child: Material(
          color: colors.popover,
          elevation: 6,
          shadowColor: Colors.black.withValues(alpha: 0.45),
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('tablet-right-handle-expand'),
            borderRadius: radius,
            onTap: () => _setRightPaneCollapsed(false),
            child: Container(
              padding: const EdgeInsets.fromLTRB(6, 7, 10, 7),
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border(
                  top: BorderSide(color: colors.border),
                  left: BorderSide(color: colors.border),
                  bottom: BorderSide(color: colors.border),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.chevron_left_rounded,
                    size: 20,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: 2),
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _playbackManager.isPlaying
                            ? Theme.of(context).colorScheme.primary
                            : colors.border,
                        width: 1.5,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: CachedArtwork(
                      albumId: artwork.cacheId,
                      artworkUrl: artwork.url,
                      width: 36,
                      height: 36,
                      fit: BoxFit.cover,
                      sizeHint: ArtworkSizeHint.thumbnail,
                      fallback: Container(
                        color: colors.surfaceHigh,
                        child: Icon(
                          Icons.music_note_rounded,
                          color: colors.textSecondary,
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Slim icon navigation rail for tablet layouts, leaving room for the main
  /// library content and the right-hand Now Playing split-pane.
  Widget _buildNavigationRail(BuildContext context) {
    final song = _playbackManager.currentSong;
    // On narrow portrait tablets (600–719dp) there is no right split-pane, so
    // keep a quick artwork launcher in the rail to open the full player.
    final showNarrowRailPlayerButton =
        song != null && !canShowSplitPane(context);
    final colors = context.colors;

    return SafeArea(
      right: false,
      child: SizedBox(
        width: kTabletRailWidth,
        child: Column(
          children: [
            Expanded(
              child: NavigationRail(
                selectedIndex: _currentIndex,
                onDestinationSelected: _onTabTapped,
                extended: false,
                minWidth: kTabletRailWidth,
                labelType: NavigationRailLabelType.all,
                backgroundColor: Colors.transparent,
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.library_music_outlined),
                    selectedIcon: Icon(Icons.library_music),
                    label: Text('Library'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.search_rounded),
                    label: Text('Search'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.settings_outlined),
                    selectedIcon: Icon(Icons.settings),
                    label: Text('Settings'),
                  ),
                ],
              ),
            ),
            if (showNarrowRailPlayerButton)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Tooltip(
                  message: 'Open full player',
                  child: InkWell(
                    key: const ValueKey('tablet-rail-expand-player'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: _openFullPlayer,
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _playbackManager.isPlaying
                              ? Theme.of(context).colorScheme.primary
                              : colors.border,
                          width: 1.5,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Builder(
                        builder: (context) {
                          final artwork = resolveSongArtwork(
                            songId: song.id,
                            albumId: song.albumId,
                          );
                          return CachedArtwork(
                            albumId: artwork.cacheId,
                            artworkUrl: artwork.url,
                            width: 44,
                            height: 44,
                            fit: BoxFit.cover,
                            sizeHint: ArtworkSizeHint.thumbnail,
                            fallback: Container(
                              color: colors.surfaceHigh,
                              child: Icon(
                                Icons.music_note_rounded,
                                color: colors.textSecondary,
                                size: 20,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            // Clear circular download progress ring + percentage when downloads
            // are active; tapping opens the Downloads screen directly.
            RailDownloadIndicator(
              onTap: () {
                _currentNavigatorKey.currentState?.push(
                  MaterialPageRoute(
                    builder: (_) => const DownloadsScreen(),
                  ),
                );
              },
            ),
            // Standing Ariami Connect entry — reachable without opening the
            // full player, and visible even when nothing is playing.
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PlayerOutputButton(
                playbackManager: _playbackManager,
                showDeviceName: false,
                iconSize: 22,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KeyboardAwareMiniPlayerOverlay extends StatefulWidget {
  const _KeyboardAwareMiniPlayerOverlay({required this.child});

  final Widget child;

  @override
  State<_KeyboardAwareMiniPlayerOverlay> createState() =>
      _KeyboardAwareMiniPlayerOverlayState();
}

class _KeyboardAwareMiniPlayerOverlayState
    extends State<_KeyboardAwareMiniPlayerOverlay> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (isKeyboardOpen(context)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: EdgeInsets.only(bottom: getBottomNavigationBarTotalHeight(context)),
      child: widget.child,
    );
  }
}
