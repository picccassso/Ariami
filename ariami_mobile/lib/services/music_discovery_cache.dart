import 'dart:convert';

import 'package:ariami_core/ariami_core.dart'
    show
        MusicDiscoveryPreferences,
        MusicRecommendation,
        MusicRecommendationSnapshot,
        OwnedMusicIndex,
        OwnedMusicTrack;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/server_info.dart';

class MusicDiscoveryCache {
  const MusicDiscoveryCache();

  static const cacheKey = 'mobile_music_discovery_cache_v9';
  static const lastScopeKey = 'mobile_music_discovery_last_scope_v1';
  static const dismissedKey = 'mobile_music_discovery_dismissed_v1';
  static const wishlistKey = 'mobile_music_discovery_wishlist_v1';
  static const maxEntries = 8;
  static const legacyCachePrefixes = <String>[
    'mobile_music_discovery_cache_v1_',
    'mobile_music_discovery_cache_v2_',
    'mobile_music_discovery_cache_v3_',
    'mobile_music_discovery_cache_v4_',
    'mobile_music_discovery_cache_v5_',
    'mobile_music_discovery_cache_v6_',
    'mobile_music_discovery_cache_v7_',
    'mobile_music_discovery_cache_v8_',
  ];

  static String scopeFor({required ServerInfo? serverInfo, String? userId}) {
    final user = _normalizeUser(userId);
    if (serverInfo == null) return 'offline|$user';
    final endpoints = _endpointsFor(serverInfo).toList()..sort();
    return '$user|${serverInfo.name.trim().toLowerCase()}|${serverInfo.port}|${endpoints.join(',')}';
  }

  static List<String> scopesFor(
    SharedPreferences prefs, {
    required ServerInfo? serverInfo,
    String? userId,
  }) {
    final user = _normalizeUser(userId);
    final lastScope = prefs.getString(lastScopeKey);
    if (serverInfo == null) {
      return {
        if (lastScope != null && lastScope.startsWith('$user|')) lastScope,
        'offline|$user',
      }.toList(growable: false);
    }

    final prefix = '$user|${serverInfo.name.trim().toLowerCase()}|${serverInfo.port}|';
    final endpoints = _endpointsFor(serverInfo);
    return {
      scopeFor(serverInfo: serverInfo, userId: userId),
      for (final endpoint in endpoints) '$prefix$endpoint',
      if (lastScope != null &&
          lastScope.startsWith(prefix) &&
          _sharesEndpoint(lastScope, endpoints))
        lastScope,
    }.toList(growable: false);
  }

  Future<MusicRecommendationSnapshot?> readSnapshot(
    SharedPreferences prefs, {
    required MusicDiscoveryPreferences preferences,
    required List<String> scopes,
  }) async {
    await removeLegacyCaches(prefs);
    if (scopes.isEmpty) return null;
    final entries = await _readLruEntries(prefs);
    if (entries.isEmpty) return null;

    for (final scope in scopes) {
      final targetKey = _entryKey(scope, preferences);
      final index = entries.indexWhere((e) => e['key'] == targetKey);
      if (index == -1) continue;
      final matched = entries[index];
      final rawSnapshot = matched['snapshot'];
      if (rawSnapshot is Map) {
        try {
          final parsed = MusicRecommendationSnapshot.fromJson(
            Map<String, dynamic>.from(rawSnapshot),
          );
          if (index != entries.length - 1) {
            entries
              ..removeAt(index)
              ..add(matched);
            await _writeLruEntries(prefs, entries);
          }
          return parsed;
        } catch (_) {}
      }
      entries.removeAt(index);
      await _writeLruEntries(prefs, entries);
    }
    return null;
  }

  Future<void> writeSnapshot(
    SharedPreferences prefs, {
    required String scope,
    required MusicDiscoveryPreferences preferences,
    required MusicRecommendationSnapshot snapshot,
  }) async {
    await removeLegacyCaches(prefs);
    final key = _entryKey(scope, preferences);
    final entries = (await _readLruEntries(prefs))
      ..removeWhere((e) => e['key'] == key)
      ..add({'key': key, 'snapshot': snapshot.toJson()});
    if (entries.length > maxEntries) {
      entries.removeRange(0, entries.length - maxEntries);
    }
    await _writeLruEntries(prefs, entries);
    if (!scope.startsWith('offline|')) {
      await prefs.setString(lastScopeKey, scope);
    }
  }

  static MusicRecommendationSnapshot filterOwnedRecommendations(
    MusicRecommendationSnapshot snapshot,
    Iterable<OwnedMusicTrack> ownedTracks,
  ) {
    final filtered = filterOwnedWishlist(snapshot.recommendations, ownedTracks);
    return identical(filtered, snapshot.recommendations)
        ? snapshot
        : MusicRecommendationSnapshot(
            generatedAt: snapshot.generatedAt,
            recommendations: filtered,
            artistSeeds: snapshot.artistSeeds,
            trackSeeds: snapshot.trackSeeds,
          );
  }

  static List<MusicRecommendation> filterOwnedWishlist(
    List<MusicRecommendation> items,
    Iterable<OwnedMusicTrack> ownedTracks,
  ) {
    if (items.isEmpty) return items;
    final owned = OwnedMusicIndex(ownedTracks);
    if (owned.isEmpty) return items;
    final filtered = items
        .where((item) => !owned.containsRecommendation(item))
        .toList(growable: false);
    return filtered.length == items.length ? items : filtered;
  }

  static String keyFor(MusicRecommendation item) => item.identityKey;

  Future<List<MusicRecommendation>> readWishlist(SharedPreferences prefs) async {
    final raw = prefs.getString(wishlistKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(MusicRecommendation.fromJson)
            .where((item) =>
                item.name.trim().isNotEmpty && item.lastFmUrl.hasScheme)
            .toList(growable: false);
      }
    } catch (_) {
      await prefs.remove(wishlistKey);
    }
    return const [];
  }

  Future<void> writeWishlist(
    SharedPreferences prefs,
    List<MusicRecommendation> items,
  ) =>
      items.isEmpty
          ? prefs.remove(wishlistKey)
          : prefs.setString(
              wishlistKey,
              jsonEncode([for (final item in items) item.toJson()]),
            );

  Future<Set<String>> readDismissed(SharedPreferences prefs) async =>
      (prefs.getStringList(dismissedKey) ?? const []).toSet();

  Future<Set<String>> dismiss(
    SharedPreferences prefs,
    MusicRecommendation item,
  ) async {
    final next = {...await readDismissed(prefs), keyFor(item)};
    await prefs.setStringList(dismissedKey, next.toList()..sort());
    return next;
  }

  Future<void> restoreAll(SharedPreferences prefs) =>
      prefs.remove(dismissedKey);

  static Future<void> removeLegacyCaches(SharedPreferences prefs) async {
    for (final key in prefs.getKeys().toList(growable: false)) {
      if (legacyCachePrefixes.any(key.startsWith)) await prefs.remove(key);
    }
  }

  static Future<void> clearAll([SharedPreferences? prefs]) async {
    final SharedPreferences target;
    if (prefs != null) {
      target = prefs;
    } else {
      try {
        target = await SharedPreferences.getInstance();
      } catch (_) {
        return;
      }
    }
    await target.remove(cacheKey);
    await target.remove(lastScopeKey);
    await removeLegacyCaches(target);
  }

  static String _normalizeUser(String? userId) {
    final trimmed = userId?.trim();
    return (trimmed == null || trimmed.isEmpty) ? 'guest' : trimmed;
  }

  static Set<String> _endpointsFor(ServerInfo serverInfo) => {
        for (final endpoint in [
          serverInfo.publicOrigin,
          serverInfo.lanServer,
          serverInfo.tailscaleServer,
          serverInfo.server,
        ])
          if (endpoint != null && endpoint.trim().isNotEmpty)
            endpoint.trim().toLowerCase(),
      };

  static bool _sharesEndpoint(String scope, Set<String> endpoints) {
    final parts = scope.split('|');
    return parts.length >= 4 && parts.last.split(',').any(endpoints.contains);
  }

  static String _entryKey(
    String scope,
    MusicDiscoveryPreferences preferences,
  ) =>
      '${base64Url.encode(utf8.encode(scope)).replaceAll('=', '')}_${preferences.cacheKey}';

  static Future<List<Map<String, dynamic>>> _readLruEntries(
    SharedPreferences prefs,
  ) async {
    final raw = prefs.getString(cacheKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic> && decoded['entries'] is List) {
        return (decoded['entries'] as List)
            .whereType<Map<String, dynamic>>()
            .toList();
      }
    } catch (_) {
      await prefs.remove(cacheKey);
    }
    return [];
  }

  static Future<void> _writeLruEntries(
    SharedPreferences prefs,
    List<Map<String, dynamic>> entries,
  ) =>
      entries.isEmpty
          ? prefs.remove(cacheKey)
          : prefs.setString(cacheKey, jsonEncode({'entries': entries}));
}
