import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

enum NetworkType { wifi, mobile, none }

class NetworkMonitorService {
  static final NetworkMonitorService _instance =
      NetworkMonitorService._internal();
  factory NetworkMonitorService() => _instance;
  NetworkMonitorService._internal();

  final Connectivity _connectivity = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  NetworkType _currentNetworkType = NetworkType.none;
  final _networkTypeController = StreamController<NetworkType>.broadcast();
  Future<void>? _initFuture;

  Stream<NetworkType> get networkTypeStream => _networkTypeController.stream;
  NetworkType get currentNetworkType => _currentNetworkType;
  bool get isOnWifi => _currentNetworkType == NetworkType.wifi;
  bool get isOnMobileData => _currentNetworkType == NetworkType.mobile;
  bool get isOffline => _currentNetworkType == NetworkType.none;

  Future<void> initialize() => _initFuture ??= _initialize();

  @visibleForTesting
  void resetForTesting() {
    _subscription?.cancel();
    _subscription = null;
    _initFuture = null;
    _currentNetworkType = NetworkType.none;
  }

  Future<void> _initialize() async {
    _updateNetworkType(await _connectivity.checkConnectivity());
    _subscription =
        _connectivity.onConnectivityChanged.listen(_updateNetworkType);
  }

  void _updateNetworkType(List<ConnectivityResult> results) {
    final next = (results.isEmpty || results.contains(ConnectivityResult.none))
        ? NetworkType.none
        : results.contains(ConnectivityResult.wifi)
            ? NetworkType.wifi
            : results.contains(ConnectivityResult.mobile)
                ? NetworkType.mobile
                : results.contains(ConnectivityResult.ethernet)
                    ? NetworkType.wifi
                    : NetworkType.mobile;

    if (_currentNetworkType != next) {
      _currentNetworkType = next;
      _networkTypeController.add(next);
    }
  }

  void dispose() {
    _subscription?.cancel();
    _networkTypeController.close();
  }
}
