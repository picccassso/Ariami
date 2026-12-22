import 'dart:io';

import 'package:ariami_core/ariami_core.dart';
import 'package:ariami_core/models/feature_flags.dart';

import 'services/cli_state_service.dart';
import 'services/cli_status_info.dart';
import 'services/cli_tailscale_service.dart';
import 'services/advertised_endpoint_resolver.dart';
import 'services/container_environment.dart';
import 'services/container_networking_guidance.dart';
import 'services/daemon_service.dart';
import 'services/server_daemon_transition_service.dart';
import 'services/server_feature_flag_service.dart';
import 'services/server_host_controls.dart';
import 'services/server_http_ready_notifier.dart';
import 'services/server_lifecycle_service.dart';
import 'services/server_media_services_configurator.dart';
import 'services/server_runtime_policy.dart';
import 'services/server_setup_callbacks.dart';
import 'services/server_watchdog_isolate.dart';
import 'services/startup_summary.dart';
import 'services/web_assets_resolver.dart';

export 'services/server_http_ready_notifier.dart';
export 'services/server_runtime_policy.dart';

Future<Map<String, dynamic>> buildServerModeTransitionResponse() async {
  return {
    'success': true,
    'alreadyInForeground': true,
    'message': 'Ariami is already running in the foreground for container or '
        'supervised mode. Setup can continue here.',
  };
}

/// Runs the Ariami CLI server in foreground setup or background daemon mode.
class ServerRunner {
  ServerRunner() {
    _setupCallbacks = ServerSetupCallbacks(
      httpServer: _httpServer,
      stateService: _stateService,
    );
    _lifecycleService = ServerLifecycleService(httpServer: _httpServer);
    _daemonTransitionService = ServerDaemonTransitionService(
      httpServer: _httpServer,
      daemonService: _daemonService,
      lifecycleService: _lifecycleService,
    );
    _mediaServicesConfigurator =
        ServerMediaServicesConfigurator(httpServer: _httpServer);
    _hostControls = ServerHostControls(
      httpServer: _httpServer,
      stateService: _stateService,
    );
  }

  final AriamiHttpServer _httpServer = AriamiHttpServer();
  final CliStateService _stateService = CliStateService();
  final CliTailscaleService _tailscaleService = CliTailscaleService();
  final DaemonService _daemonService = DaemonService();
  final WebAssetsResolver _webAssetsResolver = WebAssetsResolver();
  final WebPlayerAssetsResolver _webPlayerAssetsResolver =
      const WebPlayerAssetsResolver();
  final ContainerEnvironment _containerEnvironment = ContainerEnvironment();
  final ServerFeatureFlagService _featureFlagService =
      ServerFeatureFlagService();
  final ServerRuntimePolicy _runtimePolicy = ServerRuntimePolicy();

  late final ServerSetupCallbacks _setupCallbacks;
  late final ServerLifecycleService _lifecycleService;
  late final ServerDaemonTransitionService _daemonTransitionService;
  late final ServerMediaServicesConfigurator _mediaServicesConfigurator;
  late final ServerHostControls _hostControls;

  int _serverPort = 8080;
  bool _webPlayerEnabled = false;

  /// The port to tell users about. Differs from [_serverPort] only when a
  /// container publishes the server on another port; everything that binds,
  /// persists, or health-checks keeps using [_serverPort].
  int get _advertisedServerPort =>
      _containerEnvironment.advertisedPortOverride ?? _serverPort;

  /// Run the Ariami server.
  ///
  /// - [port]: Server port (required, no default)
  /// - [allowPortFallback]: When true, scan 8080-8099 if preferred port is busy
  /// - [isSetupMode]: If true, server runs for setup without library scanning
  /// - [isServerMode]: If true, running as background daemon (write own PID)
  /// - [verbose]: If true, print stack traces for fatal startup errors
  /// - [onHttpServerReady]: Called after the HTTP server is listening
  Future<void> run({
    required int port,
    required bool isSetupMode,
    bool isServerMode = false,
    bool isSupervised = false,
    bool allowPortFallback = true,
    bool verbose = false,
    Future<void> Function(int port)? onHttpServerReady,
  }) async {
    print('Ariami Server starting...');
    _serverPort = port;
    ServerWatchdogIsolate? watchdog;

    try {
      final featureFlags = _featureFlagService.loadFromEnvironment();
      _featureFlagService.validateOrThrow(featureFlags);
      _httpServer.setFeatureFlags(featureFlags);

      await _stateService.ensureConfigDir();

      // Pre-auth account picker for TV sign-in. Off by default (while on,
      // any LAN/tailnet device can list usernames); the web dashboard's
      // privacy switch persists an explicit on in config.json, and the env
      // flag can force it on regardless.
      _httpServer.setPublicUserPickerEnabled(
        await _stateService.getPublicUserPickerEnabled() ||
            _featureFlagService.loadPublicUserPickerFromEnvironment(),
      );
      _httpServer.setPublicUserPickerPersistCallback(
        (enabled) => _stateService.setPublicUserPickerEnabled(enabled),
      );

      _httpServer.setEndpointAliases(
        lanAlias: await _stateService.getLanServerAlias(),
        tailscaleAlias: await _stateService.getTailscaleServerAlias(),
      );
      _httpServer.setOnEndpointAliasesChanged(
        ({String? lanAlias, String? tailscaleAlias}) =>
            _stateService.setEndpointAliases(
          lanAlias: lanAlias,
          tailscaleAlias: tailscaleAlias,
        ),
      );

      // X-Forwarded-For stays untrusted unless the owner explicitly says a
      // reverse proxy they control fronts this server.
      _httpServer.setTrustProxyHeaders(
        _featureFlagService.loadTrustProxyHeadersFromEnvironment(),
      );
      _httpServer.setPublicOrigin(_containerEnvironment.publicOriginOverride);
      _configureMetadataCache(featureFlags);

      final isPi = _runtimePolicy.isRaspberryPi();
      final isPi5 = isPi && await _runtimePolicy.isRaspberryPi5();

      _lifecycleService.setupSignalHandlers();

      if (isServerMode) {
        await _daemonService.saveServerPid(pid);
        print('Server PID: $pid');
      }

      await _configureWebAssets();
      _configureNetworkCallbacks();
      _setupCallbacks.register();
      _hostControls.register();

      if (isSetupMode) {
        _httpServer.setTransitionToBackgroundCallback(
          () => _daemonTransitionService.transitionToBackground(
            serverPort: _serverPort,
          ),
        );
      } else if (isServerMode) {
        _httpServer.setTransitionToBackgroundCallback(
          buildServerModeTransitionResponse,
        );
      }

      await _httpServer.initializeAuth(
        usersFilePath: CliStateService.getUsersFilePath(),
        sessionsFilePath: CliStateService.getSessionsFilePath(),
      );

      final cachePolicy = await _configureRuntimeLimits(
        isPi: isPi,
        isPi5: isPi5,
      );

      _httpServer.setContainerized(_containerEnvironment.isContainerized);

      final advertisedIp = await _startHttpServer(
        port: port,
        allowPortFallback: allowPortFallback,
      );
      print('✓ HTTP server started successfully');
      print(
          '✓ Server accessible at: http://$advertisedIp:$_advertisedServerPort');

      if (ServerWatchdogIsolate.shouldEnable(
        isServerMode: isServerMode,
        isSupervised: isSupervised,
      )) {
        final activeBindHost = await _stateService.getBindHost();
        watchdog = ServerWatchdogIsolate(
          port: _serverPort,
          host: activeBindHost,
        );
        await watchdog.start();
      }

      if (!_containerEnvironment.updateChecksDisabled) {
        _httpServer.startPeriodicUpdateChecks(
          onUpdateAvailable: (info) {
            final hint = _containerEnvironment.isContainerized
                ? 'Run: docker compose pull && docker compose up -d'
                : 'Download: ${info.releaseUrl}';
            print(
              'ℹ Ariami Server v${info.latestVersion} is available '
              '(running v${info.currentVersion}). $hint',
            );
          },
        );
      }

      // Advertised: this drives the setup URLs printed for the operator. The
      // browser auto-open behind it needs a display session, which a
      // port-remapped container does not have.
      await notifyHttpServerReady(onHttpServerReady, _advertisedServerPort);

      await _mediaServicesConfigurator.configure(
        isPi: isPi,
        isPi5: isPi5,
        cachePolicy: cachePolicy,
        transcodeSlotsSnapshot:
            await _setupCallbacks.getTranscodeSlotsSnapshot(),
      );

      if (!isSetupMode) {
        await _setupCallbacks.startInitialScanIfConfigured();
      }

      await _printRunningBanner(
        isSetupMode: isSetupMode,
        isServerMode: isServerMode,
      );

      await _lifecycleService.waitForShutdown();
      watchdog?.stop();
      await _lifecycleService.shutdown();
    } catch (e, stackTrace) {
      watchdog?.stop();
      stderr.writeln('');
      stderr.writeln('ERROR: Ariami server failed to start');
      final cause = _formatStartupError(e);
      if (cause.isNotEmpty) {
        stderr.writeln(cause);
      }
      if (verbose) {
        stderr.writeln('Stack trace: $stackTrace');
      }
      stderr.writeln('');

      try {
        await _httpServer.stop();
      } catch (_) {
        // Ignore cleanup errors.
      }

      rethrow;
    }
  }

  void _configureMetadataCache(AriamiFeatureFlags featureFlags) {
    final cachePath = CliStateService.getMetadataCacheFilePath();
    _httpServer.libraryManager.setCachePath(cachePath);

    if (featureFlags.enableV2Api &&
        _httpServer.libraryManager.createCatalogRepository() == null) {
      throw StateError(
        'Invalid startup configuration: enableV2Api=true requires catalog '
        'repository availability. Failed to initialize catalog at $cachePath.',
      );
    }
  }

  Future<void> _configureWebAssets() async {
    final webAssets = await _webAssetsResolver.resolve();
    if (!webAssets.found) {
      _webAssetsResolver.printNotFoundError(webAssets);
      throw StateError('Web UI assets not found');
    }
    _httpServer.setWebAssetsPath(webAssets.path!);

    final scriptUri = Platform.script;
    final playerResolution = await _webPlayerAssetsResolver.resolve(
      scriptPath: scriptUri.scheme == 'file' ? scriptUri.toFilePath() : null,
    );
    if (playerResolution.found) {
      _httpServer.setWebPlayerAssetsPath(playerResolution.path!);
      _webPlayerEnabled = true;
    } else {
      _webPlayerEnabled = false;
    }
  }

  void _configureNetworkCallbacks() {
    _httpServer.setTailscaleStatusCallback(() => _tailscaleService.getStatus());
    _httpServer.setEndpointDiscoveryCallback(() async {
      final bindHost = await _stateService.getBindHost();
      return (await _resolveAdvertisedEndpoints(bindHost)).networkEndpoints;
    });
  }

  Future<CachePolicy> _configureRuntimeLimits({
    required bool isPi,
    required bool isPi5,
  }) async {
    final musicPath = await _stateService.getMusicFolderPath();
    final musicStorageType = isPi
        ? await _runtimePolicy.detectStorageType(musicPath)
        : StorageType.unknown;
    final stateStorageType = isPi
        ? await _runtimePolicy.detectStorageType(CliStateService.getConfigDir())
        : StorageType.unknown;
    final storageProfile = selectStorageProfile(
      isPi: isPi,
      musicStorageType: musicStorageType,
      stateStorageType: stateStorageType,
      override: Platform.environment['ARIAMI_STORAGE_PROFILE'],
    );
    final limits = _runtimePolicy.selectDownloadLimits(
      isPi: isPi,
      isPi5: isPi5,
      storageType: musicStorageType,
    );
    final cachePolicy = selectCachePolicy(
      isPi: isPi,
      isPi5: isPi5,
      storageProfile: storageProfile,
    );
    _httpServer.setDownloadLimits(
      maxConcurrent: limits.maxConcurrent,
      maxQueue: limits.maxQueue,
      maxConcurrentPerUser: limits.maxConcurrentPerUser,
      maxQueuePerUser: limits.maxQueuePerUser,
    );
    print('Storage profile: ${storageProfile.name} '
        '(music=${musicStorageType.name}, state=${stateStorageType.name})');
    return cachePolicy;
  }

  Future<String> _startHttpServer({
    required int port,
    required bool allowPortFallback,
  }) async {
    final bindHost = await _stateService.getBindHost();
    final endpoints = await _resolveAdvertisedEndpoints(bindHost);
    final savedPort = await _stateService.getServerPort();

    print('Starting HTTP server on $bindHost (preferred port: $port)...');
    final networkingHint = buildContainerNetworkingHint(
      isContainerized: _containerEnvironment.isContainerized,
      detectedLanHost: endpoints.detectedLanHost,
      hasAdvertisedHostOverride: _containerEnvironment.hasAnyAdvertisedOverride,
    );
    if (networkingHint != null) {
      print('Hint: $networkingHint');
    }
    final invalidAdvertisedPort =
        _containerEnvironment.invalidAdvertisedPortValue;
    if (invalidAdvertisedPort != null) {
      print('Ignoring ARIAMI_ADVERTISED_PORT="$invalidAdvertisedPort": '
          'expected a port number between 1 and 65535.');
    }
    // Before start(): LAN discovery answers from inside it, and must give
    // clients the same port the QR code does.
    _httpServer.setAdvertisedPort(endpoints.advertisedPort);
    _serverPort = await _httpServer.startWithPortFallback(
      advertisedIp: endpoints.advertisedIp,
      tailscaleIp: endpoints.tailscaleIp,
      lanIp: endpoints.lanIp,
      bindAddress: bindHost,
      preferredPort: port,
      savedPort: savedPort,
      allowFallback: allowPortFallback,
    );
    await _stateService.setServerPort(_serverPort);

    final attemptedPort =
        _httpServer.getServerInfo()['attemptedPort'] as int? ?? port;
    final fallbackMessage = ServerPortPolicy.formatFallbackMessage(
      attemptedPort: attemptedPort,
      actualPort: _serverPort,
    );
    if (fallbackMessage != null) {
      print('');
      print(fallbackMessage);
      // With an advertised-port override the bind port moved but what clients
      // connect on did not, so the QR code is still valid.
      if (endpoints.advertisedPort == null) {
        print(
            'Rescan the QR code if you previously connected on port $attemptedPort.');
      }
      print('');
    }

    return endpoints.advertisedIp;
  }

  Future<void> _printRunningBanner({
    required bool isSetupMode,
    required bool isServerMode,
  }) async {
    final bindHost = await _stateService.getBindHost();
    final endpoints = await _resolveAdvertisedEndpoints(bindHost);
    final musicDir = await _stateService.getMusicFolderPath();
    final musicDirExists = musicDir != null &&
        musicDir.isNotEmpty &&
        await Directory(musicDir).exists();
    final auth = await readAuthSummary();
    final setupComplete = !isSetupMode && await _stateService.isSetupComplete();

    print('');
    for (final line in StartupSummary.buildBanner(
      version: kAriamiVersion,
      modeLabel: isServerMode ? 'background' : 'foreground',
      port: _advertisedServerPort,
      bindHost: bindHost,
      lanIp: endpoints.lanIp,
      tailscaleIp: endpoints.tailscaleIp,
      dataDir: CliStateService.getConfigDir(),
      musicDir: musicDir,
      musicDirExists: musicDirExists,
      accountCount: auth.accountCount,
      hasOwnerAccount: auth.hasOwnerAccount,
      setupComplete: setupComplete,
      webPlayerEnabled: _webPlayerEnabled,
      pid: isServerMode ? pid : null,
    )) {
      print(line);
    }
    print('');

    _printOwnerBootstrapCodeIfNeeded();
  }

  /// Until an owner account exists, creating one from another device (the
  /// web dashboard opened remotely on a headless install) requires this
  /// one-time code. Printing it here — and only here, on the server's own
  /// console — is what proves local access to the machine.
  void _printOwnerBootstrapCodeIfNeeded() {
    final code = _httpServer.getOrCreateOwnerBootstrapCode();
    if (code == null) {
      return;
    }
    final grouped = '${code.substring(0, 4)}-${code.substring(4)}';
    print('No owner account exists yet.');
    print('First-time setup code: $grouped');
    print('Enter it in the dashboard when creating the owner account '
        'from another device (not needed on this machine).');
    print('');
  }

  Future<_AdvertisedEndpoints> _resolveAdvertisedEndpoints(
      String bindHost) async {
    final detectedTailscaleIp = await _tailscaleService.getTailscaleIp();
    final detectedLanIp = await _tailscaleService.getLanIp();
    final endpoints = resolveAdvertisedEndpoints(
      bindHost: bindHost,
      detectedTailscaleHost: detectedTailscaleIp,
      detectedLanHost: detectedLanIp,
      advertisedHostOverride: _containerEnvironment.advertisedHostOverride,
      advertisedLanHostOverride:
          _containerEnvironment.advertisedLanHostOverride,
      advertisedTailscaleHostOverride:
          _containerEnvironment.advertisedTailscaleHostOverride,
    );

    return _AdvertisedEndpoints(
      advertisedIp: endpoints.advertisedIp!,
      lanIp: endpoints.lanIp,
      tailscaleIp: endpoints.tailscaleIp,
      advertisedPort: _containerEnvironment.advertisedPortOverride,
      detectedLanHost: detectedLanIp,
    );
  }

  String _formatStartupError(Object error) {
    if (error is PortBindingException) {
      return error.toString();
    }

    if (error is CorruptUserStoreException) {
      return error.toString();
    }

    if (error is StateError && error.message == 'Web UI assets not found') {
      return 'Web UI assets were not found. See the guidance above.';
    }

    if (error is FileSystemException && _isPermissionDenied(error)) {
      return 'Permission denied while accessing Ariami data. Check permissions '
          'on ${CliStateService.getConfigDir()} and the ARIAMI_DATA_DIR '
          'environment variable.';
    }

    return 'Cause: $error';
  }

  bool _isPermissionDenied(FileSystemException error) {
    final osError = error.osError;
    if (osError != null && osError.errorCode == 13) {
      return true;
    }
    return error.message.toLowerCase().contains('permission denied');
  }
}

class _AdvertisedEndpoints {
  const _AdvertisedEndpoints({
    required this.advertisedIp,
    required this.lanIp,
    required this.tailscaleIp,
    this.advertisedPort,
    this.detectedLanHost,
  });

  final String advertisedIp;
  final String? lanIp;
  final String? tailscaleIp;
  final String? detectedLanHost;

  /// Port clients connect on when it differs from the bound port. Null means
  /// the bound port is reachable as-is.
  final int? advertisedPort;

  NetworkEndpoints get networkEndpoints => NetworkEndpoints(
        advertisedIp: advertisedIp,
        lanIp: lanIp,
        tailscaleIp: tailscaleIp,
      );
}
