import 'dart:async';
import 'dart:io';

import 'package:ariami_core/models/connect_models.dart';
import 'package:ariami_core/models/music_availability.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../models/api_models.dart';
import '../../models/auth_models.dart';
import '../../models/server_info.dart';
import '../../models/websocket_models.dart';
import '../../utils/qr_payload_parser.dart';
import '../audio/playback_state_manager.dart';
import '../download/download_manager.dart';
import '../library/library_pin_storage.dart';
import '../library/library_read_facade.dart';
import '../library/library_repository.dart';
import '../music_discovery_cache.dart';
import '../offline/offline_playback_service.dart';
import '../sync/library_sync_engine.dart';
import 'api_client.dart';
import 'connection/auth_manager.dart';
import 'connection/connection_persistence_manager.dart';
import 'connection/connection_state_manager.dart';
import 'connection/server_info_manager.dart';
import 'websocket_service.dart';

typedef _ProbeResult = ({
  ServerInfo serverInfo,
  MusicAvailability musicAvailability,
});

class ConnectionService {
  static final ConnectionService _instance = ConnectionService._internal();
  factory ConnectionService() => _instance;

  static const _uuid = Uuid();
  static const _deviceInfoChannel = MethodChannel('ariami/device_info');
  static const _restoreAttemptWatchdog = Duration(seconds: 12);
  static const _restoreProbeTimeout = Duration(seconds: 4);
  static const _preferredEndpointGrace = Duration(milliseconds: 200);
  static const _heartbeatMaxFailures = 3;
  static const _heartbeatConnectedInterval = Duration(seconds: 30);
  static const _serverInfoRefreshInterval = Duration(minutes: 5);
  static const _heartbeatOfflineIntervals = [
    Duration(seconds: 5),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  final _persistenceManager = ConnectionPersistenceManager();
  final _stateManager = ConnectionStateManager();
  final _serverInfoManager = ServerInfoManager();
  final _webSocketService = WebSocketService();
  final _libraryRepository = LibraryRepository();
  final _messageController = StreamController<WsMessage>.broadcast();
  final musicAvailability = ValueNotifier(MusicAvailability.unknown);

  late final AuthManager _authManager;
  late final LibrarySyncEngine _librarySyncEngine;
  late final LibraryReadFacade _libraryReadFacade;

  ApiClient? _apiClient;
  String? _sessionId;
  Future<bool>? _restoreConnectionInFlight;
  Future<bool>? _connectionProbeInFlight;
  StreamSubscription<String>? _endpointSubscription;
  Timer? _serverInfoRefreshTimer;
  Timer? _heartbeatTimer;
  int _consecutiveHeartbeatFailures = 0;
  int _reconnectAttempt = 0;
  bool _isHeartbeatRunning = false;
  bool _isHeartbeatTickInFlight = false;
  bool _isRefreshingServerInfo = false;
  bool _isSwitchingEndpoint = false;
  bool _isAppInForeground = true;

  ConnectionService._internal() {
    _authManager = AuthManager(persistence: _persistenceManager);
    _webSocketService.messages.listen(forwardWebSocketMessage);
    _librarySyncEngine = LibrarySyncEngine(
      apiClientProvider: _requireApiClient,
      libraryRepository: _libraryRepository,
      onBootstrapCompleted: (token) async => forwardWebSocketMessage(
        SyncTokenAdvancedMessage(
          latestToken: token,
          reason: 'bootstrap_complete',
        ),
      ),
      onLibraryChanged: () =>
          unawaited(DownloadManager().syncDownloadedLyrics()),
    );
    _libraryReadFacade = LibraryReadFacade(
      apiClientProvider: () => _apiClient,
      libraryRepository: _libraryRepository,
      syncHealthProvider: _librarySyncEngine.getSyncHealth,
    );
  }

  bool get isConnected => _stateManager.isConnected;
  ApiClient? get apiClient => _apiClient;
  ServerInfo? get serverInfo => _stateManager.serverInfo;
  String? get sessionId => _sessionId;
  String? get sessionToken => _authManager.sessionToken;
  Map<String, String>? get authHeaders => _authManager.authHeaders;
  String? get userId => _authManager.userId;
  String? get username => _authManager.username;
  bool get isAuthenticated => _authManager.isAuthenticated;
  Stream<WsMessage> get webSocketMessages => _messageController.stream;
  LibraryReadFacade get libraryReadFacade => _libraryReadFacade;
  LibrarySyncEngine get librarySyncEngine => _librarySyncEngine;
  Stream<bool> get connectionStateStream => _stateManager.connectionStateStream;
  Stream<ServerInfo?> get serverInfoStream => _stateManager.serverInfoStream;
  Stream<void> get sessionExpiredStream => _authManager.sessionExpiredStream;
  String? get lastRestoreFailureCode => _stateManager.lastRestoreFailureCode;
  String? get lastRestoreFailureMessage =>
      _stateManager.lastRestoreFailureMessage;
  Map<String, dynamic>? get lastRestoreFailureDetails =>
      _stateManager.lastRestoreFailureDetails;
  bool get didLastRestoreFailForAuth => _stateManager.didLastRestoreFailForAuth;
  bool get hasServerInfo => _stateManager.hasServerInfo;

  String? _cachedDeviceName;

  Future<String> getCurrentDeviceName() async {
    final cached = _cachedDeviceName;
    if (cached != null) return cached;
    String? resolved;
    try {
      resolved = normalizeDeviceDisplayName(
        await _deviceInfoChannel.invokeMethod<String>('getDeviceName'),
      );
    } catch (_) {
      resolved = null;
    }
    final name = resolved ??
        (Platform.isAndroid
            ? 'Android Device'
            : Platform.isIOS
                ? 'iOS Device'
                : 'Mobile Device');
    _cachedDeviceName = name;
    return name;
  }

  Future<String> getCurrentDeviceId() async {
    var deviceId = await _persistenceManager.loadDeviceId();
    if (deviceId == null || deviceId.isEmpty || deviceId == 'unknown-device') {
      deviceId = _uuid.v4();
      await _persistenceManager.saveDeviceId(deviceId);
    }
    return deviceId;
  }

  String? resolveServerUrl(String? url) {
    if (url == null || url.isEmpty) return url;
    final parsed = Uri.tryParse(url);
    if (parsed != null && parsed.hasScheme && parsed.host.isNotEmpty) {
      return parsed.toString();
    }
    final baseUrl =
        _apiClient?.serverInfo.baseUrl ?? _stateManager.serverInfo?.baseUrl;
    if (baseUrl == null || baseUrl.isEmpty) return url;
    return Uri.parse(baseUrl.endsWith('/') ? baseUrl : '$baseUrl/')
        .resolve(url)
        .toString();
  }

  Future<void> register({
    required String username,
    required String password,
    required ServerInfo serverInfo,
  }) =>
      _authenticate(
        serverInfo: serverInfo,
        performAuth: (client, resolved, deviceId, deviceName) async {
          await client.register(RegisterRequest(
            username: username,
            password: password,
            registrationToken: resolved.registrationToken,
          ));
          return client.login(LoginRequest(
            username: username,
            password: password,
            deviceId: deviceId,
            deviceName: deviceName,
          ));
        },
      );

  Future<void> login({
    required String username,
    required String password,
    required ServerInfo serverInfo,
    bool allowOtherDeviceTakeover = false,
  }) =>
      _authenticate(
        serverInfo: serverInfo,
        performAuth: (client, _, deviceId, deviceName) => client.login(
          LoginRequest(
            username: username,
            password: password,
            deviceId: deviceId,
            deviceName: deviceName,
            allowOtherDeviceTakeover: allowOtherDeviceTakeover,
          ),
        ),
      );

  Future<void> _authenticate({
    required ServerInfo serverInfo,
    required Future<LoginResponse> Function(
      ApiClient client,
      ServerInfo resolved,
      String deviceId,
      String deviceName,
    ) performAuth,
  }) async {
    final deviceId = await getCurrentDeviceId();
    final deviceName = await getCurrentDeviceName();
    final resolved =
        await _serverInfoManager.resolvePreferredServerInfo(serverInfo);

    final client = _createApiClient(
      resolved,
      deviceId: deviceId,
      deviceName: deviceName,
      token: null,
    );
    _setServerInfo(resolved, notifyLimits: true);

    try {
      await client.ping();
    } catch (e) {
      client.close();
      throw Exception('Cannot reach server: $e');
    }

    try {
      final loginResponse =
          await performAuth(client, resolved, deviceId, deviceName);
      await _authManager.setAuthInfo(
        sessionToken: loginResponse.sessionToken,
        userId: loginResponse.userId,
        username: loginResponse.username,
      );
      client.sessionToken = loginResponse.sessionToken;
      await _establishSession(
        client,
        resolved,
        deviceId: deviceId,
        deviceName: deviceName,
      );
      await _onConnected();
    } catch (_) {
      client.close();
      await _authManager.clearAuthInfo();
      rethrow;
    }
  }

  Future<void> logout() async {
    final client = _apiClient;
    final token = _authManager.sessionToken;
    final currentUserId = _authManager.userId;

    if (client != null && token != null) {
      try {
        await client.logout(token);
      } catch (_) {}
    }

    if (currentUserId != null && currentUserId.trim().isNotEmpty) {
      await LibraryPinStorage.migrateLegacyPinsToUser(currentUserId);
      await PlaybackStateManager()
          .migrateLegacyCompletePlaybackStateToUser(currentUserId);
    }

    await _authManager.clearAuthInfo();
    await MusicDiscoveryCache.clearAll();
    await disconnect(isManual: true);
  }

  Future<void> handleSessionExpired() async {
    await _authManager.handleSessionExpired();
    _stopBackgroundServices();
    _clearActiveConnection();
    _stateManager.resetConnectionState();
    _stateManager.setConnected(false);
  }

  Future<void> loadAuthInfo() => _authManager.loadAuthInfo();

  Future<void> connectFromQr(String qrData) async {
    final parsed = QrPayloadParser.parse(qrData);
    if (!parsed.isValid) throw Exception('Invalid QR code format');
    await connectToServer(parsed.serverInfo!);
  }

  Future<void> connectToServer(ServerInfo serverInfo) async {
    final deviceId = await getCurrentDeviceId();
    final deviceName = await getCurrentDeviceName();
    final resolved =
        await _serverInfoManager.resolvePreferredServerInfo(serverInfo);

    final client = _createApiClient(
      resolved,
      deviceId: deviceId,
      deviceName: deviceName,
      token: _authManager.sessionToken,
    );
    _adoptApiClient(client);
    _setServerInfo(resolved, notifyLimits: true);

    try {
      await client.ping();
    } catch (e) {
      _clearActiveConnection();
      throw Exception('Cannot reach server: $e');
    }

    try {
      await _establishSession(
        client,
        resolved,
        deviceId: deviceId,
        deviceName: deviceName,
        persistDeviceId: true,
      );
      await _onConnected();
    } catch (e) {
      _clearActiveConnection();
      throw Exception('Connection failed: $e');
    }
  }

  Future<void> disconnect({bool isManual = false}) async {
    await _disconnectActiveClient(isManual: isManual);
    await _onDisconnected();
  }

  Future<void> disconnectAndForgetServer() async {
    // Clear in-memory server first so the disconnect event never routes as recoverable.
    _setServerInfo(null);
    await _disconnectActiveClient(isManual: true);
    _stopBackgroundServices();

    await _authManager.clearAuthInfo();
    await _persistenceManager.clearConnectionInfo();
    await _persistenceManager.clearDeviceId();
    await OfflinePlaybackService().setManualOfflineMode(false);

    _stateManager.setConnected(false);
    _stateManager.setManuallyDisconnected(false);
    _stateManager.clearRestoreFailure();
  }

  Future<bool> tryRestoreConnection() async {
    if (_restoreConnectionInFlight != null) return _restoreConnectionInFlight!;

    final future = _tryRestoreConnectionInternal().timeout(
      _restoreAttemptWatchdog,
      onTimeout: () async {
        _clearActiveConnection();
        await _onDisconnected(keepAutoReconnect: true);
        return false;
      },
    );
    _restoreConnectionInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_restoreConnectionInFlight, future)) {
        _restoreConnectionInFlight = null;
      }
    }
  }

  Future<bool> _tryRestoreConnectionInternal() async {
    _stateManager.clearRestoreFailure();
    final saved = await _persistenceManager.loadServerInfo();
    if (saved == null) {
      await _onDisconnected(keepAutoReconnect: true);
      return false;
    }

    final deviceId = await getCurrentDeviceId();
    final deviceName = await getCurrentDeviceName();
    final winner = await _findReachableAriamiEndpoint(
      saved,
      deviceId: deviceId,
      deviceName: deviceName,
    );
    if (winner == null) {
      _stateManager.setServerInfo(saved);
      _applyDownloadLimits(saved);
      await _onDisconnected(keepAutoReconnect: true);
      return false;
    }

    _applyDownloadLimits(winner.serverInfo);
    final client = _createApiClient(
      winner.serverInfo,
      deviceId: deviceId,
      deviceName: deviceName,
      token: _authManager.sessionToken,
    )..musicAvailability = winner.musicAvailability;
    _adoptApiClient(client);
    _setServerInfo(winner.serverInfo);

    try {
      await _establishSession(
        client,
        winner.serverInfo,
        deviceId: deviceId,
        deviceName: deviceName,
      );
      await _onConnected();
      return true;
    } on ApiException catch (e) {
      _stateManager.setRestoreFailure(
        code: e.code,
        message: e.message,
        details: e.details,
      );
      _clearActiveConnection();
    } catch (e) {
      _stateManager.setRestoreFailure(code: 'SERVER_ERROR', message: '$e');
      _clearActiveConnection();
    }

    if (_stateManager.didLastRestoreFailForAuth &&
        _authManager.sessionToken == null) {
      await handleSessionExpired();
    } else {
      await _onDisconnected(
        keepAutoReconnect: !_stateManager.didLastRestoreFailForAuth,
      );
    }
    return false;
  }

  Future<void> loadServerInfoFromStorage() async {
    final info = await _persistenceManager.loadServerInfo();
    if (info != null) {
      _setServerInfo(info, notifyLimits: true);
    } else if (!_stateManager.isConnected) {
      _setServerInfo(null);
    }
  }

  void ensureReconnectLoopRunning({bool resetBackoff = false}) {
    if (_stateManager.isConnected ||
        !_stateManager.hasServerInfo ||
        OfflinePlaybackService().isManualOfflineModeEnabled) {
      return;
    }
    if (_isHeartbeatRunning) {
      if (resetBackoff) {
        _reconnectAttempt = 0;
        if (!_stateManager.isConnected && !_isHeartbeatTickInFlight) {
          _scheduleNextHeartbeat();
        }
      }
      return;
    }
    _startHeartbeat();
  }

  void _startHeartbeat() {
    _stopHeartbeat();
    _isHeartbeatRunning = true;
    _reconnectAttempt = 0;
    _scheduleNextHeartbeat();
  }

  void _stopHeartbeat() {
    _isHeartbeatRunning = false;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void setAppInForeground(bool inForeground) {
    if (_isAppInForeground == inForeground) return;
    _isAppInForeground = inForeground;
    _librarySyncEngine.setPollingEnabled(inForeground);
    _serverInfoManager.endpointResolver.setPollingEnabled(inForeground);
    _syncServerInfoRefreshTimer();
    if (inForeground && _stateManager.isConnected) {
      unawaited(_refreshServerEndpointsFromServer());
    }
  }

  void _syncServerInfoRefreshTimer() {
    _serverInfoRefreshTimer?.cancel();
    _serverInfoRefreshTimer = null;
    if (!_isAppInForeground || !_stateManager.isConnected) return;
    _serverInfoRefreshTimer = Timer.periodic(
      _serverInfoRefreshInterval,
      (_) => unawaited(_refreshServerEndpointsFromServer()),
    );
  }

  void _scheduleNextHeartbeat() {
    if (!_isHeartbeatRunning) return;
    _heartbeatTimer?.cancel();
    final delay = _stateManager.isConnected
        ? _heartbeatConnectedInterval
        : _heartbeatOfflineIntervals[
            _reconnectAttempt.clamp(0, _heartbeatOfflineIntervals.length - 1)];
    _heartbeatTimer = Timer(delay, () => unawaited(_runHeartbeatTick()));
  }

  Future<void> _runHeartbeatTick() async {
    if (!_isHeartbeatRunning || _isHeartbeatTickInFlight) return;
    _isHeartbeatTickInFlight = true;
    try {
      if (_stateManager.isManuallyDisconnected ||
          OfflinePlaybackService().isManualOfflineModeEnabled) {
        return;
      }
      if (!_stateManager.isConnected) {
        if (await tryRestoreConnection()) {
          _reconnectAttempt = 0;
        } else if (_reconnectAttempt < _heartbeatOfflineIntervals.length - 1) {
          _reconnectAttempt++;
        }
        return;
      }
      _reconnectAttempt = 0;
      final client = _apiClient;
      if (client == null) return;
      try {
        await client.ping(deviceId: await getCurrentDeviceId());
        _consecutiveHeartbeatFailures = 0;
      } catch (_) {
        if (++_consecutiveHeartbeatFailures >= _heartbeatMaxFailures) {
          _consecutiveHeartbeatFailures = 0;
          await _handleConnectionLoss();
        }
      }
    } finally {
      _isHeartbeatTickInFlight = false;
      if (_isHeartbeatRunning) _scheduleNextHeartbeat();
    }
  }

  Future<bool> verifyConnectionNow({
    Duration timeout = const Duration(seconds: 3),
  }) =>
      _connectionProbeInFlight ??= _verifyConnectionNowInternal(timeout)
          .whenComplete(() => _connectionProbeInFlight = null);

  Future<bool> _verifyConnectionNowInternal(Duration timeout) async {
    final client = _apiClient;
    if (!_stateManager.isConnected ||
        OfflinePlaybackService().isManualOfflineModeEnabled ||
        client == null) {
      return false;
    }
    try {
      await client.ping(deviceId: await getCurrentDeviceId()).timeout(timeout);
      _consecutiveHeartbeatFailures = 0;
      return true;
    } catch (_) {
      await _handleConnectionLoss();
      return false;
    }
  }

  ApiClient _createApiClient(
    ServerInfo info, {
    required String deviceId,
    required String deviceName,
    required String? token,
  }) =>
      ApiClient(
        serverInfo: info,
        deviceId: deviceId,
        deviceName: deviceName,
        sessionToken: token,
        onSessionExpired: handleSessionExpired,
      );

  void _adoptApiClient(ApiClient client) {
    if (!identical(_apiClient, client)) _apiClient?.close();
    _apiClient = client;
    musicAvailability.value = client.musicAvailability;
    client.onMusicAvailabilityChanged = (v) => musicAvailability.value = v;
  }

  Future<ServerInfo> _establishSession(
    ApiClient client,
    ServerInfo info, {
    required String deviceId,
    required String deviceName,
    bool persistDeviceId = false,
  }) async {
    final response = await client.connect(ConnectRequest(
      deviceId: deviceId,
      deviceName: deviceName,
      appVersion: '5.0 Preview',
      platform: Platform.isAndroid ? 'android' : 'ios',
    ));

    if (response.deviceId != null && response.deviceId != deviceId) {
      await _persistenceManager.saveDeviceId(response.deviceId!);
    }

    final hydrated =
        await _serverInfoManager.hydrateServerInfoMetadata(client, info);
    _adoptApiClient(client);
    _sessionId = response.sessionId;
    _setServerInfo(hydrated, notifyLimits: true);
    _stateManager.setConnected(true);
    _stateManager.setManuallyDisconnected(false);
    _stateManager.clearRestoreFailure();

    await _persistenceManager.saveConnectionInfo(hydrated, response.sessionId);
    if (persistDeviceId) {
      await _persistenceManager.saveDeviceId(response.deviceId ?? deviceId);
    }
    return hydrated;
  }

  Future<void> _disconnectActiveClient({required bool isManual}) async {
    _stateManager.setManuallyDisconnected(isManual);
    if (_apiClient != null && _stateManager.isConnected) {
      try {
        await _apiClient!
            .disconnect(DisconnectRequest(deviceId: _apiClient!.deviceId))
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    _clearActiveConnection();
    _stateManager.setConnected(false);
  }

  void _clearActiveConnection() {
    _apiClient?.close();
    _apiClient = null;
    _sessionId = null;
  }

  void _setServerInfo(ServerInfo? info, {bool notifyLimits = false}) {
    _stateManager.setServerInfo(info);
    _serverInfoManager.setServerInfo(info);
    if (notifyLimits && info != null) _applyDownloadLimits(info);
  }

  Future<void> _onConnected() async {
    final info = _stateManager.serverInfo;
    if (info == null) return;

    await OfflinePlaybackService().notifyConnectionRestored();
    DownloadManager().refreshScopedQueueBroadcast();

    _startHeartbeat();
    await _connectWebSocket(info);
    _librarySyncEngine.start();
    _configureEndpointMonitoring(info);
    _syncServerInfoRefreshTimer();
  }

  Future<void> _connectWebSocket(ServerInfo info) async {
    _webSocketService.onReconnected = () => unawaited(_handleWebSocketReconnect());
    _webSocketService.onDisconnected = () => unawaited(_handleWebSocketDisconnect());
    _webSocketService.onSessionInvalidated = (_, __) => handleSessionExpired();
    _webSocketService.onMessage = _handleWebSocketMessage;
    await _webSocketService.connect(info);
    await _sendWebSocketIdentify();
  }

  Future<void> _sendWebSocketIdentify() async {
    if (!_webSocketService.isConnected) return;
    _webSocketService.sendMessage(IdentifyMessage(
      deviceId: await getCurrentDeviceId(),
      deviceName: await getCurrentDeviceName(),
      sessionToken: _authManager.sessionToken,
    ));
  }

  void _handleWebSocketMessage(WsMessage message) {
    if (message.type == WsMessageType.endpointAliasesChanged) {
      unawaited(_refreshServerEndpointsFromServer());
      return;
    }
    if (message.type != WsMessageType.syncTokenAdvanced) return;
    final raw = message.data?['latestToken'];
    final token = raw is num
        ? raw.toInt()
        : raw is String
            ? int.tryParse(raw) ?? 0
            : 0;
    if (token > 0) unawaited(_librarySyncEngine.syncUntil(token));
  }

  void _configureEndpointMonitoring(ServerInfo info) {
    _stopEndpointMonitoring();
    if (info.isSecurePublicConnection) return;
    final resolver = _serverInfoManager.endpointResolver;
    resolver.configure(
      primaryIp: info.tailscaleServer ?? info.server,
      lanIp: info.lanServer,
      port: info.port,
      activeIp: info.server,
    );
    _endpointSubscription = resolver.endpointChangedStream
        .listen((newIp) => unawaited(_handleEndpointSwitch(newIp, info)));
    resolver.startMonitoring();
  }

  void _stopEndpointMonitoring() {
    _endpointSubscription?.cancel();
    _endpointSubscription = null;
    _serverInfoManager.endpointResolver.stopMonitoring();
  }

  Future<void> _handleEndpointSwitch(String newIp, ServerInfo current) async {
    if (_isSwitchingEndpoint || current.server == newIp) return;
    _isSwitchingEndpoint = true;
    final next = current.withServer(newIp);
    try {
      if (!await _isTcpReachable(next, timeout: const Duration(milliseconds: 800))) {
        return;
      }
      await _performEndpointSwitch(next);
    } catch (_) {
      try {
        await _performEndpointSwitch(current);
      } catch (_) {
        await _handleConnectionLoss();
      }
    } finally {
      _isSwitchingEndpoint = false;
    }
  }

  void _stopBackgroundServices({
    bool stopHeartbeat = true,
    bool stopWebSocket = true,
  }) {
    _serverInfoRefreshTimer?.cancel();
    _serverInfoRefreshTimer = null;
    _stopEndpointMonitoring();
    _librarySyncEngine.stop();
    if (stopHeartbeat) _stopHeartbeat();
    if (stopWebSocket) _webSocketService.disconnect();
  }

  Future<void> _refreshServerEndpointsFromServer() async {
    final client = _apiClient;
    final current = _stateManager.serverInfo;
    if (_isRefreshingServerInfo ||
        !_stateManager.isConnected ||
        client == null ||
        current == null) {
      return;
    }
    _isRefreshingServerInfo = true;
    try {
      final result = _serverInfoManager.applyEndpointRefresh(
        current,
        await client.getServerInfo(),
      );
      if (!result.endpointConfigChanged &&
          !_serverInfoManager.hasServerInfoChanged(result.serverInfo, current)) {
        return;
      }
      _setServerInfo(result.serverInfo, notifyLimits: true);
      if (result.endpointConfigChanged) {
        _configureEndpointMonitoring(result.serverInfo);
      }
      if (_sessionId != null) {
        await _persistenceManager.saveConnectionInfo(
          result.serverInfo,
          _sessionId!,
        );
      }
    } catch (_) {
    } finally {
      _isRefreshingServerInfo = false;
    }
  }

  Future<void> _onDisconnected({bool keepAutoReconnect = false}) async {
    _stopBackgroundServices(stopHeartbeat: !keepAutoReconnect);
    await OfflinePlaybackService().notifyConnectionLost();
    if (keepAutoReconnect) ensureReconnectLoopRunning();
    DownloadManager().refreshScopedQueueBroadcast();
  }

  void _applyDownloadLimits(ServerInfo info) => DownloadManager()
      .setMaxConcurrentDownloads(info.downloadLimits.maxConcurrentPerUser);

  Future<void> _handleWebSocketReconnect() async {
    await _sendWebSocketIdentify();
    if (_stateManager.isConnected) {
      unawaited(_librarySyncEngine.syncNow());
    } else {
      await tryRestoreConnection();
    }
  }

  Future<void> _handleWebSocketDisconnect() async {
    if (_stateManager.isConnected) await _handleConnectionLoss();
  }

  Future<void> _handleConnectionLoss() async {
    _stopBackgroundServices(stopHeartbeat: false, stopWebSocket: false);
    _clearActiveConnection();
    _stateManager.setConnected(false);
    await OfflinePlaybackService().notifyConnectionLost();
    DownloadManager().refreshScopedQueueBroadcast();
    ensureReconnectLoopRunning(resetBackoff: true);
  }

  void forwardWebSocketMessage(WsMessage message) {
    if (!_messageController.isClosed) _messageController.add(message);
  }

  Future<void> _performEndpointSwitch(ServerInfo newServerInfo) async {
    _librarySyncEngine.stop();
    _webSocketService.disconnect();
    _stopHeartbeat();

    final deviceId = await getCurrentDeviceId();
    final deviceName = await getCurrentDeviceName();
    final client = _createApiClient(
      newServerInfo,
      deviceId: deviceId,
      deviceName: deviceName,
      token: _authManager.sessionToken,
    );
    var adopted = false;
    try {
      await client.ping();
      final hydrated = await _establishSession(
        client,
        newServerInfo,
        deviceId: deviceId,
        deviceName: deviceName,
      );
      adopted = true;
      _startHeartbeat();
      await _connectWebSocket(hydrated);
      _librarySyncEngine.start();
      _configureEndpointMonitoring(hydrated);
    } finally {
      if (!adopted) client.close();
    }
  }

  Future<_ProbeResult?> _findReachableAriamiEndpoint(
    ServerInfo info, {
    required String deviceId,
    required String deviceName,
  }) async {
    final candidates = info.isSecurePublicConnection
        ? <ServerInfo>[info]
        : <String>{
            if (info.lanServer?.trim().isNotEmpty ?? false)
              info.lanServer!.trim(),
            info.server.trim(),
            if (info.tailscaleServer?.trim().isNotEmpty ?? false)
              info.tailscaleServer!.trim(),
          }
            .where((h) => h.isNotEmpty)
            .map((h) => h == info.server ? info : info.withServer(h))
            .toList(growable: false);
    if (candidates.isEmpty) return null;

    final completer = Completer<_ProbeResult?>();
    final results = List<_ProbeResult?>.filled(candidates.length, null);
    final settled = List<bool>.filled(candidates.length, false);
    Timer? graceTimer;

    void finish(_ProbeResult? chosen) {
      if (completer.isCompleted) return;
      graceTimer?.cancel();
      completer.complete(chosen);
    }

    void evaluate() {
      if (completer.isCompleted) return;
      final winner = results.indexWhere((r) => r != null);
      if (winner != -1) {
        if (settled.take(winner).every((s) => s)) {
          finish(results[winner]);
        } else {
          graceTimer ??= Timer(_preferredEndpointGrace, () {
            final best = results.indexWhere((r) => r != null);
            finish(best == -1 ? null : results[best]);
          });
        }
        return;
      }
      if (settled.every((s) => s)) finish(null);
    }

    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      unawaited(() async {
        final probe = ApiClient(
          serverInfo: candidate,
          timeout: _restoreProbeTimeout,
          deviceId: deviceId,
          deviceName: deviceName,
          sessionToken: _authManager.sessionToken,
        );
        try {
          await probe.ping();
          if (!completer.isCompleted) {
            results[i] = (
              serverInfo: candidate,
              musicAvailability: probe.musicAvailability,
            );
          }
        } catch (_) {
        } finally {
          probe.close();
          settled[i] = true;
          evaluate();
        }
      }());
    }
    return completer.future;
  }

  Future<bool> _isTcpReachable(
    ServerInfo info, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    try {
      final socket = await Socket.connect(info.server, info.port, timeout: timeout);
      await socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }

  ApiClient _requireApiClient() =>
      _apiClient ??
      (throw StateError('API client unavailable for sync operation'));

  Future<Map<String, dynamic>> updateEndpointAliases({
    String? lanAlias,
    String? tailscaleAlias,
  }) async {
    final result = await _requireApiClient().updateEndpointAliases(
      lanAlias: lanAlias,
      tailscaleAlias: tailscaleAlias,
    );
    if (result['serverInfo'] is Map<String, dynamic>) {
      final updated = ServerInfo.fromJson(
        result['serverInfo'] as Map<String, dynamic>,
      );
      _setServerInfo(updated);
      if (_sessionId != null) {
        await _persistenceManager.saveConnectionInfo(updated, _sessionId!);
      }
    }
    return result;
  }
}
