part of '../http_server.dart';

class _ServerInfoAuthSnapshot {
  const _ServerInfoAuthSnapshot({
    required this.hasUsers,
    required this.registeredUsers,
  });

  final bool hasUsers;
  final int registeredUsers;
}

extension AriamiHttpServerLifecycleMethods on AriamiHttpServer {
  bool get isRunning => _server != null;

  void setWebAssetsPath(String? path) {
    _webAssetsPath = path;
  }

  void setWebPlayerAssetsPath(String? path) {
    _webPlayerAssetsPath = path;
  }

  /// Set the transcoding service for quality-based streaming.
  ///
  /// Must be called before streaming at non-high quality levels.
  /// The transcoding service handles Sonic-based transcoding and caching.
  void setTranscodingService(TranscodingService service) {
    _transcodingService = service;
    _libraryManager.setBusyCheck(() => _transcodingService?.isBusy ?? false);
  }

  /// Set the artwork service for thumbnail generation.
  ///
  /// Must be called before requesting thumbnails.
  /// The artwork service handles FFmpeg-based resizing and caching.
  void setArtworkService(ArtworkService service) {
    _artworkService = service;
    _libraryManager.setArtworkPrecomputeService(service);
  }

  /// Set callback for getting Tailscale status (optional).
  void setTailscaleStatusCallback(
      Future<Map<String, dynamic>> Function() callback) {
    _tailscaleStatusCallback = callback;
  }

  /// Set callback for periodic Tailscale/LAN endpoint discovery.
  void setEndpointDiscoveryCallback(
      Future<NetworkEndpoints> Function() callback) {
    _endpointDiscoveryCallback = callback;
    _ensureEndpointMonitor();
  }

  /// Remove the endpoint discovery callback and discard the monitor.
  ///
  /// The server is a singleton and stop() deliberately keeps the callback so
  /// hosts can restart without re-registering; callers that need a clean
  /// slate (tests, host teardown) clear it explicitly, otherwise the next
  /// start() re-probes with the stale callback and overwrites endpoints.
  void clearEndpointDiscoveryCallback() {
    _endpointDiscoveryCallback = null;
    _endpointMonitor?.stop();
    _endpointMonitor = null;
  }

  Stream<Map<String, dynamic>> get onEndpointsChanged =>
      _endpointsChangedController.stream;

  /// Update advertised endpoints without restarting the HTTP listener.
  ///
  /// Returns true when stored endpoint values changed.
  bool updateAdvertisedEndpoints({
    String? advertisedIp,
    String? tailscaleIp,
    String? lanIp,
  }) {
    final previousTailscale = _tailscaleIp;
    final previousLan = _lanIp;
    final previousAdvertised = _advertisedIp;

    _tailscaleIp = tailscaleIp;
    _lanIp = lanIp;
    _advertisedIp = advertisedIp ?? tailscaleIp ?? lanIp ?? _advertisedIp;

    if (previousTailscale == _tailscaleIp &&
        previousLan == _lanIp &&
        previousAdvertised == _advertisedIp) {
      return false;
    }

    print(
      '[HttpServer] Endpoints updated: tailscale=$_tailscaleIp lan=$_lanIp advertised=$_advertisedIp',
    );
    if (previousLan != _lanIp && _server != null) {
      unawaited(_discoveryResponder.refreshInterfaces());
    }
    if (!_endpointsChangedController.isClosed) {
      _endpointsChangedController.add(getServerInfo());
    }
    return true;
  }

  /// Immediately re-run endpoint discovery instead of waiting for the poller.
  Future<Map<String, dynamic>> refreshAdvertisedEndpoints() async {
    final callback = _endpointDiscoveryCallback;
    if (callback == null) {
      return getServerInfo();
    }

    final endpoints = await callback();
    updateAdvertisedEndpoints(
      advertisedIp: endpoints.advertisedIp,
      tailscaleIp: endpoints.tailscaleIp,
      lanIp: endpoints.lanIp,
    );
    return getServerInfo();
  }

  void _ensureEndpointMonitor() {
    final callback = _endpointDiscoveryCallback;
    if (callback == null) {
      return;
    }

    _endpointMonitor ??= NetworkEndpointMonitor(
      onChanged: (endpoints) {
        updateAdvertisedEndpoints(
          advertisedIp: endpoints.advertisedIp,
          tailscaleIp: endpoints.tailscaleIp,
          lanIp: endpoints.lanIp,
        );
      },
    );
    _endpointMonitor!.setDiscoveryCallback(callback);

    if (_server != null) {
      _endpointMonitor!.start();
    }
  }

  void _stopEndpointMonitor() {
    _endpointMonitor?.stop();
  }

  /// Set setup operation callbacks (optional).
  void setSetupCallbacks({
    Future<String?> Function()? getConfiguredMusicFolderPath,
    Future<bool> Function(String)? setMusicFolder,
    Future<bool> Function()? startScan,
    Future<Map<String, dynamic>> Function()? getScanStatus,
    Future<bool> Function()? markSetupComplete,
    Future<bool> Function()? getSetupStatus,
  }) {
    _getConfiguredMusicFolderPathCallback = getConfiguredMusicFolderPath;
    _setMusicFolderCallback = setMusicFolder;
    _startScanCallback = startScan;
    _getScanStatusCallback = getScanStatus;
    _markSetupCompleteCallback = markSetupComplete;
    _getSetupStatusCallback = getSetupStatus;
  }

  /// Set callback for transitioning from foreground to background mode (CLI use)
  void setTransitionToBackgroundCallback(
      Future<Map<String, dynamic>> Function() callback) {
    _transitionToBackgroundCallback = callback;
  }

  /// Set callbacks for transcode slot configuration (CLI use).
  void setTranscodeSlotsCallbacks({
    Future<TranscodeSlotsSnapshot> Function()? getSnapshot,
    Future<TranscodeSlotsSnapshot> Function(int? slots)? setOverride,
  }) {
    _getTranscodeSlotsSnapshotCallback = getSnapshot;
    _setTranscodeSlotsOverrideCallback = setOverride;
  }

  /// Set callbacks for host-level controls exposed to the web dashboard:
  /// the configured music folder, start-at-boot, and self-reset (CLI use).
  ///
  /// Hosts that leave these unset (Ariami Desktop) answer the matching
  /// endpoints with `NOT_CONFIGURED` rather than exposing the controls.
  void setHostControlCallbacks({
    Future<HostControlsSnapshot> Function()? getSnapshot,
    Future<HostControlsSnapshot> Function(bool enabled)? setAutostartEnabled,
    Future<HostResetOutcome> Function(ResetScope scope)? reset,
  }) {
    _getHostControlsCallback = getSnapshot;
    _setAutostartCallback = setAutostartEnabled;
    _resetHostCallback = reset;
  }

  /// Initialize auth services for multi-user support.
  /// Must be called before server start if auth is needed.
  ///
  /// Parameters:
  /// - [usersFilePath]: Path to the users JSON file
  /// - [sessionsFilePath]: Path to the sessions JSON file
  Future<void> initializeAuth({
    required String usersFilePath,
    required String sessionsFilePath,
    bool forceReinitialize = false,
  }) async {
    if (forceReinitialize) {
      _authService.resetForTesting();
      _deviceNameStore.resetForTesting();
      _pinnedItemStore?.close();
      _pinnedItemStore = null;
      _hiddenItemStore?.close();
      _hiddenItemStore = null;
      _curationStore?.close();
      _curationStore = null;
      _playlistEditStore?.close();
      _playlistEditStore = null;
      _playlistImageStore?.close();
      _playlistImageStore = null;
      _artistImageStore?.close();
      _artistImageStore = null;
      _licenseFileStore?.close();
      _licenseFileStore = null;
      _householdMusicDiscoveryStore?.close();
      _householdMusicDiscoveryStore = null;
      _userAvatarsDirectoryPath = null;
      _degradedStores.clear();
    }

    await _authService.initialize(usersFilePath, sessionsFilePath);
    _userAvatarsDirectoryPath =
        p.join(File(usersFilePath).parent.path, 'user_avatars');

    // Custom device display names live beside the auth stores. Losing them is
    // cosmetic (devices fall back to their reported names), so failure here
    // must never block startup.
    try {
      final deviceNamesPath =
          '${File(usersFilePath).parent.path}/device_names.json';
      await _deviceNameStore.initialize(deviceNamesPath);
      _degradedStores.remove('device_names');
    } catch (e) {
      _degradedStores.add('device_names');
      print('[HttpServer] Device name store unavailable: $e');
    }
    _connectHub.onDeviceRenamed = _handleDeviceRenamed;

    // Listening stats live next to the auth stores, keyed per user account.
    // Failure here must never block auth/startup: stats endpoints will report
    // 503 until the store becomes available.
    try {
      final statsDbPath =
          '${File(usersFilePath).parent.path}/listening_stats.db';
      final store = _listeningStatsStore ??
          ListeningStatsStore(
            databasePath: statsDbPath,
            isLiveSong: (songId) =>
                _libraryManager.getSongFilePath(songId) != null,
          );
      store.initialize();
      _listeningStatsStore = store;
      _degradedStores.remove('listening_stats');
    } catch (e) {
      _degradedStores.add('listening_stats');
      print('[HttpServer] Listening stats store unavailable: $e');
    }

    // Pins are durable account data and live beside the auth stores. A schema
    // creation here is the migration for existing Ariami installations.
    try {
      final pinsDbPath = '${File(usersFilePath).parent.path}/pinned_items.db';
      final store =
          _pinnedItemStore ?? PinnedItemStore(databasePath: pinsDbPath);
      store.initialize();
      _pinnedItemStore = store;
      _degradedStores.remove('pinned_items');
    } catch (e) {
      _degradedStores.add('pinned_items');
      print('[HttpServer] Pinned items store unavailable: $e');
    }

    // Hidden items are durable account data and live beside the auth stores.
    // A schema creation here is the migration for existing installations.
    try {
      final hiddenDbPath = '${File(usersFilePath).parent.path}/hidden_items.db';
      final store =
          _hiddenItemStore ?? HiddenItemStore(databasePath: hiddenDbPath);
      store.initialize();
      _hiddenItemStore = store;
      _degradedStores.remove('hidden_items');
    } catch (e) {
      _degradedStores.add('hidden_items');
      print('[HttpServer] Hidden items store unavailable: $e');
    }

    try {
      final curationDbPath =
          '${File(usersFilePath).parent.path}/${ServerDataLayout.userLibraryCurationDbFileName}';
      final store = _curationStore ??
          UserLibraryCurationStore(databasePath: curationDbPath);
      store.initialize();
      if (_hiddenItemStore != null && _hiddenItemStore!.isInitialized) {
        store.migrateFromHiddenItems(
          _hiddenItemStore!,
          isAdminUser: _authService.isAdminUser,
        );
      }
      _curationStore = store;
      _degradedStores.remove('library_curation');
    } catch (e) {
      _degradedStores.add('library_curation');
      print('[HttpServer] Library curation store unavailable: $e');
    }

    // Playlist edits are durable account data and live beside the auth stores.
    // They overlay folder-derived playlists without mutating the catalog.
    try {
      final playlistEditsDbPath =
          '${File(usersFilePath).parent.path}/playlist_edits.db';
      final store = _playlistEditStore ??
          PlaylistEditStore(databasePath: playlistEditsDbPath);
      store.initialize();
      _playlistEditStore = store;
      _degradedStores.remove('playlist_edits');
    } catch (e) {
      _degradedStores.add('playlist_edits');
      print('[HttpServer] Playlist edit store unavailable: $e');
    }

    // Custom playlist cover images are durable account data too; they overlay
    // the folder-derived playlists (and created playlists) with a per-user
    // picture without touching the catalog.
    try {
      final playlistImagesDbPath =
          '${File(usersFilePath).parent.path}/playlist_images.db';
      final store = _playlistImageStore ??
          PlaylistImageStore(databasePath: playlistImagesDbPath);
      store.initialize();
      _playlistImageStore = store;
      _degradedStores.remove('playlist_images');
    } catch (e) {
      _degradedStores.add('playlist_images');
      print('[HttpServer] Playlist image store unavailable: $e');
    }

    // Custom artist photos are durable account data too; they overlay
    // artist pages and avatars across all connected devices.
    try {
      final artistImagesDbPath =
          '${File(usersFilePath).parent.path}/artist_images.db';
      final store = _artistImageStore ??
          ArtistImageStore(databasePath: artistImagesDbPath);
      store.initialize();
      _artistImageStore = store;
      _degradedStores.remove('artist_images');
    } catch (e) {
      _degradedStores.add('artist_images');
      print('[HttpServer] Artist image store unavailable: $e');
    }

    // A client-uploaded license file is durable household data kept beside
    // the auth stores. The server never inspects it — clients verify it —
    // so failure here must never block startup.
    try {
      final licenseFilePath =
          '${File(usersFilePath).parent.path}/client_license.txt';
      final store =
          _licenseFileStore ?? LicenseFileStore(filePath: licenseFilePath);
      store.initialize();
      _licenseFileStore = store;
      _degradedStores.remove('client_license');
    } catch (e) {
      _degradedStores.add('client_license');
      print('[HttpServer] License file store unavailable: $e');
    }

    // The Last.fm API key is household configuration fetched by signed-in
    // clients. It lives beside auth data and never includes the API secret.
    try {
      final configPath =
          '${File(usersFilePath).parent.path}/music_discovery.json';
      final store = _householdMusicDiscoveryStore ??
          HouseholdMusicDiscoveryStore(filePath: configPath);
      store.initialize();
      _householdMusicDiscoveryStore = store;
      _degradedStores.remove('music_discovery');
    } catch (e) {
      _degradedStores.add('music_discovery');
      print('[HttpServer] Music discovery config store unavailable: $e');
    }

    // Shrink images stored before uploads were normalised. Best-effort and
    // in the background so it never delays startup.
    unawaited(_normalizeStoredImages());

    _streamTracker.initialize();

    updateAuthMode();

    print(
        '[HttpServer] Auth services initialized - users: $usersFilePath, sessions: $sessionsFilePath');
  }

  /// Start the HTTP server
  ///
  /// Parameters:
  /// - [advertisedIp]: The IP to show in QR code (Tailscale or LAN IP)
  /// - [bindAddress]: The address to bind to (default: '0.0.0.0' for all interfaces)
  /// - [port]: The port to listen on (default: 8080)
  Future<void> start({
    required String advertisedIp,
    String? tailscaleIp,
    String? lanIp,
    String bindAddress = '0.0.0.0',
    int port = 8080,
  }) async {
    if (_server != null) {
      _advertisedIp = advertisedIp;
      _tailscaleIp = tailscaleIp;
      _lanIp = lanIp;
      _port = port;
      print(
          'Ariami Server already running on http://$_advertisedIp:$_advertisedPort');
      return;
    }
    _advertisedIp = advertisedIp;
    _tailscaleIp = tailscaleIp;
    _lanIp = lanIp;
    _port = port;

    _validateFeatureFlagInvariantsOrThrow();

    _registerLibraryListeners();

    final router = _buildRouter();

    var cascade = Cascade().add(router.call); // API routes have priority
    if (_webPlayerAssetsPath != null) {
      cascade = cascade.add(_createWebPlayerStaticHandler());
    }
    final Handler cascadeHandler = cascade
        .add(_webAssetsPath != null
            ? _createStaticHandler()
            : (_webPlayerAssetsPath != null
                ? _createRootToWebPlayerRedirectHandler()
                : _notFoundHandler()))
        .handler;

    final handler = const Pipeline()
        .addMiddleware(_redactingRequestLogger())
        .addMiddleware(_bodyLimitMiddleware())
        .addMiddleware(_corsMiddleware())
        .addMiddleware(gzipJsonResponses())
        .addMiddleware(_authRateLimitMiddleware())
        .addMiddleware(_authMiddleware())
        .addMiddleware(_connectionTrackingMiddleware())
        .addMiddleware(_metricsMiddleware())
        .addMiddleware(_errorMiddleware())
        .addHandler(cascadeHandler);

    try {
      _server = await shelf_io.serve(
        handler,
        bindAddress,
        port,
      );
      // Port 0 asks the operating system to choose an available ephemeral
      // port. Store the actual bound port so server-info, discovery, and
      // callers all observe the listening endpoint rather than 0.
      _port = _server!.port;
      print('Ariami Server started on http://$bindAddress:$_port');
      print('Advertised IP for QR code: $advertisedIp');
      if (_webAssetsPath != null) {
        print('Serving web UI from: $_webAssetsPath');
      }
      if (_webPlayerAssetsPath != null) {
        print('Serving web player from: $_webPlayerAssetsPath');
      }
      _metricsService.start();
      if (_tailscaleIp != null && _tailscaleIp!.isNotEmpty) {
        _tailscalePathDiagnostics.start();
      }

      _startCleanupTimer();
      _libraryManager.resumeMusicAvailabilityMonitoring();
      _ensureEndpointMonitor();
      unawaited(_startDiscoveryResponder());
    } catch (e) {
      print('Failed to start server: $e');
      rethrow;
    }
  }

  /// Start the HTTP server, trying [preferredPort] first and scanning 8080–8099
  /// when [allowFallback] is true.
  ///
  /// Returns the port the server is listening on.
  Future<int> startWithPortFallback({
    required String advertisedIp,
    String? tailscaleIp,
    String? lanIp,
    String bindAddress = '0.0.0.0',
    required int preferredPort,
    int? savedPort,
    bool allowFallback = true,
  }) async {
    if (_server != null) {
      await start(
        advertisedIp: advertisedIp,
        tailscaleIp: tailscaleIp,
        lanIp: lanIp,
        bindAddress: bindAddress,
        port: _port,
      );
      return _port;
    }

    final candidates = ServerPortPolicy.buildCandidates(
      preferredPort: preferredPort,
      savedPort: savedPort,
      allowFallback: allowFallback,
    );
    if (candidates.isEmpty) {
      throw PortBindingException(
        preferredPort: preferredPort,
        candidates: candidates,
        explicitPort: !allowFallback,
      );
    }

    final attemptedPort = candidates.first;
    for (final candidate in candidates) {
      try {
        await start(
          advertisedIp: advertisedIp,
          tailscaleIp: tailscaleIp,
          lanIp: lanIp,
          bindAddress: bindAddress,
          port: candidate,
        );
        _attemptedPort = attemptedPort;
        _portFallbackUsed = candidate != attemptedPort;
        return candidate;
      } catch (e) {
        if (ServerPortPolicy.isAddressInUseError(e)) {
          continue;
        }
        rethrow;
      }
    }

    throw PortBindingException(
      preferredPort: preferredPort,
      candidates: candidates,
      explicitPort: !allowFallback,
    );
  }

  void _registerLibraryListeners() {
    if (_libraryListenersRegistered) return;

    _scanCompleteListener = () {
      unawaited(_pruneOwnedWishlistItems());
      final reason = _libraryManager.isScanning ? 'scan_complete' : 'fs_change';
      _broadcastLibraryUpdated(syncReason: reason);
    };
    _durationsReadyListener = () {
      _broadcastLibraryUpdated(syncReason: 'durations_ready');
    };

    _libraryManager.addScanCompleteListener(_scanCompleteListener!);
    _libraryManager.addDurationsReadyListener(_durationsReadyListener!);
    _libraryListenersRegistered = true;
  }

  void _broadcastLibraryUpdated({String? syncReason}) {
    final library = _libraryManager.library;
    notifyLibraryUpdated(
      albumCount: library?.totalAlbums ?? 0,
      songCount: library?.totalSongs ?? 0,
    );

    if (syncReason != null) {
      notifySyncTokenAdvanced(
        latestToken: _libraryManager.latestToken,
        reason: syncReason,
      );
    }
  }

  /// Opt out of the LAN discovery responder (UDP beacon + mDNS). Call
  /// before [start]; discovery is on by default for every server host.
  void setDiscoveryResponderEnabled(bool enabled) {
    _discoveryResponderEnabled = enabled;
  }

  /// Starts the discovery responder for the port the server bound. Never
  /// throws: discovery is strictly best-effort.
  Future<void> _startDiscoveryResponder() async {
    if (!_discoveryResponderEnabled) return;
    try {
      await _discoveryResponder.start(
        httpPort: _advertisedPort,
        serviceName: Platform.localHostname,
        version: kAriamiVersion,
      );
    } catch (e) {
      print('[Discovery] Responder failed to start: $e');
    }
  }

  Future<void> stop() async {
    _libraryManager.stopMusicAvailabilityMonitoring();
    _stopEndpointMonitor();
    stopPeriodicUpdateChecks();
    _serverUpdateInfo = null;
    _lastLoggedUpdateVersion = null;
    _isContainerized = false;
    try {
      await _discoveryResponder.stop();
    } catch (e) {
      print('[Discovery] Responder failed to stop: $e');
    }
    await _server?.close(force: true);
    _server = null;

    _connectionManager.clearAll();
    // The hub owns a periodic sweep and per-session timers; without this they
    // outlive the server instance and keep firing against a dead hub when the
    // desktop stops and restarts its server in-process.
    _connectHub.dispose();

    // Ask every WebSocket to close at once. Awaiting these sequentially lets
    // one unresponsive peer consume the platform socket timeout before the
    // next close even starts; the desktop player and dashboard commonly own
    // multiple local sockets, turning that into a 30-60 second app quit.
    //
    // Give peers a short graceful window, then continue teardown. A timed-out
    // close has still sent its close frame, and the process/server teardown
    // below releases the remaining transport resources.
    final clients = List<WebSocketChannel>.of(_webSocketClients);
    if (clients.isNotEmpty) {
      final closeOperations = clients.map((client) async {
        try {
          await client.sink.close(
            4000,
            'Ariami server is stopping',
          );
        } catch (_) {
          // The connection may already have disappeared during shutdown.
        }
      });
      try {
        await Future.wait(closeOperations).timeout(
          AriamiHttpServer._webSocketShutdownGrace,
        );
      } on TimeoutException {
        print(
          'WebSocket shutdown exceeded '
          '${AriamiHttpServer._webSocketShutdownGrace.inSeconds}s; '
          'continuing server teardown',
        );
      }
    }
    _webSocketClients.clear();
    _webSocketSessionTokens.clear();
    _metricsService.stop();
    _tailscalePathDiagnostics.stop();
    _inFlightDownloadTranscodesByUser.clear();
    _authEndpointAttempts.clear();
    _registrationTokens.clear();
    _ownerBootstrapCode = null;
    for (final pending in _pendingWebSockets.values) {
      pending.timeout.cancel();
    }
    _pendingWebSockets.clear();
    _pendingWebSocketCountByIp.clear();
    // Back to the (privacy-preserving) default across restarts: hosts
    // re-apply the owner's persisted account-picker choice on every start.
    _publicUserPickerEnabled = false;
    _streamTracker.dispose();
    _musicBrainzClient?.close();
    _musicBrainzClient = null;

    print('Ariami Server stopped');
  }

  /// Get server info for QR code generation.
  ///
  /// Public `/api/server-info` must not include registration tokens. Local
  /// desktop/dashboard QR flows opt in so scanning the QR becomes the
  /// capability to create a non-admin mobile account.
  Map<String, dynamic> getServerInfo({bool includeRegistrationToken = false}) {
    final authSnapshot = _getAuthSnapshotForServerInfo();
    final info = {
      'server': _advertisedIp ?? _tailscaleIp,
      'lanServer': _lanIp,
      if (_lanServerAlias != null) 'lanServerAlias': _lanServerAlias,
      'tailscaleServer': _tailscaleIp,
      if (_tailscaleServerAlias != null)
        'tailscaleServerAlias': _tailscaleServerAlias,
      if (_publicOrigin != null) 'publicOrigin': _publicOrigin,
      // Advertised, not bound: clients connect through whatever port remap
      // sits in front of us. `attemptedPort`/`portFallbackUsed` stay bind-side
      // diagnostics — they describe which port we managed to listen on.
      'port': _advertisedPort,
      'attemptedPort': _attemptedPort ?? _port,
      'portFallbackUsed': _portFallbackUsed,
      'name': Platform.localHostname,
      'version': kAriamiVersion,
      'isContainerized': _isContainerized,
      if (_serverUpdateInfo != null)
        'serverUpdate': _serverUpdateInfo!.toJson(),
      'authRequired': _authRequired,
      'legacyMode': _legacyMode,
      'supportsListeningSourceReset': true,
      'webPlayerEnabled': _webPlayerAssetsPath != null,
      'hasUsers': authSnapshot.hasUsers,
      'registeredUsers': authSnapshot.registeredUsers,
      'downloadLimits': {
        'maxConcurrent': _maxConcurrentDownloads,
        'maxQueue': _maxDownloadQueue,
        'maxConcurrentPerUser': _maxConcurrentDownloadsPerUser,
        'maxQueuePerUser': _maxDownloadQueuePerUser,
      },
    };
    if (includeRegistrationToken) {
      info.addAll(_createRegistrationTokenPayload());
    }
    return info;
  }

  Map<String, dynamic> _createRegistrationTokenPayload() {
    _purgeExpiredRegistrationTokens();
    final token = _generateRegistrationTokenValue();
    final expiresAt =
        DateTime.now().toUtc().add(AriamiHttpServer._registrationTokenTtl);
    _registrationTokens[token] = expiresAt;
    return {
      'registrationToken': token,
      'registrationTokenExpiresAt': expiresAt.toIso8601String(),
    };
  }

  /// Mint a short, single-use invite code for manual-entry registration.
  ///
  /// Public entry point for the in-process desktop app (which holds the server
  /// instance directly, with no HTTP round-trip). Returns `{ inviteCode,
  /// expiresAt }`.
  Map<String, dynamic> createInviteCode() => _createInviteCodePayload();

  /// Mint a short, single-use invite code for manual-entry registration.
  ///
  /// Stored in the same [_registrationTokens] map (same 10-min TTL, same
  /// single-use consumption on register) so it validates through the identical
  /// path as a QR registration token.
  Map<String, dynamic> _createInviteCodePayload() {
    _purgeExpiredRegistrationTokens();
    final code = _generateInviteCodeValue();
    final expiresAt =
        DateTime.now().toUtc().add(AriamiHttpServer._registrationTokenTtl);
    _registrationTokens[code] = expiresAt;
    return {
      'inviteCode': code,
      'expiresAt': expiresAt.toIso8601String(),
    };
  }

  /// One-time code that authorizes creating the first owner account from a
  /// non-local client. Returns null once an owner exists.
  ///
  /// Hosts that can be administered remotely before any account exists (the
  /// headless CLI and its web dashboard) print this on the server's own
  /// console; possessing it proves local access to the machine. Local
  /// (loopback/in-process) owner registration never needs it.
  String? getOrCreateOwnerBootstrapCode() {
    if (_hasRegisteredUsers()) {
      _ownerBootstrapCode = null;
      return null;
    }
    return _ownerBootstrapCode ??= _generateInviteCodeValue();
  }

  /// Canonicalizes a typed bootstrap/invite code: uppercase, separators
  /// stripped, so "abcd-efgh" matches "ABCDEFGH".
  String _canonicalizeBootstrapCode(String raw) {
    return raw.replaceAll(RegExp(r'[\s-]'), '').toUpperCase();
  }

  bool _isValidOwnerBootstrapCode(String? code) {
    final expected = _ownerBootstrapCode;
    if (expected == null || code == null || code.trim().isEmpty) {
      return false;
    }
    return _canonicalizeBootstrapCode(code) == expected;
  }

  bool _hasValidRegistrationToken(String? token) {
    _purgeExpiredRegistrationTokens();
    if (token == null || token.trim().isEmpty) {
      return false;
    }
    return _registrationTokens.containsKey(token.trim());
  }

  void _consumeRegistrationToken(String token) {
    _registrationTokens.remove(token.trim());
  }

  void _purgeExpiredRegistrationTokens() {
    final now = DateTime.now().toUtc();
    _registrationTokens.removeWhere((_, expiresAt) => !expiresAt.isAfter(now));
  }

  _ServerInfoAuthSnapshot _getAuthSnapshotForServerInfo() {
    try {
      return _ServerInfoAuthSnapshot(
        hasUsers: _authService.hasUsers(),
        registeredUsers: _authService.userCount,
      );
    } on StateError {
      return const _ServerInfoAuthSnapshot(
        hasUsers: false,
        registeredUsers: 0,
      );
    }
  }

  void setContainerized(bool value) {
    _isContainerized = value;
  }

  void startPeriodicUpdateChecks({
    Duration interval = const Duration(hours: 6),
    void Function(ServerUpdateInfo info)? onUpdateAvailable,
  }) {
    stopPeriodicUpdateChecks();
    unawaited(_runServerUpdateCheck(onUpdateAvailable));
    _serverUpdateTimer = Timer.periodic(
      interval,
      (_) => unawaited(_runServerUpdateCheck(onUpdateAvailable)),
    );
  }

  void stopPeriodicUpdateChecks() {
    _serverUpdateTimer?.cancel();
    _serverUpdateTimer = null;
  }

  Future<void> _runServerUpdateCheck(
    void Function(ServerUpdateInfo info)? onUpdateAvailable,
  ) async {
    final info = await _serverUpdateChecker.check(
      currentVersion: kAriamiVersion,
      forceRefresh: true,
    );
    if (info == null) return;
    _serverUpdateInfo = info;
    if (info.updateAvailable && _lastLoggedUpdateVersion != info.latestVersion) {
      _lastLoggedUpdateVersion = info.latestVersion;
      onUpdateAvailable?.call(info);
    }
  }

  /// Configure download limits (call before server start)
  void setDownloadLimits({
    required int maxConcurrent,
    required int maxQueue,
    required int maxConcurrentPerUser,
    required int maxQueuePerUser,
  }) {
    _maxConcurrentDownloads = maxConcurrent;
    _maxDownloadQueue = maxQueue;
    _maxConcurrentDownloadsPerUser = maxConcurrentPerUser;
    _maxDownloadQueuePerUser = maxQueuePerUser;
    _downloadLimiter = WeightedFairDownloadLimiter(
      maxConcurrent: _maxConcurrentDownloads,
      maxQueue: _maxDownloadQueue,
      maxConcurrentPerUser: _maxConcurrentDownloadsPerUser,
      maxQueuePerUser: _maxDownloadQueuePerUser,
    );
    print('[HttpServer] Download limits set: '
        'global=$maxConcurrent queue=$maxQueue '
        'perUser=$maxConcurrentPerUser perUserQueue=$maxQueuePerUser');
  }

  /// Set music folder path for security validation
  void setMusicFolderPath(String path) {
    _musicFolderPath = path;
  }

  /// Set feature flags used for phased rollout.
  void setFeatureFlags(AriamiFeatureFlags flags) {
    _checkFeatureFlagCombination(flags);
    _featureFlags = flags;
    _libraryManager.setFeatureFlags(flags);
    _connectHub.protocolV3Enabled = flags.enableConnectProtocolV3;
    print('[HttpServer] Feature flags set: ${flags.toJson()}');
  }

  void _checkFeatureFlagCombination(AriamiFeatureFlags flags) {
    if (flags.enableDownloadJobs && !flags.enableV2Api) {
      throw StateError(
        'Invalid feature flag configuration: enableDownloadJobs=true '
        'requires enableV2Api=true.',
      );
    }
    if (flags.enableCatalogRead && !flags.enableV2Api) {
      throw StateError(
        'Invalid feature flag configuration: enableCatalogRead=true '
        'requires enableV2Api=true.',
      );
    }
  }

  void _validateFeatureFlagInvariantsOrThrow() {
    _checkFeatureFlagCombination(_featureFlags);

    if (_featureFlags.enableV2Api &&
        _libraryManager.createCatalogRepository() == null) {
      throw StateError(
        'Invalid startup configuration: enableV2Api=true requires catalog '
        'repository availability. Ensure LibraryManager.setCachePath(...) '
        'succeeds before starting the HTTP server.',
      );
    }
  }

  /// Update auth mode based on whether users exist.
  /// Call this at server startup (after AuthService initialized) and after first user registration.
  void updateAuthMode() {
    final hasUsers = _authService.hasUsers();
    _authRequired = hasUsers;
    _legacyMode = !hasUsers;
    print(
        '[HttpServer] Auth mode updated - authRequired: $_authRequired, legacyMode: $_legacyMode');
  }

  ConnectionManager get connectionManager => _connectionManager;

  LibraryManager get libraryManager => _libraryManager;

  int get connectedUsers => _connectionManager.uniqueUserCount;

  int get activeSessions => _authService.sessionCount;

  bool get authRequired => _authRequired;

  bool get legacyMode => _legacyMode;

  void _incrementInFlightDownloadTranscode(String userId) {
    _inFlightDownloadTranscodesByUser[userId] =
        (_inFlightDownloadTranscodesByUser[userId] ?? 0) + 1;
  }

  void _decrementInFlightDownloadTranscode(String userId) {
    final next = (_inFlightDownloadTranscodesByUser[userId] ?? 0) - 1;
    if (next <= 0) {
      _inFlightDownloadTranscodesByUser.remove(userId);
      return;
    }
    _inFlightDownloadTranscodesByUser[userId] = next;
  }

  List<UserActivityRow> getActiveUserActivityRows() {
    final loadByUser = _downloadLimiter.userLoadByUser;
    final allUserIds = <String>{
      ...loadByUser.keys,
      ..._inFlightDownloadTranscodesByUser.keys,
    };

    final rows = <UserActivityRow>[];
    for (final userId in allUserIds) {
      final load = loadByUser[userId];
      final activeDownloads = load?.active ?? 0;
      final queuedDownloads = load?.queued ?? 0;
      final inFlightTranscodes = _inFlightDownloadTranscodesByUser[userId] ?? 0;

      final isDownloading = activeDownloads > 0 || queuedDownloads > 0;
      final isTranscoding = inFlightTranscodes > 0;

      if (!isDownloading && !isTranscoding) {
        continue;
      }

      rows.add(
        UserActivityRow(
          userId: userId,
          username: _resolveActivityUsername(userId),
          isDownloading: isDownloading,
          isTranscoding: isTranscoding,
          activeDownloads: activeDownloads,
          queuedDownloads: queuedDownloads,
          inFlightDownloadTranscodes: inFlightTranscodes,
        ),
      );
    }

    rows.sort((a, b) {
      final leftTotal =
          a.activeDownloads + a.queuedDownloads + a.inFlightDownloadTranscodes;
      final rightTotal =
          b.activeDownloads + b.queuedDownloads + b.inFlightDownloadTranscodes;
      final totalCompare = rightTotal.compareTo(leftTotal);
      if (totalCompare != 0) return totalCompare;

      final usernameCompare =
          a.username.toLowerCase().compareTo(b.username.toLowerCase());
      if (usernameCompare != 0) return usernameCompare;

      return a.userId.compareTo(b.userId);
    });

    return rows;
  }

  String _resolveActivityUsername(String userId) {
    if (userId == 'legacy') {
      return 'Legacy / Unauthenticated';
    }
    final username = _authService.getUserById(userId)?.username;
    if (username != null && username.trim().isNotEmpty) {
      return username.trim();
    }
    return 'Unknown User';
  }
}
