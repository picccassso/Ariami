import 'dart:async';
import 'dart:io';

import '../quality/network_monitor_service.dart';

class EndpointResolver {
  static final EndpointResolver _instance = EndpointResolver._internal();
  factory EndpointResolver() => _instance;
  EndpointResolver._internal();

  final _controller = StreamController<String>.broadcast();
  Timer? _timer;
  StreamSubscription<NetworkType>? _networkSubscription;
  String? _lanIp;
  String? _primaryIp;
  int? _port;
  String? _activeIp;
  bool _isProbing = false;
  bool _isMonitoring = false;
  bool _pollingEnabled = true;

  bool get _hasAlternateLanEndpoint =>
      _lanIp != null && _lanIp!.isNotEmpty && _lanIp != _primaryIp;

  Stream<String> get endpointChangedStream => _controller.stream;

  void configure({
    required String primaryIp,
    String? lanIp,
    required int port,
    String? activeIp,
  }) {
    _primaryIp = primaryIp;
    _lanIp = lanIp;
    _port = port;
    _activeIp = activeIp ?? primaryIp;
  }

  Future<String> resolve() async {
    final primaryIp = _primaryIp;
    final port = _port;
    if (primaryIp == null || port == null) {
      throw StateError('EndpointResolver used before configure()');
    }
    final lanIp = _lanIp;
    if (lanIp == null || lanIp.isEmpty || lanIp == primaryIp) return primaryIp;
    return await _isReachable(lanIp, port) ? lanIp : primaryIp;
  }

  void startMonitoring() {
    stopMonitoring();
    if (_primaryIp == null || _port == null) return;
    _isMonitoring = true;
    _syncPollingTimer();
    _networkSubscription = NetworkMonitorService()
        .networkTypeStream
        .listen((_) => unawaited(_probeNow()));
    unawaited(_probeNow());
  }

  void setPollingEnabled(bool enabled) {
    if (_pollingEnabled == enabled) return;
    _pollingEnabled = enabled;
    _syncPollingTimer();
    if (enabled && _isMonitoring) unawaited(_probeNow());
  }

  void _syncPollingTimer() {
    _timer?.cancel();
    _timer = null;
    if (!_isMonitoring || !_pollingEnabled || !_hasAlternateLanEndpoint) return;
    _timer = Timer.periodic(
      const Duration(seconds: 60),
      (_) => unawaited(_probeNow()),
    );
  }

  void stopMonitoring() {
    _isMonitoring = false;
    _timer?.cancel();
    _timer = null;
    _networkSubscription?.cancel();
    _networkSubscription = null;
    _isProbing = false;
  }

  Future<void> _probeNow() async {
    if (_isProbing || _primaryIp == null || _port == null) return;
    _isProbing = true;
    try {
      final resolvedIp = await resolve();
      if (resolvedIp == _activeIp) return;
      _activeIp = resolvedIp;
      _controller.add(resolvedIp);
    } finally {
      _isProbing = false;
    }
  }

  Future<bool> _isReachable(String host, int port) async {
    try {
      final socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 800),
      );
      await socket.close();
      return true;
    } catch (_) {
      return false;
    }
  }
}
