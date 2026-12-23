import 'dart:async';

import 'package:ariami_core/models/connect_models.dart';
import 'package:ariami_core/models/websocket_models.dart';
import 'package:ariami_core/services/connect/connect_client.dart';
import 'package:ariami_core/services/connect/remote_playback.dart';
import 'package:flutter/foundation.dart';

import '../models/websocket_models.dart' as mobile_ws;
import 'api/connection_service.dart';
import 'artist_image_service.dart';
import 'playback_manager.dart';
import 'stats/account_stats_service.dart';

class AriamiConnectController extends ChangeNotifier {
  static final AriamiConnectController _instance =
      AriamiConnectController._internal();
  factory AriamiConnectController() => _instance;
  AriamiConnectController._internal();

  static const _staleCheckInterval = Duration(seconds: 15);
  static const _staleStateTimeout = Duration(seconds: 30);

  final ConnectionService _connection = ConnectionService();
  AriamiConnectClient? _client;
  PlaybackManager? _playback;
  StreamSubscription<dynamic>? _serverSub;
  StreamSubscription<bool>? _connectionStateSub;
  Timer? _publishTimer;
  Timer? _staleStateTimer;
  String? _lastTrackId;
  bool _lastPlaying = false;
  String? _connectedBaseUrl;
  String? _connectedSessionToken;
  bool _started = false;
  bool _isAppInForeground = true;
  bool _pendingLocalTakeover = false;
  int _generation = 0;
  int _connectGeneration = 0;

  bool? _lastUiConnected;
  String? _lastUiActiveDeviceId;
  String? _lastUiErrorMessage;
  String? _lastUiRemoteCastName;
  List<AriamiConnectDevice>? _lastUiDevices;

  List<AriamiConnectDevice> get devices => _client?.devices ?? const [];
  AriamiConnectDevice? get activeDevice => _client?.activeDevice;
  String? get activeDeviceId => _client?.activeDeviceId;
  AriamiConnectDevice? get thisDevice => _client?.thisDevice;
  bool get isConnected => _client?.isConnected ?? false;
  bool get isThisDeviceActive => _client?.isThisDeviceActive ?? false;
  String? get errorMessage => _client?.errorMessage;

  Future<void> start(PlaybackManager playback) async {
    _playback = playback;
    _lastTrackId = playback.localCurrentSong?.id;
    _lastPlaying = playback.localIsPlaying;
    _pendingLocalTakeover = _lastPlaying && playback.localCurrentSong != null;
    if (!_started) {
      _started = true;
      _generation++;
      playback.onLocalTakeoverIntent = _requestLocalTakeover;
      playback.addListener(_onPlaybackChanged);
      playback.positionNotifier.addListener(_onPlaybackPositionTick);
      _serverSub = _connection.serverInfoStream
          .listen((_) => unawaited(_connectToCurrentEndpoint()));
      _connectionStateSub =
          _connection.connectionStateStream.listen((connected) {
        if (connected) {
          unawaited(_refreshSession(notifyWhenMissing: false));
        } else {
          _syncRemoteMirror();
          notifyListeners();
        }
      });
      if (_isAppInForeground) {
        _staleStateTimer =
            Timer.periodic(_staleCheckInterval, (_) => _repairStaleSocket());
      }
    }
    await _connectToCurrentEndpoint();
  }

  void setAppInForeground(bool inForeground) {
    if (_isAppInForeground == inForeground) return;
    _isAppInForeground = inForeground;
    if (!_started) return;
    if (inForeground) {
      _staleStateTimer ??=
          Timer.periodic(_staleCheckInterval, (_) => _repairStaleSocket());
    } else {
      _staleStateTimer?.cancel();
      _staleStateTimer = null;
    }
  }

  Future<bool> _connectToCurrentEndpoint() async {
    final generation = _generation;
    final playback = _playback;
    final info = _connection.serverInfo;
    final sessionToken = _connection.sessionToken;
    if (playback == null || info == null || !_connection.isConnected) {
      return false;
    }
    final existing = _client;
    if (_connectedBaseUrl == info.baseUrl &&
        _connectedSessionToken == sessionToken &&
        existing != null &&
        !existing.isReconnectSuppressed) {
      return false;
    }

    final connectGen = ++_connectGeneration;
    _client = null;
    _connectedBaseUrl = null;
    _connectedSessionToken = null;
    await existing?.dispose();
    if (!_isCurrent(generation, connectGen)) return false;

    final deviceId = await _connection.getCurrentDeviceId();
    final deviceName = await _connection.getCurrentDeviceName();
    if (!_isCurrent(generation, connectGen)) return false;

    if (kDebugMode) {
      AriamiConnectClient.logger = (msg) => debugPrint('[Connect] $msg');
    }
    final client = AriamiConnectClient(
      deviceId: deviceId,
      deviceName: deviceName,
      clientType: 'mobile',
      snapshotProvider: () => playback.connectSnapshot,
      applySnapshot: playback.applyConnectSnapshot,
      handleCommand: (cmd, args) async =>
          _playback?.handleConnectCommand(cmd, args),
      pauseForTransfer: playback.pauseLocal,
      onTransferCommitted: playback.onConnectTransferCommitted,
      supportedCommands: PlaybackManager.connectSupportedCommands,
      supportedFeatures: const {AriamiConnectFeature.preserveCastHandoff},
      onChanged: _onClientChanged,
      onAuthenticationRequired: () =>
          unawaited(_connection.handleSessionExpired()),
      onServerNotification: _handleServerNotification,
    );
    _connectedBaseUrl = info.baseUrl;
    _connectedSessionToken = sessionToken;
    _client = client;
    if (_pendingLocalTakeover) {
      _pendingLocalTakeover = false;
      client.requestLocalTakeover();
    }
    await client.connect(baseUrl: info.baseUrl, sessionToken: sessionToken);
    if (generation != _generation || connectGen != _connectGeneration) {
      await client.dispose();
      return false;
    }
    notifyListeners();
    return true;
  }

  bool _isCurrent(int generation, int connectGen) =>
      generation == _generation &&
      connectGen == _connectGeneration &&
      _playback != null;

  void _handleServerNotification(WsMessage message) {
    if (message.type == WsMessageType.listeningStatsUpdated) {
      unawaited(AccountStatsService().refreshSummary());
    } else if (message.type == WsMessageType.artistImagesChanged) {
      unawaited(ArtistImageService().loadArtistImages());
    }
    _connection.forwardWebSocketMessage(
      mobile_ws.WsMessage(
        type: message.type,
        data: message.data,
        timestamp: message.timestamp,
      ),
    );
  }

  void _requestLocalTakeover() {
    final client = _client;
    if (client == null) {
      _pendingLocalTakeover = true;
    } else if (!client.isThisDeviceActive) {
      client.requestLocalTakeover();
    }
  }

  void _onPlaybackChanged() {
    final playback = _playback;
    final client = _client;
    if (playback == null ||
        playback.isHandoffPausing ||
        (client?.isApplyingRemoteState ?? false)) {
      return;
    }
    _publishTimer?.cancel();
    _publishTimer = null;
    if (playback.isConnectRemoteActive) return;

    final trackId = playback.localCurrentSong?.id;
    final playing = playback.localIsPlaying;
    final isAlreadyActive = client?.isThisDeviceActive ?? false;
    final activate = playback.isLocalPlaybackAllowed &&
        playing &&
        !isAlreadyActive &&
        ((trackId != null && trackId != _lastTrackId) || !_lastPlaying);
    _lastTrackId = trackId;
    _lastPlaying = playing;

    final castingHere = playback.isCastActive && trackId != null;
    if ((!playing && !castingHere) ||
        trackId == null ||
        !playback.isLocalPlaybackAllowed) {
      _pendingLocalTakeover = false;
      client?.cancelLocalTakeover();
    }
    if (activate) {
      if (client == null) {
        _pendingLocalTakeover = true;
      } else {
        client.requestLocalTakeover();
      }
      return;
    }
    if (client != null && client.isThisDeviceActive) {
      client.publishState();
    }
  }

  void _onPlaybackPositionTick() {
    final playback = _playback;
    final client = _client;
    if (playback == null ||
        client == null ||
        !client.isThisDeviceActive ||
        !playback.localIsPlaying ||
        playback.isHandoffPausing ||
        client.isApplyingRemoteState ||
        playback.isConnectRemoteActive ||
        (_publishTimer?.isActive ?? false)) {
      return;
    }
    _publishTimer = Timer(const Duration(seconds: 1), () {
      _publishTimer = null;
      if (_client?.isThisDeviceActive ?? false) {
        _client?.publishState();
      }
    });
  }

  void renameThisDevice(String name) => _client?.renameThisDevice(name);
  void transferTo(String deviceId) => _client?.transferTo(deviceId);
  void sendCommand(String command, [Map<String, dynamic>? arguments]) =>
      _client?.sendCommand(command, arguments);

  void _onClientChanged() {
    _syncRemoteMirror();
    final connected = isConnected;
    final activeId = activeDeviceId;
    final error = errorMessage;
    final remoteCast = _client?.remoteSnapshot?.castDeviceName;
    final currentDevices = devices;
    if (connected == _lastUiConnected &&
        activeId == _lastUiActiveDeviceId &&
        error == _lastUiErrorMessage &&
        remoteCast == _lastUiRemoteCastName &&
        _sameDevices(_lastUiDevices, currentDevices)) {
      return;
    }
    _lastUiConnected = connected;
    _lastUiActiveDeviceId = activeId;
    _lastUiErrorMessage = error;
    _lastUiRemoteCastName = remoteCast;
    _lastUiDevices = currentDevices;
    notifyListeners();
  }

  static bool _sameDevices(
    List<AriamiConnectDevice>? a,
    List<AriamiConnectDevice> b,
  ) {
    if (a == null) return false;
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].name != b[i].name ||
          a[i].type != b[i].type ||
          a[i].isActive != b[i].isActive) {
        return false;
      }
    }
    return true;
  }

  void _syncRemoteMirror() {
    final playback = _playback;
    if (playback == null) return;
    final client = _client;
    if (client != null &&
        _connection.isConnected &&
        !client.isReconnectSuppressed &&
        !client.isSessionReady &&
        !client.hasPendingLocalTakeover &&
        !client.isApplyingRemoteState) {
      return;
    }
    final active = client?.activeDevice;
    final snapshot = client?.remoteSnapshot;
    if (client == null ||
        !client.isConnected ||
        client.isThisDeviceActive ||
        client.hasPendingLocalTakeover ||
        client.isApplyingRemoteState ||
        active == null ||
        snapshot == null) {
      playback.setConnectRemoteMirror(null);
      if (client != null && !client.isApplyingRemoteState) {
        _lastTrackId = playback.localCurrentSong?.id;
        _lastPlaying = playback.localIsPlaying;
      }
      return;
    }
    playback.setConnectRemoteMirror(
      AriamiRemotePlayback(
        snapshot: snapshot,
        deviceId: active.id,
        deviceName: active.name,
        deviceType: active.type,
        receivedAt: client.remoteSnapshotAt,
      ),
      sendCommand: client.sendCommand,
      supportsVolume:
          active.supportedCommands.contains(AriamiConnectCommand.setVolume),
    );
  }

  void _repairStaleSocket() {
    if (!_connection.isConnected) return;
    final client = _client;
    if (client == null || client.isReconnectSuppressed) {
      unawaited(_connectToCurrentEndpoint());
      return;
    }
    if (!client.isConnected) {
      client.probeConnection();
      return;
    }
    if (client.isThisDeviceActive ||
        !(client.remoteSnapshot?.isPlaying ?? false)) {
      return;
    }
    final receivedAt = client.remoteSnapshotAt;
    if (receivedAt != null &&
        DateTime.now().difference(receivedAt) >= _staleStateTimeout) {
      client.probeConnection();
    }
  }

  Future<void> refresh() => _refreshSession(notifyWhenMissing: true);

  Future<void> _refreshSession({required bool notifyWhenMissing}) async {
    if (await _connectToCurrentEndpoint()) return;
    final client = _client;
    if (client == null) {
      if (notifyWhenMissing) notifyListeners();
      return;
    }
    if (_ownsAudibleSession(client) ||
        (client.isConnected && !notifyWhenMissing)) {
      client.probeConnection();
    } else {
      await client.refreshState();
    }
    notifyListeners();
  }

  bool _ownsAudibleSession(AriamiConnectClient client) =>
      client.isConnected &&
      client.isThisDeviceActive &&
      (_playback?.localIsPlaying ?? false);

  Future<void> leave() => stop(stopLocalPlayback: true);

  Future<void> stop({bool stopLocalPlayback = false}) async {
    _generation++;
    _connectGeneration++;
    _publishTimer?.cancel();
    _publishTimer = null;
    _staleStateTimer?.cancel();
    _staleStateTimer = null;

    final playback = _playback;
    final localWasPlaying = playback != null &&
        !playback.isConnectRemoteActive &&
        playback.localIsPlaying;
    playback?.onLocalTakeoverIntent = null;
    playback?.removeListener(_onPlaybackChanged);
    playback?.positionNotifier.removeListener(_onPlaybackPositionTick);
    playback?.setConnectRemoteMirror(null);
    _playback = null;

    final serverSub = _serverSub;
    _serverSub = null;
    final connectionStateSub = _connectionStateSub;
    _connectionStateSub = null;
    final client = _client;
    _client = null;
    _connectedBaseUrl = null;
    _connectedSessionToken = null;
    _started = false;
    _pendingLocalTakeover = false;

    final clientStop = stopLocalPlayback && localWasPlaying
        ? (client == null
            ? playback.pauseLocal()
            : client.relinquishPlayback(playback.pauseLocal))
        : client?.dispose();
    await Future.wait([
      if (serverSub != null) serverSub.cancel(),
      if (connectionStateSub != null) connectionStateSub.cancel(),
      if (clientStop != null) clientStop,
    ]);
    notifyListeners();
  }
}
