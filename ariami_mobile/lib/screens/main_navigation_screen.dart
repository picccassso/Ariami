import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/api_models.dart';
import '../models/song.dart';
import '../screens/full_player_screen.dart';
import '../screens/settings/downloads/downloads_screen.dart';
import '../services/ariami_connect_controller.dart';
import '../services/cast/chrome_cast_service.dart';
import '../services/playback_manager.dart';
import '../services/server_update_service.dart';
import '../services/theme_service.dart';
import '../utils/artwork_url.dart';
import '../utils/constants.dart';
import '../utils/responsive.dart';
import '../widgets/common/ambient_backdrop.dart';
import '../widgets/common/bottom_chrome_metrics.dart';
import '../widgets/common/cached_artwork.dart';
import '../widgets/common/queue_action_confirmation.dart';
import '../widgets/download/download_progress_bar.dart';
import '../widgets/music_availability_banner.dart';
import '../widgets/server_update_banner.dart';
import '../widgets/player/mini_player.dart';
import '../widgets/player/player_output_button.dart';
import '../widgets/player/tablet_now_playing_pane.dart';
import 'main/album_page_opener.dart';
import 'main/artist_page_opener.dart';
import 'main/library_navigator.dart';
import 'main/search_navigator.dart';
import 'main/settings_navigator.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen>
    with WidgetsBindingObserver {
  static const _kPaneReappearDelay = Duration(seconds: 20);
  static const _kPaneSlideDuration = Duration(milliseconds: 450);

  int _currentIndex = 0;
  final _visitedTabs = [true, false, false];
  final _tabCanPop = [false, false, false];
  final _playback = PlaybackManager();
  final _connect = AriamiConnectController();
  final _searchReselections = ValueNotifier<int>(0);

  bool _refreshConnectOnResume = false;
  String? _lastConnectError;
  bool _rightPaneCollapsed = false, _paneAutoCollapsed = false, _paneHiddenByScroll = false;
  Timer? _scrollHideTimer;
  StreamSubscription<Future<void> Function()>? _queueReplacedSub;

  GlobalKey<NavigatorState> get _navKey => switch (_currentIndex) {
        1 => searchNavigatorKey,
        2 => settingsNavigatorKey,
        _ => libraryNavigatorKey,
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ArtistPageOpener().register(_openArtistPage);
    AlbumPageOpener().register(_openAlbumPage);
    _playback.initialize();
    unawaited(_connect.start(_playback));
    unawaited(ServerUpdateService().start());
    _connect.addListener(_onConnectChanged);
    _playback.addListener(_onPlaybackChanged);
    _queueReplacedSub = _playback.queueReplacedStream.listen((undo) {
      if (mounted) showUndoToast(context, 'Queue replaced', onUndo: () => unawaited(undo()));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _connect.removeListener(_onConnectChanged);
    _playback.removeListener(_onPlaybackChanged);
    _queueReplacedSub?.cancel();
    _scrollHideTimer?.cancel();
    ArtistPageOpener().unregister(_openArtistPage);
    AlbumPageOpener().unregister(_openAlbumPage);
    _searchReselections.dispose();
    unawaited(_connect.stop());
    _playback.dispose();
    super.dispose();
  }

  void _onPlaybackChanged() => setState(() {});

  void _onConnectChanged() {
    final err = _connect.errorMessage;
    if (err == null) {
      _lastConnectError = null;
      return;
    }
    if (err == _lastConnectError || !mounted || !_playback.isConnectRemoteActive) return;
    _lastConnectError = err;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(err), duration: const Duration(seconds: 3)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      unawaited(ChromeCastService().stopForAppTermination(reason: 'flutter-detached'));
    }
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive || state == AppLifecycleState.detached) {
      unawaited(_playback.saveStateImmediately());
    }
    if (state == AppLifecycleState.paused) {
      _refreshConnectOnResume = true;
      _connect.setAppInForeground(false);
    } else if (state == AppLifecycleState.resumed) {
      _connect.setAppInForeground(true);
      if (_refreshConnectOnResume) {
        _refreshConnectOnResume = false;
        unawaited(_connect.refresh());
      }
      unawaited(ServerUpdateService().checkNow());
    }
  }

  void _pushInActiveTab(String route, Object args) {
    final nav = _navKey.currentState;
    if (nav != null) {
      nav.pushNamed(route, arguments: args);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _navKey.currentState?.pushNamed(route, arguments: args));
    }
  }

  void _openArtistPage(String name) => _pushInActiveTab('/artist', name);
  void _openAlbumPage(AlbumModel album) => _pushInActiveTab('/album', album);

  Future<void> _exitApp() async {
    await _connect.leave();
    await SystemNavigator.pop();
  }

  void _selectTab(int index) {
    if (_currentIndex == index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _currentIndex = index;
      _visitedTabs[index] = true;
      _paneHiddenByScroll = false;
      _scrollHideTimer?.cancel();
      if (index == 0) {
        if (_paneAutoCollapsed) {
          _rightPaneCollapsed = false;
          _paneAutoCollapsed = false;
        }
      } else if (!_rightPaneCollapsed) {
        _rightPaneCollapsed = true;
        _paneAutoCollapsed = true;
      }
    });
  }

  void _onTabTapped(int index) {
    if (index != _currentIndex) return _selectTab(index);
    final nav = _navKey.currentState;
    if (nav?.canPop() ?? false) {
      nav!.popUntil((r) => r.isFirst);
    } else if (index == 1) {
      _searchReselections.value++;
    }
  }

  void _onCanPopChanged(int index, bool canPop) {
    if (_tabCanPop[index] != canPop) setState(() => _tabCanPop[index] = canPop);
  }

  void _openFullPlayer() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FullPlayerScreen()));

  bool _canShowSplitHere(BuildContext context) =>
      canShowSplitPane(context) && !_tabCanPop[_currentIndex] && _playback.currentSong != null;

  bool _shouldShowRightPane(BuildContext context) =>
      _canShowSplitHere(context) && !_rightPaneCollapsed && !_paneHiddenByScroll;

  bool _shouldShowRightHandle(BuildContext context) =>
      _canShowSplitHere(context) && (_rightPaneCollapsed || _paneHiddenByScroll);

  bool _onContentScroll(ScrollNotification _) {
    if (!_paneHiddenByScroll && !_shouldShowRightPane(context)) return false;
    _scrollHideTimer?.cancel();
    if (!_paneHiddenByScroll) setState(() => _paneHiddenByScroll = true);
    _scrollHideTimer = Timer(_kPaneReappearDelay, () {
      if (mounted) setState(() => _paneHiddenByScroll = false);
    });
    return false;
  }

  void _setPaneCollapsed(bool collapsed) {
    _paneAutoCollapsed = false;
    _paneHiddenByScroll = false;
    _scrollHideTimer?.cancel();
    setState(() => _rightPaneCollapsed = collapsed);
  }

  Widget _tabSlot(int index, Widget child) => TickerMode(
        enabled: _currentIndex == index,
        child: ExcludeFocus(excluding: _currentIndex != index, child: child),
      );

  Widget _slideFromRight({required bool visible, required Widget child}) => IgnorePointer(
        ignoring: !visible,
        child: AnimatedSlide(
          duration: _kPaneSlideDuration,
          curve: Curves.easeInOutCubic,
          offset: visible ? Offset.zero : const Offset(1.15, 0),
          child: child,
        ),
      );

  Widget _buildTabs() => IndexedStack(
        index: _currentIndex,
        children: [
          _tabSlot(0, LibraryNavigator(onBackAtRoot: _exitApp, isActive: _currentIndex == 0, onCanPopChanged: (v) => _onCanPopChanged(0, v))),
          if (_visitedTabs[1])
            _tabSlot(1, SearchNavigator(onBackAtRoot: () => _selectTab(0), reselectionRequests: _searchReselections, isActive: _currentIndex == 1, onCanPopChanged: (v) => _onCanPopChanged(1, v)))
          else
            const SizedBox.shrink(),
          if (_visitedTabs[2])
            _tabSlot(2, SettingsNavigator(onBackAtRoot: () => _selectTab(0), isActive: _currentIndex == 2, onCanPopChanged: (v) => _onCanPopChanged(2, v)))
          else
            const SizedBox.shrink(),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final useRail = useNavigationRail(context);
    final splitPane = useRail && canShowSplitPane(context);
    final colors = context.colors;

    final content = NotificationListener<ScrollNotification>(
      onNotification: _onContentScroll,
      child: Stack(
        children: [
          Column(children: [
            const MusicAvailabilityBanner(),
            const ServerUpdateBanner(),
            Expanded(child: _buildTabs()),
          ]),
          if (!useRail)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _KeyboardAwareMiniPlayerOverlay(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MiniPlayer(
                      currentSong: _playback.currentSong,
                      isPlaying: _playback.isPlaying,
                      isVisible: _playback.currentSong != null,
                      onTap: _openFullPlayer,
                      onPlayPause: _playback.togglePlayPause,
                      onSkipNext: _playback.skipNext,
                      onSkipPrevious: _playback.skipPrevious,
                      hasNext: _playback.hasNext,
                      hasPrevious: _playback.hasPrevious,
                      playbackManager: _playback,
                    ),
                    const DownloadProgressBar(),
                  ],
                ),
              ),
            ),
        ],
      ),
    );

    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: ListenableBuilder(
              listenable: Listenable.merge([ThemeService(), _playback]),
              builder: (_, __) => ThemeService().movingBackdrop
                  ? PlayerBackdrop(layoutSeed: (_playback.currentSong?.albumId ?? _playback.currentSong?.id ?? '').hashCode)
                  : DecoratedBox(decoration: BoxDecoration(gradient: colors.groundGradient)),
            ),
          ),
          useRail
              ? Row(
                  children: [
                    _buildNavigationRail(context),
                    VerticalDivider(width: 0.5, thickness: 0.5, color: colors.border),
                    Expanded(child: RepaintBoundary(child: content)),
                  ],
                )
              : content,
          if (splitPane) Positioned(top: 0, bottom: 0, right: 0, child: _buildRightPane(context)),
          if (splitPane && _playback.currentSong != null)
            Positioned(
              right: 0,
              bottom: 24,
              child: SafeArea(left: false, top: false, child: _buildRightHandle(context)),
            ),
        ],
      ),
      bottomNavigationBar: useRail
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(color: colors.band, border: Border(top: BorderSide(color: colors.border))),
              child: SafeArea(
                top: false,
                child: BottomNavigationBar(
                  currentIndex: _currentIndex,
                  onTap: _onTabTapped,
                  items: const [
                    BottomNavigationBarItem(icon: Icon(Icons.library_music), label: 'Library'),
                    BottomNavigationBarItem(icon: Icon(Icons.search), label: 'Search'),
                    BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildRightPane(BuildContext context) {
    final isOpen = _shouldShowRightPane(context);
    return ExcludeFocus(
      excluding: !isOpen,
      child: _slideFromRight(
        visible: isOpen,
        child: SafeArea(
          left: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
            child: RepaintBoundary(
              child: TickerMode(
                enabled: isOpen,
                child: TabletNowPlayingPane(
                  isOpen: isOpen,
                  playbackManager: _playback,
                  width: tabletInspectorWidth(context),
                  onOpenFullPlayer: _openFullPlayer,
                  onCollapse: () => _setPaneCollapsed(true),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRightHandle(BuildContext context) {
    final show = _shouldShowRightHandle(context);
    final song = _playback.currentSong;
    if (song == null) return const SizedBox.shrink();
    final colors = context.colors;
    const radius = BorderRadius.horizontal(left: Radius.circular(16));

    return _slideFromRight(
      visible: show,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeInOut,
        opacity: show ? 1.0 : 0.0,
        child: GestureDetector(
          onHorizontalDragEnd: (d) {
            if ((d.primaryVelocity ?? 0) < -120) _setPaneCollapsed(false);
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
                onTap: () => _setPaneCollapsed(false),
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
                      Icon(Icons.chevron_left_rounded, size: 20, color: colors.textSecondary),
                      const SizedBox(width: 2),
                      _NowPlayingThumb(song: song, isPlaying: _playback.isPlaying, size: 36, radius: 8, iconSize: 18),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavigationRail(BuildContext context) {
    final song = _playback.currentSong;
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
                  NavigationRailDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music), label: Text('Library')),
                  NavigationRailDestination(icon: Icon(Icons.search_rounded), label: Text('Search')),
                  NavigationRailDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: Text('Settings')),
                ],
              ),
            ),
            if (song != null && !canShowSplitPane(context))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Tooltip(
                  message: 'Open full player',
                  child: InkWell(
                    key: const ValueKey('tablet-rail-expand-player'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: _openFullPlayer,
                    child: _NowPlayingThumb(song: song, isPlaying: _playback.isPlaying, size: 44, radius: 10, iconSize: 20),
                  ),
                ),
              ),
            RailDownloadIndicator(
              onTap: () => _navKey.currentState?.push(MaterialPageRoute(builder: (_) => const DownloadsScreen())),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: PlayerOutputButton(playbackManager: _playback, showDeviceName: false, iconSize: 22),
            ),
          ],
        ),
      ),
    );
  }
}

class _NowPlayingThumb extends StatelessWidget {
  const _NowPlayingThumb({required this.song, required this.isPlaying, required this.size, required this.radius, required this.iconSize});
  final Song song;
  final bool isPlaying;
  final double size, radius, iconSize;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final art = resolveSongArtwork(songId: song.id, albumId: song.albumId);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: isPlaying ? Theme.of(context).colorScheme.primary : colors.border, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: CachedArtwork(
        albumId: art.cacheId,
        artworkUrl: art.url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        sizeHint: ArtworkSizeHint.thumbnail,
        fallback: Container(
          color: colors.surfaceHigh,
          child: Icon(Icons.music_note_rounded, color: colors.textSecondary, size: iconSize),
        ),
      ),
    );
  }
}

class _KeyboardAwareMiniPlayerOverlay extends StatefulWidget {
  const _KeyboardAwareMiniPlayerOverlay({required this.child});
  final Widget child;

  @override
  State<_KeyboardAwareMiniPlayerOverlay> createState() => _KeyboardAwareMiniPlayerOverlayState();
}

class _KeyboardAwareMiniPlayerOverlayState extends State<_KeyboardAwareMiniPlayerOverlay>
    with WidgetsBindingObserver {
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
  Widget build(BuildContext context) => isKeyboardOpen(context)
      ? const SizedBox.shrink()
      : Padding(padding: EdgeInsets.only(bottom: getBottomNavigationBarTotalHeight(context)), child: widget.child);
}
