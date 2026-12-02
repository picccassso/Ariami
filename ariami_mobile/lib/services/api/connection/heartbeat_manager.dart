import 'dart:async';
import '../api_client.dart';
import 'connection_state_manager.dart';

/// Manages the connection heartbeat mechanism.
///
/// Handles:
/// - Periodic heartbeat pings to the server
/// - Consecutive failure tracking
/// - Auto-reconnect attempts in auto-offline mode
/// - Connection loss detection
class HeartbeatManager {
  static const int _maxFailures = 3; // Retry 3 times before going offline
  static const Duration _connectedInterval = Duration(seconds: 30);
  static const List<Duration> _offlineIntervals = <Duration>[
    Duration(seconds: 5),
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  final ConnectionStateManager _stateManager;
  final Future<ApiClient?> Function() _apiClientProvider;
  final Future<String> Function() _deviceIdProvider;
  final Future<bool> Function() _isManualOfflineProvider;
  final Future<bool> Function() _tryRestoreConnection;
  final Future<void> Function() _onConnectionLoss;

  Timer? _heartbeatTimer;
  int _consecutiveFailures = 0;
  int _reconnectAttempt = 0;
  bool _isRunning = false;
  bool _isTickInFlight = false;

  HeartbeatManager({
    required ConnectionStateManager stateManager,
    required Future<ApiClient?> Function() apiClientProvider,
    required Future<String> Function() deviceIdProvider,
    required Future<bool> Function() isManualOfflineProvider,
    required Future<bool> Function() tryRestoreConnection,
    required Future<void> Function() onConnectionLoss,
  })  : _stateManager = stateManager,
        _apiClientProvider = apiClientProvider,
        _deviceIdProvider = deviceIdProvider,
        _isManualOfflineProvider = isManualOfflineProvider,
        _tryRestoreConnection = tryRestoreConnection,
        _onConnectionLoss = onConnectionLoss;

  bool get isRunning => _isRunning;

  int get consecutiveFailures => _consecutiveFailures;

  void start() {
    stop();
    _isRunning = true;
    _reconnectAttempt = 0;
    _scheduleNext();
  }

  void stop() {
    _isRunning = false;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void resetFailureCount() {
    _consecutiveFailures = 0;
  }

  /// Resets offline retry backoff (e.g. on foreground resume or network change)
  /// so the next background retry fires promptly instead of waiting 30s.
  void resetReconnectBackoff() {
    _reconnectAttempt = 0;
    if (_isRunning && !_stateManager.isConnected && !_isTickInFlight) {
      _scheduleNext();
    }
  }

  void _scheduleNext() {
    if (!_isRunning) return;
    _heartbeatTimer?.cancel();
    final delay = _stateManager.isConnected
        ? _connectedInterval
        : _offlineIntervals[
            _reconnectAttempt.clamp(0, _offlineIntervals.length - 1)];
    _heartbeatTimer = Timer(delay, () => unawaited(_runTick()));
  }

  Future<void> _runTick() async {
    if (!_isRunning || _isTickInFlight) return;
    _isTickInFlight = true;
    try {
      await _sendHeartbeat();
    } finally {
      _isTickInFlight = false;
      if (_isRunning) {
        _scheduleNext();
      }
    }
  }

  Future<void> _sendHeartbeat() async {
    if (_stateManager.isManuallyDisconnected) return;

    if (await _isManualOfflineProvider()) {
      return;
    }

    // Check if we're in auto offline mode (disconnected but should auto-reconnect)
    if (!_stateManager.isConnected) {
      await _handleAutoReconnect();
      return;
    }

    _reconnectAttempt = 0;
    final apiClient = await _apiClientProvider();
    if (apiClient == null) return;

    try {
      final deviceId = await _deviceIdProvider();
      await apiClient.ping(deviceId: deviceId);

      if (_consecutiveFailures > 0) {
        _consecutiveFailures = 0;
      }
    } catch (e) {
      _consecutiveFailures++;

      if (_consecutiveFailures >= _maxFailures) {
        _consecutiveFailures = 0; // Reset for next time
        await _onConnectionLoss();
      }
    }
  }

  Future<void> _handleAutoReconnect() async {
    final restored = await _tryRestoreConnection();
    if (restored) {
      _reconnectAttempt = 0;
    } else if (_reconnectAttempt < _offlineIntervals.length - 1) {
      _reconnectAttempt++;
    }
  }

  void dispose() {
    stop();
  }
}
