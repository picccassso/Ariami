import 'dart:async';

import 'package:ariami_core/services/connect/connect_client.dart';
import 'package:ariami_core/services/connect/remote_playback.dart';
import 'package:ariami_core/models/connect_models.dart';
import 'package:ariami_core/models/websocket_models.dart';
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

  final ConnectionService _connection = ConnectionService();
  AriamiConnectClient? _client;
  PlaybackManager? _playback;
  StreamSubscription<dynamic>? _serverSubscription;
  StreamSubscription<bool>? _connectionStateSubscription;
  Timer? _publishTimer;
  Timer? _staleStateTimer;
  String? _lastTrackId;
  bool _lastPlaying = false;
  String? _connectedBaseUrl;
  String? _connectedSessionToken;
  bool _started = false;
  bool _pendingLocalTakeover = false;
  int _generation = 0;
  int _connectGeneration = 0;

  List<AriamiConnectDevice> get devices =>
      _client?.devices ?? const <AriamiConnectDevice>[];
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
      playback.addListener(_onPlaybackChanged);
      playback.positionNotifier.addListener(_onPlaybackPositionTick);
      _serverSubscription = _connection.serverInfoStream.listen((_) {
        unawaited(_connectToCurrentEndpoint());
      });
      _connectionStateSubscription =
          _connection.connectionStateStream.listen((connected) {
        if (connected) {
          unawaited(_onConnectionRestored());
        } else {
          _syncRemoteMirror();
          notifyListeners();
        }
      });
      _staleStateTimer = Timer.periodic(
        _staleCheckInterval,
        (_) => _repairStaleSocket(),
      );
    }
    await _connectToCurrentEndpoint();
  }

  Future<void> _onConnectionRestored() async {
    final created = await _connectToCurrentEndpoint();
    if (created) return;
    final client = _client;
    if (client == null) return;
    if (_ownsAudibleSession(client)) {
      client.probeConnection();
    } else {
      await client.refreshState();
    }
    notifyListeners();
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
    if (generation != _generation ||
        connectGen != _connectGeneration ||
        _playback == null) {
      return false;
    }
    final deviceId = await _connection.getCurrentDeviceId();
    final deviceName = await _connection.getCurrentDeviceName();
    if (generation != _generation ||
        connectGen != _connectGeneration ||
        _playback == null) {
      return false;
    }
    if (kDebugMode) {
      AriamiConnectClient.logger =
          (message) => debugPrint('[Connect] $message');
    }
    final client = AriamiConnectClient(
      deviceId: deviceId,
      deviceName: deviceName,
      clientType: 'mobile',
      snapshotProvider: () => playback.connectSnapshot,
      applySnapshot: playback.applyConnectSnapshot,
      handleCommand: _handleCommand,
      pauseForTransfer: playback.pauseLocal,
      supportedCommands: PlaybackManager.connectSupportedCommands,
      supportedFeatures: const <String>{
        AriamiConnectFeature.preserveCastHandoff,
      },
      onChanged: _onClientChanged,
      onAuthenticationRequired: () =>
          unawaited(_connection.handleSessionExpired()),
      onServerNotification: (message) {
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
      },
    );
    _connectedBaseUrl = info.baseUrl;
    _connectedSessionToken = sessionToken;
    _client = client;
    if (_pendingLocalTakeover) {
      _pendingLocalTakeover = false;
      client.requestLocalTakeover();
    }
    await client.connect(
      baseUrl: info.baseUrl,
      sessionToken: sessionToken,
    );
    if (generation != _generation || connectGen != _connectGeneration) {
      await client.dispose();
      return false;
    }
    notifyListeners();
    return true;
  }

  void _onPlaybackChanged() {
    final playback = _playback;
    final client = _client;
    if (playback == null || (client?.isApplyingRemoteState ?? false)) {
      return;
    }
    _publishTimer?.cancel();
    _publishTimer = null;
    // While mirroring another device there is no local playback worth
    // publishing; the mirror's own notifications must not look like takeovers.
    if (playback.isConnectRemoteActive) return;
    final trackId = playback.localCurrentSong?.id;
    final playing = playback.localIsPlaying;
    // Starting music locally is a takeover; a mere track change while paused
    // (e.g. queueing into an empty queue) is not.
    final activate = playback.isLocalPlaybackAllowed &&
        ((playing && trackId != null && trackId != _lastTrackId) ||
            (playing &&
                !_lastPlaying &&
                !(client?.isThisDeviceActive ?? false)));
    _lastTrackId = trackId;
    _lastPlaying = playing;
    if (!playing || trackId == null || !playback.isLocalPlaybackAllowed) {
      _pendingLocalTakeover = false;
      client?.cancelLocalTakeover();
    }
    if (activate) {
      // Publish takeovers immediately so the hub pauses the old device and
      // confirms this one as active before stale remote state can flash back.
      if (client == null) {
        _pendingLocalTakeover = true;
      } else {
        client.requestLocalTakeover();
      }
      return;
    }
    client?.publishState();
  }

  void _onPlaybackPositionTick() {
    final playback = _playback;
    final client = _client;
    if (playback == null ||
        client == null ||
        client.isApplyingRemoteState ||
        playback.isConnectRemoteActive ||
        (_publishTimer?.isActive ?? false)) {
      return;
    }
    _publishTimer = Timer(const Duration(seconds: 1), () {
      _publishTimer = null;
      _client?.publishState();
    });
  }

  Future<void> _handleCommand(
      String command, Map<String, dynamic> arguments) async {
    await _playback?.handleConnectCommand(command, arguments);
  }

  /// Renames this phone across the account: the server persists the name and
  /// pushes the updated device list to every Ariami Connect client.
  void renameThisDevice(String name) => _client?.renameThisDevice(name);

  void _onClientChanged() {
    _syncRemoteMirror();
    notifyListeners();
  }

  /// Feeds the playback manager a mirror of the active device's playback
  /// whenever another device owns the session, and clears it otherwise.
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

  void transferTo(String deviceId) => _client?.transferTo(deviceId);
  void sendCommand(String command, [Map<String, dynamic>? arguments]) =>
      _client?.sendCommand(command, arguments);

  /// How often a mirroring device checks that remote state is still arriving,
  /// and how long a silence has to last before the socket counts as dead. The
  /// active device republishes on every change and at least once per ping
  /// (20s), so a playing remote that has gone quiet this long is unreachable.
  static const _staleCheckInterval = Duration(seconds: 15);
  static const _staleStateTimeout = Duration(seconds: 30);

  /// Repairs a missing, suppressed, disconnected, or OS-suspended socket.
  /// Android can freeze a backgrounded process's connection with no close
  /// event, leaving the client "connected" while every state push is lost.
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
    if (client.isThisDeviceActive) return;
    // Only a playing remote guarantees a steady stream of updates to miss.
    if (!(client.remoteSnapshot?.isPlaying ?? false)) return;
    final receivedAt = client.remoteSnapshotAt;
    if (receivedAt == null ||
        DateTime.now().difference(receivedAt) < _staleStateTimeout) {
      return;
    }
    client.probeConnection();
  }

  /// Reloads the authoritative Connect session after a foreground resume or
  /// manual refresh. This also repairs sockets left half-open while the mobile
  /// process was suspended in the background.
  Future<void> refresh() async {
    final created = await _connectToCurrentEndpoint();
    if (created) return;
    final client = _client;
    if (client != null) {
      if (_ownsAudibleSession(client)) {
        client.probeConnection();
      } else {
        await client.refreshState();
      }
    }
    notifyListeners();
  }

  /// Whether this phone is the audible owner of the Connect session.
  ///
  /// [AriamiConnectClient.refreshState] repairs a suspended socket by closing
  /// and reopening it, which the hub cannot tell apart from the owner dying:
  /// it fails the playing session over immediately and then pauses this device
  /// as the former owner the moment it reconnects. An owner that is still
  /// audible therefore leaves its socket alone and lets the ping/liveness
  /// timers reconnect if the socket really is dead.
  bool _ownsAudibleSession(AriamiConnectClient client) =>
      client.isConnected &&
      client.isThisDeviceActive &&
      (_playback?.localIsPlaying ?? false);

  /// Silences this phone and leaves Connect without publishing a final paused
  /// snapshot, allowing the hub to continue a playing session elsewhere.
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
    playback?.removeListener(_onPlaybackChanged);
    playback?.positionNotifier.removeListener(_onPlaybackPositionTick);
    playback?.setConnectRemoteMirror(null);
    _playback = null;
    final serverSubscription = _serverSubscription;
    _serverSubscription = null;
    final connectionStateSubscription = _connectionStateSubscription;
    _connectionStateSubscription = null;
    final client = _client;
    _client = null;
    _connectedBaseUrl = null;
    _connectedSessionToken = null;
    _started = false;
    _pendingLocalTakeover = false;
    final serverStop = serverSubscription?.cancel();
    final connectionStateStop = connectionStateSubscription?.cancel();
    Future<void>? clientStop;
    if (stopLocalPlayback && localWasPlaying) {
      clientStop = client == null
          ? playback.pauseLocal()
          : client.relinquishPlayback(playback.pauseLocal);
    } else {
      clientStop = client?.dispose();
    }
    await Future.wait(<Future<void>>[
      if (serverStop != null) serverStop,
      if (connectionStateStop != null) connectionStateStop,
      if (clientStop != null) clientStop,
    ]);
    notifyListeners();
  }
}
