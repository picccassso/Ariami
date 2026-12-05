import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../models/server_info.dart';
import '../../models/websocket_models.dart';
import '../offline/offline_playback_service.dart';

class WebSocketService {
  OfflinePlaybackService get _offlineService => OfflinePlaybackService();

  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  ServerInfo? _serverInfo;
  bool _isConnected = false;
  Timer? _reconnectTimer;
  Timer? _pingTimer;

  void Function()? onReconnected;
  void Function()? onDisconnected;
  Future<void> Function(int? closeCode, String? closeReason)?
      onSessionInvalidated;
  void Function(WsMessage message)? onMessage;

  final _messageController = StreamController<WsMessage>.broadcast();

  Stream<WsMessage> get messages => _messageController.stream;
  bool get isConnected => _isConnected;

  Future<void> connect(ServerInfo serverInfo) async {
    if (_isConnected) return;
    _serverInfo = serverInfo;

    try {
      _channel = WebSocketChannel.connect(Uri.parse('${serverInfo.wsUrl}/api/ws'));
      _subscription = _channel!.stream.listen(
        _handleMessage,
        onError: _handleError,
        onDone: _handleDisconnect,
      );
      _isConnected = true;
      _startPingTimer();
    } catch (e) {
      debugPrint('WebSocket connection failed: $e');
      _scheduleReconnect();
    }
  }

  void disconnect() {
    _stopPingTimer();
    _stopReconnectTimer();
    _subscription?.cancel();
    _subscription = null;
    _channel?.sink.close();
    _channel = null;
    _isConnected = false;
    _serverInfo = null;
  }

  void _handleMessage(dynamic rawMessage) {
    try {
      final message = WsMessage.fromJson(
        jsonDecode(rawMessage as String) as Map<String, dynamic>,
      );
      if (message.type == WsMessageType.pong) return;
      _messageController.add(message);
      onMessage?.call(message);
    } catch (e) {
      debugPrint('Error parsing WebSocket message: $e');
    }
  }

  void _handleError(dynamic error) {
    debugPrint('WebSocket error: $error');
    _isConnected = false;
    _stopPingTimer();
    if (!_offlineService.isManualOfflineModeEnabled) _scheduleReconnect();
  }

  void _handleDisconnect() {
    final closeCode = _channel?.closeCode;
    final closeReason = _channel?.closeReason;
    _isConnected = false;
    _stopPingTimer();

    if (closeCode == 4001 || closeCode == 4002) {
      _stopReconnectTimer();
      if (onSessionInvalidated != null) {
        unawaited(onSessionInvalidated!(closeCode, closeReason));
      }
      return;
    }

    onDisconnected?.call();
    _scheduleReconnect();
  }

  void sendMessage(WsMessage message) {
    if (!_isConnected || _channel == null) return;
    try {
      _channel!.sink.add(jsonEncode(message.toJson()));
    } catch (e) {
      debugPrint('Error sending WebSocket message: $e');
    }
  }

  void _startPingTimer() {
    _stopPingTimer();
    _pingTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => sendMessage(PingMessage()),
    );
  }

  void _stopPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = null;
  }

  void _scheduleReconnect() {
    if (_serverInfo == null || _offlineService.isManualOfflineModeEnabled) {
      return;
    }
    _stopReconnectTimer();
    _reconnectTimer = Timer(const Duration(seconds: 5), _attemptReconnect);
  }

  Future<void> _attemptReconnect() async {
    if (_serverInfo == null || _offlineService.isManualOfflineModeEnabled) {
      return;
    }
    final wasConnected = _isConnected;
    await connect(_serverInfo!);
    if (_isConnected && !wasConnected) onReconnected?.call();
  }

  void _stopReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void dispose() {
    disconnect();
    _messageController.close();
  }
}
