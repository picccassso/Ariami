import 'dart:async';

import '../../../models/server_info.dart';

class ConnectionStateManager {
  bool _isConnected = false;
  bool _isManuallyDisconnected = false;
  ServerInfo? _serverInfo;
  String? _lastRestoreFailureCode;
  String? _lastRestoreFailureMessage;
  Map<String, dynamic>? _lastRestoreFailureDetails;

  final _connectionStateController = StreamController<bool>.broadcast();
  final _serverInfoController = StreamController<ServerInfo?>.broadcast();

  bool get isConnected => _isConnected;
  bool get isManuallyDisconnected => _isManuallyDisconnected;
  ServerInfo? get serverInfo => _serverInfo;
  bool get hasServerInfo => _serverInfo != null;
  String? get lastRestoreFailureCode => _lastRestoreFailureCode;
  String? get lastRestoreFailureMessage => _lastRestoreFailureMessage;
  Map<String, dynamic>? get lastRestoreFailureDetails =>
      _lastRestoreFailureDetails;
  bool get didLastRestoreFailForAuth =>
      _lastRestoreFailureCode == 'AUTH_REQUIRED' ||
      _lastRestoreFailureCode == 'SESSION_EXPIRED';

  Stream<bool> get connectionStateStream => _connectionStateController.stream;
  Stream<ServerInfo?> get serverInfoStream => _serverInfoController.stream;

  void setConnected(bool value) {
    if (_isConnected == value) return;
    _isConnected = value;
    _connectionStateController.add(value);
  }

  void setManuallyDisconnected(bool value) => _isManuallyDisconnected = value;

  void setServerInfo(ServerInfo? serverInfo) {
    _serverInfo = serverInfo;
    _serverInfoController.add(serverInfo);
  }

  void updateServerIp(String newIp) {
    final current = _serverInfo;
    if (current != null && current.server != newIp) {
      _serverInfo = current.withServer(newIp);
    }
  }

  void setRestoreFailure({
    required String code,
    required String message,
    Map<String, dynamic>? details,
  }) {
    _lastRestoreFailureCode = code;
    _lastRestoreFailureMessage = message;
    _lastRestoreFailureDetails = details;
  }

  void clearRestoreFailure() {
    _lastRestoreFailureCode = null;
    _lastRestoreFailureMessage = null;
    _lastRestoreFailureDetails = null;
  }

  void resetConnectionState() {
    _isConnected = false;
    _isManuallyDisconnected = false;
  }

  void dispose() {
    _connectionStateController.close();
    _serverInfoController.close();
  }
}
