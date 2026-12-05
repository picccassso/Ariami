import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../../database/cache_database.dart';
import '../../models/cache_entry.dart';
import '../api/connection_service.dart';
import '../media/media_request_scheduler.dart';

class CacheUpdateEvent {
  const CacheUpdateEvent({this.type, this.cleared = false});

  final CacheType? type;
  final bool cleared;

  bool get affectsSongCache =>
      cleared || type == null || type == CacheType.song;
  bool get affectsArtworkCache =>
      cleared || type == null || type == CacheType.artwork;
}

class ArtworkRevalidationResult {
  const ArtworkRevalidationResult({required this.changed, this.path});

  final bool changed;
  final String? path;
}

typedef _RevalidationOutcome = ({bool succeeded, bool changed, String? path});

class CacheManager {
  static final CacheManager _instance = CacheManager._internal();
  factory CacheManager() => _instance;
  CacheManager._internal();

  static const _maxConcurrentArtworkDownloads = 6;
  static const _artworkTimeout = Duration(seconds: 15);

  late CacheDatabase _database;
  late Dio _dio;
  final _connectionService = ConnectionService();
  final _scheduler = MediaRequestScheduler();

  bool _initialized = false;
  Future<void>? _initFuture;
  Future<void>? _warmUpWork;
  String? _artworkCachePath;
  String? _songCachePath;

  final Map<String, Future<String?>> _inFlightArtworkRequests = {};
  final Map<String, Future<_RevalidationOutcome>>
      _inFlightArtworkRevalidations = {};
  final Set<String> _revalidatedArtworkUrls = {};
  final Set<String> _pendingSongs = {};
  final Map<String, CancelToken> _songCacheCancelTokens = {};
  final Map<String, String> _artworkPathCache = {};

  int _activeArtworkDownloads = 0;
  final List<Completer<void>> _artworkDownloadQueue = [];
  int _cachedSongSize = 0;
  bool _songCacheSizeInitialized = false;

  final _cacheUpdateController = StreamController<CacheUpdateEvent>.broadcast();

  Stream<CacheUpdateEvent> get cacheUpdateStream =>
      _cacheUpdateController.stream;
  bool get isInitialized => _initialized;

  Future<void> initialize() => _initFuture ??= _initializeImpl();

  Future<void> _initializeImpl() async {
    if (_initialized) return;

    _database = await CacheDatabase.create();
    _dio = Dio();

    final appDir = await getApplicationDocumentsDirectory();
    _artworkCachePath = '${appDir.path}/cache/artwork';
    _songCachePath = '${appDir.path}/cache/songs';
    await Directory(_artworkCachePath!).create(recursive: true);
    await Directory(_songCachePath!).create(recursive: true);

    _initialized = true;
    _warmUpWork = _warmCachesInBackground().catchError((Object e) {
      debugPrint('[CacheManager] Background warm-up failed: $e');
    });
    unawaited(_warmUpWork);
  }

  @visibleForTesting
  Future<void> settleBackgroundWork() => _warmUpWork ?? Future<void>.value();

  @visibleForTesting
  void setHttpClientAdapterForTests(HttpClientAdapter adapter) =>
      _dio.httpClientAdapter = adapter;

  Future<void> _warmCachesInBackground() async {
    await _prePopulateArtworkPathCache();
    await _cleanupOrphanedEntries();
    await _repairArtworkMetadataFromDiskIfNeeded();
  }

  Future<void> _ensureInitialized() async {
    if (!_initialized) await initialize();
  }

  Future<T> _withDb<T>(Future<T> Function(CacheDatabase db) fn) async {
    await _ensureInitialized();
    return fn(_database);
  }

  Future<T> _withArtworkSlot<T>(Future<T> Function() action) async {
    if (_activeArtworkDownloads < _maxConcurrentArtworkDownloads) {
      _activeArtworkDownloads++;
    } else {
      final completer = Completer<void>();
      _artworkDownloadQueue.add(completer);
      await completer.future;
    }
    try {
      return await action();
    } finally {
      if (_artworkDownloadQueue.isNotEmpty) {
        _artworkDownloadQueue.removeAt(0).complete();
      } else {
        _activeArtworkDownloads--;
      }
    }
  }

  Future<String?> cacheArtwork(
    String albumId,
    String artworkUrl, {
    MediaRequestPriority priority = MediaRequestPriority.background,
    MediaRequestCancellationToken? cancellationToken,
  }) =>
      _scheduler.enqueueArtwork<String>(
        priority: priority,
        cancellationToken: cancellationToken,
        task: () => _cacheArtworkDirect(
          albumId,
          artworkUrl,
          cancellationToken: cancellationToken,
        ),
      );

  Future<String?> _cacheArtworkDirect(
    String albumId,
    String artworkUrl, {
    MediaRequestCancellationToken? cancellationToken,
  }) async {
    await _ensureInitialized();
    if (!_database.isCacheEnabled() || (cancellationToken?.isCancelled ?? false)) {
      return null;
    }
    if (_artworkPathCache.containsKey(albumId)) {
      return _artworkPathCache[albumId];
    }

    final inFlight = _inFlightArtworkRequests[albumId];
    if (inFlight != null) {
      return _awaitInFlight(inFlight, cancellationToken);
    }

    final completer = Completer<String?>();
    _inFlightArtworkRequests[albumId] = completer.future;
    String? result;

    try {
      result = await _withArtworkSlot(() async {
        if (cancellationToken?.isCancelled ?? false) return null;
        final dioCancel = CancelToken();
        cancellationToken?.onCancel(() {
          if (!dioCancel.isCancelled) dioCancel.cancel('artwork_request_cancelled');
        });
        final response = await _dio.get<List<int>>(
          artworkUrl,
          options: Options(
            responseType: ResponseType.bytes,
            receiveTimeout: _artworkTimeout,
            headers: _connectionService.authHeaders,
          ),
          cancelToken: dioCancel,
        );
        final bytes = response.data;
        if (bytes == null || bytes.isEmpty) return null;
        return _storeArtwork(
          albumId,
          bytes,
          etag: response.headers.value('etag'),
        );
      });
      return result;
    } catch (e) {
      if (e is! DioException || !CancelToken.isCancel(e)) {
        debugPrint('[CacheManager] Failed to cache artwork $albumId: $e');
      }
      return null;
    } finally {
      if (!completer.isCompleted) completer.complete(result);
      _inFlightArtworkRequests.remove(albumId);
    }
  }

  Future<ArtworkRevalidationResult> revalidateCachedArtwork(
    String cacheKey,
    String artworkUrl,
  ) async {
    await _ensureInitialized();
    final identity = '$cacheKey|$artworkUrl';
    if (_revalidatedArtworkUrls.contains(identity)) {
      return const ArtworkRevalidationResult(changed: false);
    }

    final future = _inFlightArtworkRevalidations[identity] ??=
        _revalidateCachedArtworkDirect(cacheKey, artworkUrl).whenComplete(() {
      _inFlightArtworkRevalidations.remove(identity);
    });
    final outcome = await future;
    if (outcome.succeeded) _revalidatedArtworkUrls.add(identity);
    return ArtworkRevalidationResult(changed: outcome.changed, path: outcome.path);
  }

  Future<_RevalidationOutcome> _revalidateCachedArtworkDirect(
    String cacheKey,
    String artworkUrl,
  ) async {
    const failed = (succeeded: false, changed: false, path: null);
    const unchanged = (succeeded: true, changed: false, path: null);
    if (!_database.isCacheEnabled()) return failed;

    final entry = await _database.getCacheEntry(cacheKey, CacheType.artwork);
    final headers = <String, String>{...?_connectionService.authHeaders};
    if (entry?.etag case final etag? when etag.isNotEmpty) {
      headers['If-None-Match'] = etag;
    }

    try {
      return await _withArtworkSlot(() async {
        final response = await _dio.get<List<int>>(
          artworkUrl,
          options: Options(
            responseType: ResponseType.bytes,
            receiveTimeout: _artworkTimeout,
            headers: headers,
            validateStatus: (s) =>
                s == HttpStatus.ok ||
                s == HttpStatus.notModified ||
                s == HttpStatus.notFound,
          ),
        );

        if (response.statusCode == HttpStatus.notModified) {
          if (entry != null) {
            await _database.upsertCacheEntry(entry.copyWith(
              lastAccessed: DateTime.now(),
              etag: response.headers.value('etag') ?? entry.etag,
            ));
          }
          return unchanged;
        }

        if (response.statusCode == HttpStatus.notFound) {
          if (entry == null) return unchanged;
          _artworkPathCache.remove(cacheKey);
          await _database.removeCacheEntry(cacheKey, CacheType.artwork);
          await _deleteFileQuietly(entry.path);
          _cacheUpdateController
              .add(const CacheUpdateEvent(type: CacheType.artwork));
          return (succeeded: true, changed: true, path: null);
        }

        final bytes = response.data;
        if (bytes == null || bytes.isEmpty) return failed;
        final path = await _storeArtwork(
          cacheKey,
          bytes,
          filePath: entry?.path,
          createdAt: entry?.createdAt,
          etag: response.headers.value('etag'),
        );
        return (succeeded: true, changed: true, path: path);
      });
    } catch (e) {
      debugPrint('[CacheManager] Failed to revalidate artwork $cacheKey: $e');
      return failed;
    }
  }

  Future<String> _storeArtwork(
    String cacheKey,
    List<int> bytes, {
    String? filePath,
    DateTime? createdAt,
    String? etag,
    bool atomic = true,
  }) async {
    final targetPath = filePath ?? '$_artworkCachePath/$cacheKey.jpg';
    if (atomic) {
      final tmp =
          File('$targetPath.${DateTime.now().microsecondsSinceEpoch}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(targetPath);
    } else {
      await File(targetPath).writeAsBytes(bytes);
    }

    await _database.upsertCacheEntry(CacheEntry(
      id: cacheKey,
      type: CacheType.artwork,
      path: targetPath,
      size: bytes.length,
      lastAccessed: DateTime.now(),
      createdAt: createdAt,
      etag: etag,
    ));
    _artworkPathCache[cacheKey] = targetPath;
    _cacheUpdateController.add(const CacheUpdateEvent(type: CacheType.artwork));
    return targetPath;
  }

  Future<String?> _awaitInFlight(
    Future<String?> request,
    MediaRequestCancellationToken? token,
  ) async {
    if (token == null) return request;
    if (token.isCancelled) return null;
    final cancelled = Completer<String?>();
    token.onCancel(() {
      if (!cancelled.isCompleted) cancelled.complete(null);
    });
    final result = await Future.any([request, cancelled.future]);
    if (!cancelled.isCompleted) cancelled.complete(result);
    return result;
  }

  Future<String?> cacheArtworkFromBytes(
    String cacheKey,
    List<int> bytes,
  ) async {
    await _ensureInitialized();
    if (!_database.isCacheEnabled() || bytes.isEmpty) return null;
    try {
      return await _storeArtwork(cacheKey, bytes, atomic: false);
    } catch (e) {
      debugPrint('[CacheManager] Failed to cache artwork bytes $cacheKey: $e');
      return null;
    }
  }

  Future<String?> _getExistingEntryPath(String id, CacheType type) async {
    await _ensureInitialized();
    final entry = await _database.getCacheEntry(id, type);
    if (entry == null || !await File(entry.path).exists()) return null;
    await _database.touchCacheEntry(id, type);
    return entry.path;
  }

  Future<String?> getArtworkPath(String albumId) async {
    final cached = _artworkPathCache[albumId];
    if (cached != null) return cached;
    final path = await _getExistingEntryPath(albumId, CacheType.artwork);
    if (path != null) _artworkPathCache[albumId] = path;
    return path;
  }

  String? getArtworkPathSync(String albumId) => _artworkPathCache[albumId];

  void forgetArtworkPath(String path) =>
      _artworkPathCache.removeWhere((_, cachedPath) => cachedPath == path);

  Future<String?> getArtworkPathWithFallback(
    String primaryKey,
    String? fallbackKey,
  ) async {
    final cached = _artworkPathCache[primaryKey] ??
        (fallbackKey != null ? _artworkPathCache[fallbackKey] : null);
    if (cached != null) return cached;
    return await getArtworkPath(primaryKey) ??
        (fallbackKey != null ? await getArtworkPath(fallbackKey) : null);
  }

  Future<bool> isArtworkCached(String albumId) async =>
      await getArtworkPath(albumId) != null;

  Future<bool> cacheSong(String songId, String downloadUrl) async {
    await _ensureInitialized();
    if (!_database.isCacheEnabled()) return false;
    if (await _getExistingEntryPath(songId, CacheType.song) != null) {
      return false;
    }
    if (_pendingSongs.contains(songId)) return false;

    await _ensureSongCacheCapacityForIncoming(incomingBytes: 0);
    _pendingSongs.add(songId);
    unawaited(_downloadSongInBackground(songId, downloadUrl));
    return true;
  }

  Future<void> _downloadSongInBackground(
    String songId,
    String downloadUrl,
  ) async {
    final cancelToken = CancelToken();
    _songCacheCancelTokens[songId] = cancelToken;
    final filePath = '$_songCachePath/$songId.mp3';

    try {
      await _dio.download(
        downloadUrl,
        filePath,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(minutes: 10),
          headers: _connectionService.authHeaders,
        ),
        cancelToken: cancelToken,
      );

      final file = File(filePath);
      final size = await file.length();
      if (!await _ensureSongCacheCapacityForIncoming(incomingBytes: size)) {
        await file.delete();
        return;
      }

      await _database.upsertCacheEntry(CacheEntry(
        id: songId,
        type: CacheType.song,
        path: filePath,
        size: size,
        lastAccessed: DateTime.now(),
      ));
      _cachedSongSize += size;
      _songCacheSizeInitialized = true;
      _cacheUpdateController.add(const CacheUpdateEvent(type: CacheType.song));
    } catch (e) {
      await _deleteFileQuietly(filePath);
      if (e is! DioException || !CancelToken.isCancel(e)) {
        debugPrint('[CacheManager] Failed to cache song $songId: $e');
      }
    } finally {
      if (identical(_songCacheCancelTokens[songId], cancelToken)) {
        _songCacheCancelTokens.remove(songId);
      }
      _pendingSongs.remove(songId);
    }
  }

  void cancelPendingSongCaches() {
    for (final token in _songCacheCancelTokens.values.toList()) {
      if (!token.isCancelled) {
        token.cancel('speculative_song_cache_disabled_for_network');
      }
    }
  }

  Future<void> _deleteFileQuietly(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  Future<String?> getCachedSongPath(String songId) =>
      _getExistingEntryPath(songId, CacheType.song);

  Future<bool> isSongCached(String songId) async =>
      await getCachedSongPath(songId) != null;

  Future<Set<String>> getCachedSongIds() async {
    await _ensureInitialized();
    final entries = await _database.getEntriesByType(CacheType.song);
    return {
      for (final e in entries)
        if (await File(e.path).exists()) e.id,
    };
  }

  Future<bool> _ensureSongCacheCapacityForIncoming({
    required int incomingBytes,
  }) async {
    if (!_songCacheSizeInitialized) {
      _cachedSongSize = await _database.getCacheSizeByType(CacheType.song);
      _songCacheSizeInitialized = true;
    }
    final limitBytes = _database.getCacheLimitBytes();
    if (incomingBytes > limitBytes) return false;
    if (_cachedSongSize + incomingBytes <= limitBytes) return true;

    final entries = await _database.getEntriesByType(CacheType.song);
    var evicted = 0;
    for (final entry in entries) {
      if (_cachedSongSize + incomingBytes <= limitBytes) break;
      try {
        final file = File(entry.path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        continue;
      }
      await _database.removeCacheEntry(entry.id, CacheType.song);
      _cachedSongSize = (_cachedSongSize - entry.size).clamp(0, _cachedSongSize);
      evicted++;
    }
    if (evicted > 0) {
      _cacheUpdateController.add(const CacheUpdateEvent(type: CacheType.song));
    }
    return _cachedSongSize + incomingBytes <= limitBytes;
  }

  Future<void> clearAllCache() async {
    await _ensureInitialized();
    await _clearDirectory(_artworkCachePath!);
    await _clearDirectory(_songCachePath!);
    await _database.clearAllCacheEntries();
    _artworkPathCache.clear();
    _cachedSongSize = 0;
    _songCacheSizeInitialized = true;
    _cacheUpdateController.add(const CacheUpdateEvent(cleared: true));
  }

  Future<void> clearSongCache() async {
    await _ensureInitialized();
    await _clearDirectory(_songCachePath!);
    await _database.clearEntriesByType(CacheType.song);
    _cachedSongSize = 0;
    _songCacheSizeInitialized = true;
    _cacheUpdateController.add(const CacheUpdateEvent(type: CacheType.song));
  }

  Future<void> _clearDirectory(String path) async {
    final dir = Directory(path);
    if (!await dir.exists()) return;
    await for (final entity in dir.list()) {
      try {
        await entity.delete();
      } catch (_) {}
    }
  }

  Future<void> _prePopulateArtworkPathCache() async {
    for (final entry in await _database.getEntriesByType(CacheType.artwork)) {
      if (await File(entry.path).exists()) {
        _artworkPathCache[entry.id] = entry.path;
      }
    }
  }

  Future<void> _cleanupOrphanedEntries() async {
    for (final entry in await _database.loadCacheEntries()) {
      if (await File(entry.path).exists()) continue;
      await _database.removeCacheEntry(entry.id, entry.type);
      if (_songCacheSizeInitialized && entry.type == CacheType.song) {
        _cachedSongSize =
            (_cachedSongSize - entry.size).clamp(0, _cachedSongSize);
      }
    }
  }

  Future<void> _repairArtworkMetadataFromDiskIfNeeded() async {
    try {
      final path = _artworkCachePath;
      if (path == null || path.isEmpty) return;
      final dir = Directory(path);
      if (!await dir.exists()) return;

      final files = [
        await for (final e in dir.list())
          if (e is File && e.path.toLowerCase().endsWith('.jpg')) e,
      ];
      if (files.isEmpty ||
          await _database.getCacheCountByType(CacheType.artwork) >=
              files.length) {
        return;
      }

      final knownIds = (await _database.getEntriesByType(CacheType.artwork))
          .map((e) => e.id)
          .toSet();
      var scanned = 0;
      for (final file in files) {
        scanned++;
        final name =
            file.uri.pathSegments.isEmpty ? '' : file.uri.pathSegments.last;
        if (!name.toLowerCase().endsWith('.jpg') || name.length <= 4) continue;
        final key = name.substring(0, name.length - 4);
        if (key.isEmpty || knownIds.contains(key)) continue;

        try {
          final stat = await file.stat();
          final ts = stat.modified.millisecondsSinceEpoch > 0
              ? stat.modified
              : DateTime.now();
          await _database.upsertCacheEntry(CacheEntry(
            id: key,
            type: CacheType.artwork,
            path: file.path,
            size: stat.size,
            lastAccessed: ts,
            createdAt: ts,
          ));
          _artworkPathCache[key] = file.path;
          knownIds.add(key);
        } catch (_) {}

        if (scanned % 200 == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 4));
        }
      }
    } catch (e) {
      debugPrint('[CacheManager] Artwork metadata repair skipped: $e');
    }
  }

  int getCacheLimit() => _database.getCacheLimit();
  bool isCacheEnabled() => _database.isCacheEnabled();

  Future<void> setCacheLimit(int limitMB) => _withDb((db) async {
        await db.setCacheLimit(limitMB);
        await _ensureSongCacheCapacityForIncoming(incomingBytes: 0);
      });

  Future<void> setCacheEnabled(bool enabled) =>
      _withDb((db) => db.setCacheEnabled(enabled));
  Future<double> getTotalCacheSizeMB() => _withDb((db) => db.getTotalCacheSizeMB());
  Future<int> getTotalCacheSize() => _withDb((db) => db.getTotalCacheSize());
  Future<int> getSongCacheSize() =>
      _withDb((db) => db.getCacheSizeByType(CacheType.song));
  Future<int> getCacheCount() => _withDb((db) => db.getCacheCount());
  Future<int> getArtworkCacheCount() =>
      _withDb((db) => db.getCacheCountByType(CacheType.artwork));
  Future<int> getSongCacheCount() =>
      _withDb((db) => db.getCacheCountByType(CacheType.song));

  void dispose() {
    try {
      _dio.close(force: true);
    } catch (_) {}
    _cacheUpdateController.close();
  }

  Future<void> resetForTests() async {
    for (final waiter in _artworkDownloadQueue) {
      if (!waiter.isCompleted) waiter.complete();
    }
    _artworkDownloadQueue.clear();
    _activeArtworkDownloads = 0;
    _inFlightArtworkRequests.clear();
    _inFlightArtworkRevalidations.clear();
    _revalidatedArtworkUrls.clear();
    _pendingSongs.clear();
    _songCacheCancelTokens.clear();
    _artworkPathCache.clear();
    _cachedSongSize = 0;
    _songCacheSizeInitialized = false;
    try {
      _dio.close(force: true);
    } catch (_) {}
    if (_initialized) await _database.close();
    _initialized = false;
    _initFuture = null;
    _warmUpWork = null;
    _artworkCachePath = null;
    _songCachePath = null;
  }
}
