import 'dart:async';
import 'dart:io' show Platform;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';

import 'models/server_info.dart';
import 'models/song.dart';
import 'screens/login_screen.dart';
import 'screens/main_navigation_screen.dart';
import 'screens/register_screen.dart';
import 'screens/setup/manual_server_entry_screen.dart';
import 'screens/setup/permissions_screen.dart';
import 'screens/setup/qr_scanner_screen.dart';
import 'screens/setup/tailscale_check_screen.dart';
import 'screens/welcome_screen.dart';
import 'services/api/connection_service.dart';
import 'services/audio/audio_handler.dart';
import 'services/audio/equalizer_service.dart';
import 'services/cache/cache_manager.dart';
import 'services/download/background_download_notifier.dart';
import 'services/download/download_manager.dart';
import 'services/offline/offline_playback_service.dart';
import 'services/playback_manager.dart';
import 'services/profile_image_service.dart';
import 'services/quality/network_monitor_service.dart';
import 'services/quality/quality_settings_service.dart';
import 'services/stats/account_stats_service.dart';
import 'services/stats/streaming_stats_service.dart';
import 'services/theme_service.dart';
import 'utils/server_disconnect.dart';
import 'utils/shared_preferences_cache.dart';
import 'widgets/download/global_download_chrome_visibility.dart';

AriamiAudioHandler? audioHandler;

const _onlineConnectivity = {
  ConnectivityResult.wifi,
  ConnectivityResult.mobile,
  ConnectivityResult.ethernet,
  ConnectivityResult.vpn,
};

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = 32 << 20
    ..maximumSize = 200;

  try {
    audioHandler = await AudioService.init(
      builder: AriamiAudioHandler.new,
      config: AudioServiceConfig(
        androidNotificationChannelId: 'app.ariami.mobile.audio',
        androidNotificationChannelName: 'Ariami Music Playback',
        androidNotificationChannelDescription: 'Controls for music playback',
        androidNotificationOngoing: false,
        androidShowNotificationBadge: true,
        androidStopForegroundOnPause: false,
        artDownscaleWidth: 256,
        artDownscaleHeight: 256,
        androidNotificationIcon: 'mipmap/ic_launcher',
      ),
    );
    try {
      await (await AudioSession.instance)
          .configure(const AudioSessionConfiguration.music());
    } catch (e) {
      debugPrint('[Main] Failed to configure AudioSession: $e');
    }
    unawaited(EqualizerService().initialize());
  } catch (e, stackTrace) {
    debugPrint('[Main] Error initializing AudioService: $e\n$stackTrace');
  }

  try {
    await FlutterDisplayMode.setHighRefreshRate();
  } catch (_) {}

  await initializeSharedPrefs();
  ThemeService().init();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  final _connectionService = ConnectionService();
  final _offlineService = OfflinePlaybackService();
  final _profileImageService = ProfileImageService();
  final _downloadManager = DownloadManager();
  final _cacheManager = CacheManager();
  final _statsService = StreamingStatsService();
  final _qualityService = QualitySettingsService();
  final _networkMonitor = NetworkMonitorService();
  final _navigatorKey = GlobalKey<NavigatorState>();

  bool _isLoading = true;
  Widget? _initialScreen;
  StreamSubscription<void>? _sessionExpiredSub;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<Song>? _unplayableSongSub;
  Timer? _networkDebounceTimer;
  Future<void>? _resumeReconnectFuture;
  bool _startupRecoveryPromptShown = false;
  bool _downloadsPausedForLifecycle = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initializeAndDetermineScreen();
    _sessionExpiredSub = _connectionService.sessionExpiredStream
        .listen((_) => unawaited(_navigateToLoginFromSessionExpiry()));
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      _networkDebounceTimer?.cancel();
      _networkDebounceTimer = Timer(
        const Duration(milliseconds: 500),
        () => _handleNetworkChange(results),
      );
    });
    _unplayableSongSub = PlaybackManager().unplayableSongStream.listen(
      _showSkippedSongSnackBar,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionExpiredSub?.cancel();
    _connectivitySub?.cancel();
    _unplayableSongSub?.cancel();
    _networkDebounceTimer?.cancel();
    super.dispose();
  }

  void _showSkippedSongSnackBar(Song song) {
    final context = _navigatorKey.currentContext;
    if (context == null) return;
    final hasTitle = song.title.isNotEmpty &&
        song.title != 'Missing from library' &&
        song.title != 'Unknown Song';
    final label =
        hasTitle ? '"${song.title}"' : 'a song that is missing from the library';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Skipped $label — it is no longer on the server.'),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _initializeAndDetermineScreen() async {
    await _connectionService.loadAuthInfo();
    await _offlineService.initialize();
    await _determineInitialScreen();
    unawaited(_initializeDeferredServices());
  }

  Future<void> _initializeDeferredServices() async {
    await Future.wait([
      _downloadManager.initialize(),
      _cacheManager.initialize(),
      _statsService.initialize(),
      _qualityService.initialize(),
      _networkMonitor.initialize(),
      _profileImageService.initialize(),
    ]);

    unawaited(AccountStatsService().initialize());
    GlobalDownloadChromeVisibility.instance.startListening();

    if (!mounted) return;
    _handleStartupDownloadRecovery(
      _downloadManager.getInterruptedDownloadCount(),
      _downloadManager.getAutoResumeInterruptedOnLaunch(),
    );
  }

  @override
  void didHaveMemoryPressure() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(AccountStatsService().flush());
    }

    switch (state) {
      case AppLifecycleState.detached:
        _connectionService.setAppInForeground(false);
        PlaybackManager().setAppInForeground(false);
        _downloadManager.setAppInForeground(false);
        if (_canContinueDownloadsInBackground) {
          unawaited(BackgroundDownloadNotifier.instance.onAppBackgrounded());
        } else {
          unawaited(_downloadManager.pauseDownloadsForAppClosure());
        }
      case AppLifecycleState.paused:
        PaintingBinding.instance.imageCache.clear();
        _connectionService.setAppInForeground(false);
        PlaybackManager().setAppInForeground(false);
        _downloadManager.setAppInForeground(false);
        if (_canContinueDownloadsInBackground) {
          unawaited(() async {
            await BackgroundDownloadNotifier.instance.onAppBackgrounded();
            await _downloadManager.continueDownloadsInBackground();
          }());
        } else {
          _downloadsPausedForLifecycle = true;
          unawaited(_downloadManager.pauseDownloadsForLifecycleInterruption());
        }
      case AppLifecycleState.resumed:
        _connectionService.setAppInForeground(true);
        PlaybackManager().setAppInForeground(true);
        _downloadManager.setAppInForeground(true);
        unawaited(BackgroundDownloadNotifier.instance.onAppResumed());
        _resumeReconnectFuture ??= _attemptResumeReconnect()
            .whenComplete(() => _resumeReconnectFuture = null);
        if (_downloadsPausedForLifecycle) {
          _downloadsPausedForLifecycle = false;
          unawaited(_downloadManager.resumeLifecycleInterruptedDownloads());
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        break;
    }
  }

  bool get _canContinueDownloadsInBackground =>
      Platform.isAndroid && _downloadManager.hasActiveOrPendingDownloads;

  bool _hasNetwork(List<ConnectivityResult> results) =>
      results.any(_onlineConnectivity.contains);

  Future<void> _attemptResumeReconnect() async {
    if (_isLoading || _offlineService.isManualOfflineModeEnabled) return;

    if (!_hasNetwork(await Connectivity().checkConnectivity())) {
      _connectionService.ensureReconnectLoopRunning();
      return;
    }

    if (_connectionService.isConnected) {
      if (_offlineService.isOfflineModeEnabled) {
        await _offlineService.notifyConnectionRestored();
      }
      unawaited(_connectionService.verifyConnectionNow(
        timeout: const Duration(seconds: 4),
      ));
      return;
    }

    if (!_connectionService.hasServerInfo) {
      await _connectionService.loadServerInfoFromStorage();
      if (!_connectionService.hasServerInfo) return;
    }

    if (!await _connectionService.tryRestoreConnection()) {
      _connectionService.ensureReconnectLoopRunning(resetBackoff: true);
    }
  }

  Future<void> _navigateToLoginFromSessionExpiry() async {
    await _connectionService.loadServerInfoFromStorage();
    final serverInfo = _connectionService.serverInfo;
    if (serverInfo != null) {
      _navigatorKey.currentState?.pushNamedAndRemoveUntil(
        '/auth/login',
        (_) => false,
        arguments: serverInfo,
      );
      return;
    }
    final context = _navigatorKey.currentContext;
    if (context != null && context.mounted) navigateToWelcomeScreen(context);
  }

  void _handleNetworkChange(List<ConnectivityResult> results) {
    if (!_hasNetwork(results) || _offlineService.isManualOfflineModeEnabled) {
      return;
    }
    if (!_connectionService.isConnected && _connectionService.hasServerInfo) {
      _connectionService.ensureReconnectLoopRunning(resetBackoff: true);
      unawaited(_connectionService.tryRestoreConnection());
    } else if (_connectionService.isConnected) {
      unawaited(_connectionService.verifyConnectionNow(
        timeout: const Duration(seconds: 4),
      ));
    }
  }

  Future<void> _determineInitialScreen() async {
    await _connectionService.loadServerInfoFromStorage();
    if (_offlineService.isManualOfflineModeEnabled) {
      setState(() {
        _initialScreen = const MainNavigationScreen();
        _isLoading = false;
      });
      return;
    }

    final hasSavedServer = _connectionService.serverInfo != null;
    if (hasSavedServer) await _offlineService.notifyConnectionLost();

    setState(() {
      _initialScreen =
          hasSavedServer ? const MainNavigationScreen() : const WelcomeScreen();
      _isLoading = false;
    });

    if (hasSavedServer) unawaited(_restoreConnectionInBackground());
  }

  Future<void> _restoreConnectionInBackground() async {
    if (!_hasNetwork(await Connectivity().checkConnectivity())) {
      _offlineService.notifyConnectionLost();
      _connectionService.ensureReconnectLoopRunning();
      return;
    }
    if (!await _connectionService.tryRestoreConnection()) {
      _offlineService.notifyConnectionLost();
      _connectionService.ensureReconnectLoopRunning();
    }
  }

  void _handleStartupDownloadRecovery(int pausedCount, bool autoResume) {
    if (pausedCount <= 0 || _isLoading) return;
    if (autoResume) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_downloadManager.resumeInterruptedDownloads());
      });
      return;
    }
    if (_startupRecoveryPromptShown) return;
    _startupRecoveryPromptShown = true;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_showStartupDownloadRecoveryDialog(pausedCount)),
    );
  }

  Future<void> _showStartupDownloadRecoveryDialog(int pausedCount) async {
    final context = _navigatorKey.currentContext;
    if (!mounted || context == null) return;

    final shouldResume = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Continue Downloads?'),
        content: Text(
          '$pausedCount download${pausedCount == 1 ? '' : 's'} were paused when the app was closed. Continue now or keep them paused?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep Paused'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Continue Downloads'),
          ),
        ],
      ),
    );
    if (mounted && shouldResume == true) {
      await _downloadManager.resumeInterruptedDownloads();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeService(),
      builder: (context, _) => MaterialApp(
        title: 'Ariami',
        navigatorKey: _navigatorKey,
        theme: ThemeService().lightTheme,
        darkTheme: ThemeService().darkTheme,
        themeMode: ThemeService().themeMode,
        themeAnimationDuration: const Duration(milliseconds: 400),
        home: _isLoading
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : _initialScreen,
        routes: {
          '/setup/tailscale': (_) => const TailscaleCheckScreen(),
          '/setup/scanner': (_) => const QRScannerScreen(),
          '/setup/manual': (_) => const ManualServerEntryScreen(),
          '/setup/permissions': (_) => const PermissionsScreen(),
          '/main': (_) => const MainNavigationScreen(),
          '/welcome': (_) => const WelcomeScreen(),
          '/auth/login': (ctx) => LoginScreen(
                serverInfo:
                    ModalRoute.of(ctx)!.settings.arguments as ServerInfo,
              ),
          '/auth/register': (ctx) => RegisterScreen(
                serverInfo:
                    ModalRoute.of(ctx)!.settings.arguments as ServerInfo,
              ),
        },
      ),
    );
  }
}
