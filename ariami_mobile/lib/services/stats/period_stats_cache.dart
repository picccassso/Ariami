import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../models/server_info.dart';

class PeriodStatsCache {
  factory PeriodStatsCache() => _instance;

  PeriodStatsCache.withPreferences(
    SharedPreferences preferences, {
    int maxEntries = 64,
    DateTime Function()? now,
  })  : _preferences = preferences,
        _maxEntries = maxEntries,
        _now = now ?? DateTime.now;

  PeriodStatsCache._()
      : _maxEntries = 64,
        _now = DateTime.now;

  static final PeriodStatsCache _instance = PeriodStatsCache._();
  static const _dataKeyPrefix = 'stats_period_cache_v1_data_';
  static const _manifestKey = 'stats_period_cache_v1_manifest';

  SharedPreferences? _preferences;
  final int _maxEntries;
  final DateTime Function() _now;
  Future<void> _pendingMutation = Future<void>.value();

  static String? scopeFor({
    required String? userId,
    required ServerInfo? serverInfo,
  }) {
    final user = userId?.trim();
    if (user == null || user.isEmpty || serverInfo == null) return null;

    final endpoints = {
      for (final e in [
        serverInfo.publicOrigin,
        serverInfo.lanServer,
        serverInfo.tailscaleServer,
        serverInfo.server,
      ])
        if (e != null && e.trim().isNotEmpty) e.trim().toLowerCase(),
    }.toList()
      ..sort();

    return [
      user,
      serverInfo.name.trim().toLowerCase(),
      '${serverInfo.port}',
      endpoints.join(','),
    ].join('|');
  }

  Future<Map<String, dynamic>?> read({
    required String scope,
    required String from,
    required String to,
  }) async {
    await _pendingMutation;
    try {
      final encoded = (await _prefs()).getString(_dataKey(scope, from, to));
      if (encoded == null) return null;
      final decoded = jsonDecode(encoded);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> write({
    required String scope,
    required String from,
    required String to,
    required Map<String, dynamic> stats,
  }) =>
      _mutate(() async {
        final prefs = await _prefs();
        final key = _dataKey(scope, from, to);
        await prefs.setString(key, jsonEncode(stats));

        final manifest = _readManifest(prefs);
        manifest[key] = _ManifestEntry(
          scope: scope,
          savedAtMs: _now().millisecondsSinceEpoch,
        );

        if (manifest.length > _maxEntries) {
          final oldest = manifest.entries.toList()
            ..sort((a, b) => a.value.savedAtMs.compareTo(b.value.savedAtMs));
          for (final entry in oldest.take(manifest.length - _maxEntries)) {
            await prefs.remove(entry.key);
            manifest.remove(entry.key);
          }
        }
        await _persistManifest(prefs, manifest);
      });

  Future<void> clearScope(String? scope) {
    if (scope == null || scope.isEmpty) return Future<void>.value();
    return _mutate(() async {
      final prefs = await _prefs();
      final manifest = _readManifest(prefs);
      final keys = [
        for (final e in manifest.entries)
          if (e.value.scope == scope) e.key,
      ];
      for (final key in keys) {
        await prefs.remove(key);
        manifest.remove(key);
      }
      await _persistManifest(prefs, manifest);
    });
  }

  Future<void> clearAll() => _mutate(() async {
        final prefs = await _prefs();
        for (final key in _readManifest(prefs).keys) {
          await prefs.remove(key);
        }
        await prefs.remove(_manifestKey);
      });

  Future<SharedPreferences> _prefs() async =>
      _preferences ??= await SharedPreferences.getInstance();

  Future<void> _mutate(Future<void> Function() action) {
    final op = _pendingMutation.then((_) => action());
    _pendingMutation = op.catchError((_) {});
    return op;
  }

  Map<String, _ManifestEntry> _readManifest(SharedPreferences prefs) {
    try {
      final encoded = prefs.getString(_manifestKey);
      if (encoded == null) return {};
      final decoded = jsonDecode(encoded);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.key is String && e.value is Map)
            e.key as String: _ManifestEntry.fromJson(
              Map<String, dynamic>.from(e.value as Map),
            ),
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _persistManifest(
    SharedPreferences prefs,
    Map<String, _ManifestEntry> manifest,
  ) =>
      manifest.isEmpty
          ? prefs.remove(_manifestKey)
          : prefs.setString(
              _manifestKey,
              jsonEncode({
                for (final e in manifest.entries) e.key: e.value.toJson(),
              }),
            );

  String _dataKey(String scope, String from, String to) {
    final encoded = base64Url.encode(utf8.encode(scope)).replaceAll('=', '');
    return '$_dataKeyPrefix${encoded}_${from}_$to';
  }
}

class _ManifestEntry {
  const _ManifestEntry({required this.scope, required this.savedAtMs});

  final String scope;
  final int savedAtMs;

  Map<String, dynamic> toJson() => {'scope': scope, 'savedAtMs': savedAtMs};

  factory _ManifestEntry.fromJson(Map<String, dynamic> json) => _ManifestEntry(
        scope: json['scope'] as String? ?? '',
        savedAtMs: (json['savedAtMs'] as num?)?.toInt() ?? 0,
      );
}
