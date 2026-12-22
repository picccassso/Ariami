import 'dart:async';

import 'package:ariami_core/services/update/server_update_checker.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/server_info.dart';
import 'api/connection_service.dart';
import 'offline/offline_playback_service.dart';

class ServerUpdateService extends ChangeNotifier {
  static final ServerUpdateService _instance = ServerUpdateService._internal();
  factory ServerUpdateService() => _instance;
  ServerUpdateService._internal({
    ServerUpdateChecker? checker,
    DateTime Function()? now,
  })  : _checker = checker ?? ServerUpdateChecker(),
        _now = now ?? DateTime.now;

  static const _dismissedVersionKey = 'mobile_dismissed_server_update_version';
  static const _cachedLatestVersionKey = 'mobile_cached_latest_server_version';
  static const _cachedReleaseUrlKey =
      'mobile_cached_latest_server_release_url';
  static const _cachedCheckedAtKey = 'mobile_cached_latest_server_checked_at';
  static const _cacheTtl = Duration(hours: 6);

  final ServerUpdateChecker _checker;
  final DateTime Function() _now;
  final _connection = ConnectionService();
  final _offline = OfflinePlaybackService();

  bool _started = false;
  bool _checking = false;
  String? _dismissedVersion;
  String? _cachedLatestVersion;
  String? _cachedReleaseUrl;
  DateTime? _cachedCheckedAt;
  ServerUpdateInfo? _availableUpdate;

  StreamSubscription<ServerInfo?>? _serverInfoSub;
  StreamSubscription<bool>? _connectionStateSub;
  StreamSubscription<OfflineMode>? _offlineSub;

  ServerUpdateInfo? get availableUpdate => _availableUpdate;
  bool get isContainerized => _connection.serverInfo?.isContainerized ?? false;
  bool get shouldShowBanner =>
      _availableUpdate != null &&
      _availableUpdate!.latestVersion != _dismissedVersion;

  Future<void> start() async {
    if (_started) return;
    _started = true;

    final prefs = await SharedPreferences.getInstance();
    _dismissedVersion = prefs.getString(_dismissedVersionKey);
    _cachedLatestVersion = prefs.getString(_cachedLatestVersionKey);
    _cachedReleaseUrl = prefs.getString(_cachedReleaseUrlKey);
    final checkedAtRaw = prefs.getString(_cachedCheckedAtKey);
    _cachedCheckedAt =
        checkedAtRaw != null ? DateTime.tryParse(checkedAtRaw)?.toUtc() : null;

    _serverInfoSub = _connection.serverInfoStream.listen((_) {
      _recomputeFromState();
      unawaited(checkNow());
    });
    _connectionStateSub = _connection.connectionStateStream.listen((_) {
      _recomputeFromState();
      unawaited(checkNow());
    });
    _offlineSub = _offline.offlineModeStream.listen((_) {
      _recomputeFromState();
    });

    _recomputeFromState();
    unawaited(checkNow());
  }

  Future<void> dismissCurrentUpdate() async {
    final latest = _availableUpdate?.latestVersion;
    if (latest == null) return;
    _dismissedVersion = latest;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dismissedVersionKey, latest);
  }

  Future<void> checkNow({bool force = false}) async {
    if (!_started || _checking) return;
    final info = _connection.serverInfo;
    if (info == null ||
        !_connection.isConnected ||
        _offline.isOfflineModeEnabled) {
      return;
    }

    final now = _now().toUtc();
    final serverProvided = info.serverUpdate;
    final serverInfoFresh = serverProvided != null &&
        serverProvided.currentVersion == info.version &&
        serverProvided.checkedAt != null &&
        now.difference(serverProvided.checkedAt!) < _cacheTtl;
    final cacheFresh = _cachedLatestVersion != null &&
        _cachedCheckedAt != null &&
        now.difference(_cachedCheckedAt!) < _cacheTtl;

    if (!force && (serverInfoFresh || cacheFresh)) {
      _recomputeFromState();
      return;
    }

    _checking = true;
    try {
      final result = await _checker.check(
        currentVersion: info.version,
        forceRefresh: force,
      );
      if (result == null) return;

      _cachedLatestVersion = result.latestVersion;
      _cachedReleaseUrl = result.releaseUrl;
      _cachedCheckedAt = result.checkedAt ?? _now().toUtc();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cachedLatestVersionKey, _cachedLatestVersion!);
      await prefs.setString(_cachedReleaseUrlKey, _cachedReleaseUrl!);
      await prefs.setString(
        _cachedCheckedAtKey,
        _cachedCheckedAt!.toIso8601String(),
      );

      _recomputeFromState();
    } finally {
      _checking = false;
    }
  }

  void _recomputeFromState() {
    final info = _connection.serverInfo;
    ServerUpdateInfo? next;

    if (info != null &&
        _connection.isConnected &&
        !_offline.isOfflineModeEnabled) {
      final serverUpdate = info.serverUpdate;
      final cachedUpdate = _cachedLatestVersion != null
          ? ServerUpdateInfo(
              currentVersion: info.version,
              latestVersion: _cachedLatestVersion!,
              releaseUrl: _cachedReleaseUrl ?? kDefaultAriamiReleasesUrl,
              checkedAt: _cachedCheckedAt,
            )
          : null;

      ServerUpdateInfo? chosen;
      if (serverUpdate != null && serverUpdate.currentVersion == info.version) {
        if (cachedUpdate == null ||
            compareSemver(
                    serverUpdate.latestVersion, cachedUpdate.latestVersion) >=
                0) {
          chosen = serverUpdate;
        } else {
          chosen = cachedUpdate;
        }
      } else {
        chosen = cachedUpdate;
      }

      if (chosen != null && chosen.updateAvailable) {
        next = chosen;
      }
    }

    if (next != _availableUpdate) {
      _availableUpdate = next;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _serverInfoSub?.cancel();
    _connectionStateSub?.cancel();
    _offlineSub?.cancel();
    _checker.close();
    super.dispose();
  }
}
