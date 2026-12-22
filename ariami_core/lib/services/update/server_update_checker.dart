import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

const String kDefaultAriamiReleasesUrl =
    'https://github.com/picccassso/Ariami/releases/latest';
const String kPrimaryServerUpdateFeedUrl =
    'https://api.github.com/repos/picccassso/Ariami/releases/latest';
const String kFallbackServerUpdateFeedUrl =
    'https://updates.ariami.xyz/appcast-linux.json';

final RegExp _semverPattern = RegExp(r'^[vV]?(\d+)\.(\d+)\.(\d+)');

int compareSemver(String a, String b) {
  final left = _semverPattern.firstMatch(a.trim());
  final right = _semverPattern.firstMatch(b.trim());
  if (left == null || right == null) return 0;

  for (var i = 1; i <= 3; i++) {
    final diff = int.parse(left.group(i)!).compareTo(int.parse(right.group(i)!));
    if (diff != 0) return diff;
  }
  return 0;
}

class ServerUpdateInfo {
  const ServerUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseUrl,
    this.checkedAt,
  });

  final String currentVersion;
  final String latestVersion;
  final String releaseUrl;
  final DateTime? checkedAt;

  bool get updateAvailable => compareSemver(latestVersion, currentVersion) > 0;

  Map<String, dynamic> toJson() => {
        'currentVersion': currentVersion,
        'latestVersion': latestVersion,
        'releaseUrl': releaseUrl,
        'updateAvailable': updateAvailable,
        if (checkedAt != null) 'checkedAt': checkedAt!.toUtc().toIso8601String(),
      };

  static ServerUpdateInfo? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final current = raw['currentVersion'];
    final latest = raw['latestVersion'];
    if (current is! String || current.trim().isEmpty) return null;
    if (latest is! String || latest.trim().isEmpty) return null;
    final url = raw['releaseUrl'];
    final checkedAtRaw = raw['checkedAt'];
    return ServerUpdateInfo(
      currentVersion: current.trim(),
      latestVersion: _normalizeVersion(latest) ?? latest.trim(),
      releaseUrl: (url is String && url.trim().isNotEmpty)
          ? url.trim()
          : kDefaultAriamiReleasesUrl,
      checkedAt:
          checkedAtRaw is String ? DateTime.tryParse(checkedAtRaw)?.toUtc() : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ServerUpdateInfo &&
          currentVersion == other.currentVersion &&
          latestVersion == other.latestVersion &&
          releaseUrl == other.releaseUrl;

  @override
  int get hashCode => Object.hash(currentVersion, latestVersion, releaseUrl);
}

class ServerUpdateChecker {
  ServerUpdateChecker({
    http.Client? client,
    Uri? primaryFeedUri,
    Uri? fallbackFeedUri,
    Duration cacheTtl = const Duration(hours: 6),
    Duration requestTimeout = const Duration(seconds: 5),
    DateTime Function()? now,
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        primaryFeedUri =
            primaryFeedUri ?? Uri.parse(kPrimaryServerUpdateFeedUrl),
        fallbackFeedUri =
            fallbackFeedUri ?? Uri.parse(kFallbackServerUpdateFeedUrl),
        _cacheTtl = cacheTtl,
        _requestTimeout = requestTimeout,
        _now = now ?? DateTime.now;

  final http.Client _client;
  final bool _ownsClient;
  final Uri primaryFeedUri;
  final Uri fallbackFeedUri;
  final Duration _cacheTtl;
  final Duration _requestTimeout;
  final DateTime Function() _now;

  String? _cachedLatestVersion;
  String? _cachedReleaseUrl;
  DateTime? _cachedAt;
  Future<_FetchedRelease?>? _inFlight;

  Future<ServerUpdateInfo?> check({
    required String currentVersion,
    bool forceRefresh = false,
  }) async {
    final now = _now().toUtc();
    if (!forceRefresh &&
        _cachedLatestVersion != null &&
        _cachedAt != null &&
        now.difference(_cachedAt!) < _cacheTtl) {
      return _buildInfo(currentVersion);
    }

    final pending = _inFlight ??= _fetchLatest(currentVersion).whenComplete(() {
      _inFlight = null;
    });
    final fetched = await pending;
    if (fetched != null) {
      _cachedLatestVersion = fetched.version;
      _cachedReleaseUrl = fetched.releaseUrl;
      _cachedAt = _now().toUtc();
      return _buildInfo(currentVersion);
    }

    return _cachedLatestVersion != null ? _buildInfo(currentVersion) : null;
  }

  ServerUpdateInfo _buildInfo(String currentVersion) => ServerUpdateInfo(
        currentVersion: currentVersion,
        latestVersion: _cachedLatestVersion!,
        releaseUrl: _cachedReleaseUrl ?? kDefaultAriamiReleasesUrl,
        checkedAt: _cachedAt,
      );

  Future<_FetchedRelease?> _fetchLatest(String currentVersion) async {
    final primary = await _fetchFeed(
      primaryFeedUri,
      headers: {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'Ariami/$currentVersion',
      },
      skipPrerelease: true,
    );
    if (primary != null) return primary;

    return _fetchFeed(
      fallbackFeedUri,
      headers: const {
        'Accept': 'application/json',
        'Cache-Control': 'no-cache',
      },
      skipPrerelease: false,
    );
  }

  Future<_FetchedRelease?> _fetchFeed(
    Uri uri, {
    required Map<String, String> headers,
    required bool skipPrerelease,
  }) async {
    try {
      final response =
          await _client.get(uri, headers: headers).timeout(_requestTimeout);
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) return null;
      if (skipPrerelease &&
          (decoded['draft'] == true || decoded['prerelease'] == true)) {
        return null;
      }

      final rawVersion = skipPrerelease
          ? (decoded['tag_name'] ?? decoded['version'])
          : (decoded['version'] ?? decoded['tag_name']);
      if (rawVersion is! String) return null;

      final version = _normalizeVersion(rawVersion);
      if (version == null) return null;

      final rawUrl = decoded['html_url'] ?? decoded['releaseUrl'];
      final releaseUrl = (rawUrl is String && rawUrl.trim().isNotEmpty)
          ? rawUrl.trim()
          : kDefaultAriamiReleasesUrl;
      return _FetchedRelease(version: version, releaseUrl: releaseUrl);
    } catch (_) {
      return null;
    }
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}

class _FetchedRelease {
  const _FetchedRelease({
    required this.version,
    required this.releaseUrl,
  });

  final String version;
  final String releaseUrl;
}

String? _normalizeVersion(String raw) {
  final trimmed = raw.trim();
  final match = _semverPattern.firstMatch(trimmed);
  if (match == null) return null;
  final stripped =
      (trimmed.startsWith('v') || trimmed.startsWith('V'))
          ? trimmed.substring(1)
          : trimmed;
  return stripped.isEmpty ? null : stripped;
}
