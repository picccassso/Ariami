import 'dart:async';
import 'dart:convert';

import 'package:ariami_core/ariami_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api/api_client.dart';
import '../../services/api/connection_service.dart';
import '../../services/music_discovery_api_key_store.dart';
import '../../services/music_discovery_cache.dart';
import '../../services/offline/offline_playback_service.dart';
import '../../services/stats/account_stats_service.dart';
import '../../services/stats/period_stats_cache.dart';
import '../../services/stats/period_stats_loader.dart';
import '../../services/stats/streaming_stats_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../main/library/library_controller.dart';
import 'music_discovery_widgets.dart';

const String _embeddedLastFmApiKey = String.fromEnvironment('ARIAMI_LASTFM_API_KEY');

enum _DiscoveryErrorKind { general, invalidApiKey, rateLimited }

class MusicDiscoveryScreen extends StatefulWidget {
  const MusicDiscoveryScreen({super.key});

  @override
  State<MusicDiscoveryScreen> createState() => _MusicDiscoveryScreenState();
}

class _MusicDiscoveryScreenState extends State<MusicDiscoveryScreen> {
  static const _enabledKey = 'mobile_music_discovery_enabled_v1';
  static const _preferencesKey = 'mobile_music_discovery_preferences_v1';
  static const _refreshAge = Duration(hours: 24);

  final _secureStorage = const FlutterSecureStorage();
  final _apiKeyStore = const MusicDiscoveryApiKeyStore();
  final _cache = const MusicDiscoveryCache();
  final _stats = StreamingStatsService();
  final _connection = ConnectionService();
  final _offline = OfflinePlaybackService();
  final _library = LibraryController();
  final _periodCache = PeriodStatsCache();
  final _musicBrainz = MusicBrainzIdentityClient();
  late final PeriodStatsLoader _periodLoader;

  LastFmRecommendationClient? _lastFm;
  StreamSubscription<bool>? _connectionSub;
  StreamSubscription<OfflineMode>? _offlineSub;

  List<SongModel> _librarySongs = const [];
  List<AlbumModel> _libraryAlbums = const [];
  MusicRecommendationSnapshot? _rawSnapshot, _snapshot;
  MusicDiscoveryApiKeySync? _apiKeySync;
  MusicDiscoveryApiKeySyncState _apiKeyState = const MusicDiscoveryApiKeySyncState(
    embeddedKey: null, localKey: null, householdKey: null, remoteConfig: null,
  );
  String? _error, _feedToken, _webhookUrl;
  _DiscoveryErrorKind _errorKind = _DiscoveryErrorKind.general;
  bool _coldStart = false, _enabled = false, _libraryReady = false, _loading = true;
  bool _refreshing = false, _showSavedOnly = false, _remoteCanManage = false;
  int _refreshToken = 0;
  Set<String> _dismissedKeys = {};
  List<MusicRecommendation> _wishlist = const [];
  MusicDiscoveryPreferences _preferences = const MusicDiscoveryPreferences();

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();
  String get _effectiveApiKey => _apiKeyState.effectiveKey ?? '';
  bool get _hasApiKey => _effectiveApiKey.isNotEmpty;
  bool get _isOffline => _offline.isOffline || !_connection.isConnected;
  bool get _canManageHousehold => _apiKeyState.canManageHousehold || _remoteCanManage;
  String? get _resolvedFeedToken => _feedToken ?? _apiKeyState.remoteConfig?.feedToken;
  String? get _resolvedWebhookUrl => _webhookUrl ?? _apiKeyState.remoteConfig?.webhookUrl;
  String? get _periodCacheScope => PeriodStatsCache.scopeFor(userId: _connection.userId, serverInfo: _connection.serverInfo);
  String get _apiKeyCacheScope => MusicDiscoveryCache.scopeFor(serverInfo: _connection.serverInfo, userId: _connection.userId);

  List<SongModel> get _activeLibrarySongs {
    final s = _library.state;
    if (s.songs.isNotEmpty) return s.songs;
    return s.isOfflineMode && s.offlineTracks.isNotEmpty ? s.offlineTracks : _librarySongs;
  }

  bool _isStaleToken(int token) => !mounted || token != _refreshToken;
  bool _isWishlisted(MusicRecommendation item) => _wishlist.any((e) => e.identityKey == item.identityKey);

  (String, String)? get _feedUrls {
    final base = _connection.apiClient?.baseUrl, token = _resolvedFeedToken;
    if (base == null || base.isEmpty || token == null || token.isEmpty) return null;
    final uri = Uri.parse('$base/music-discovery/wishlist/feed');
    return (
      uri.replace(queryParameters: {'format': 'lidarr', 'token': token}).toString(),
      uri.replace(queryParameters: {'format': 'text', 'token': token}).toString(),
    );
  }

  void _rebuild([dynamic _]) { if (mounted) setState(() {}); }

  @override
  void initState() {
    super.initState();
    _periodLoader = PeriodStatsLoader(
      fetchDay: (d, l) => _requireClient().getListeningDay(d, limit: l),
      fetchPeriod: (f, t, l) => _requireClient().getListeningPeriod(from: f, to: t, limit: l),
      fetchArtists: (l) => _requireClient().getListeningArtists(limit: l),
      readCached: (f, t) => _periodCacheScope == null ? Future.value() : _periodCache.read(scope: _periodCacheScope!, from: f, to: t),
      writeCached: (f, t, s) => _periodCacheScope == null ? Future.value() : _periodCache.write(scope: _periodCacheScope!, from: f, to: t, stats: s),
    );
    _library.addListener(_onLibraryChanged);
    _connectionSub = _connection.connectionStateStream.listen(_rebuild);
    _offlineSub = _offline.offlineModeStream.listen(_rebuild);
    unawaited(_initialize());
  }

  @override
  void dispose() {
    _library.removeListener(_onLibraryChanged);
    _connectionSub?.cancel();
    _offlineSub?.cancel();
    _closeLastFm();
    _musicBrainz.close();
    super.dispose();
  }

  void _onLibraryChanged() {
    if (!mounted) return;
    final prevCount = _wishlist.length;
    _applyOwnedFilter();
    if (_wishlist.length != prevCount) unawaited(_persistWishlistCache());
    setState(() {});
  }

  ApiClient _requireClient() => _connection.apiClient ?? (throw StateError('not connected'));

  MusicDiscoveryApiKeySync _buildApiKeySync(SharedPreferences prefs, ApiClient? client) {
    final scope = _apiKeyCacheScope, s = _connection.serverInfo;
    final legacyScope = '${s?.publicOrigin ?? s?.lanServer ?? s?.tailscaleServer ?? s?.server ?? 'offline'}|${_connection.userId ?? 'guest'}';
    return MusicDiscoveryApiKeySync(
      readLocalKey: () => _embeddedLastFmApiKey.isNotEmpty
          ? Future.value()
          : _apiKeyStore.readAndMigrate(prefs, readLegacyKey: () => _secureStorage.read(key: MusicDiscoveryApiKeyStore.key)),
      writeLocalKey: (v) => _apiKeyStore.write(prefs, v),
      readHouseholdCache: () async =>
          await _apiKeyStore.readHouseholdCache(prefs, scope) ?? await _apiKeyStore.readHouseholdCache(prefs, legacyScope),
      writeHouseholdCache: (v) => _apiKeyStore.writeHouseholdCache(prefs, scope, v),
      deleteHouseholdCache: () async {
        await _apiKeyStore.deleteHouseholdCache(prefs, scope);
        await _apiKeyStore.deleteHouseholdCache(prefs, legacyScope);
      },
      fetchRemoteConfig: client?.getMusicDiscoveryApiKeyConfig,
      putRemoteKey: client?.putMusicDiscoveryApiKey,
      putRemoteKeyIfMissing: client == null ? null : (v) => client.putMusicDiscoveryApiKey(v, onlyIfMissing: true),
      deleteRemoteKey: client?.deleteMusicDiscoveryApiKey,
    );
  }

  Future<void> _initialize() async {
    await _stats.initialize();
    unawaited(AccountStatsService().refreshSummary());
    final prefs = await _prefs;
    final preferences = _preferences = _readPreferences(prefs);
    final client = _connection.apiClient;
    final apiKeySync = _buildApiKeySync(prefs, client);
    final apiKeyStateFuture = apiKeySync.load(embeddedKey: _embeddedLastFmApiKey);

    var librarySongs = const <SongModel>[], libraryAlbums = const <AlbumModel>[];
    var libraryReady = false;
    try {
      final lib = await _connection.libraryReadFacade.getLibraryBundle();
      librarySongs = lib.songs;
      libraryAlbums = lib.albums;
      libraryReady = !lib.isPartialRead && lib.syncHealth?.hasSyncFailure != true;
    } catch (_) {}

    final apiKeyState = await apiKeyStateFuture;
    final cached = await _readCachedSnapshot(prefs, preferences);
    final dismissed = await _cache.readDismissed(prefs);
    final cachedWishlist = await _cache.readWishlist(prefs);
    if (!mounted) return;
    setState(() {
      _apiKeySync = apiKeySync;
      _apiKeyState = apiKeyState;
      _feedToken = apiKeyState.remoteConfig?.feedToken;
      _webhookUrl = apiKeyState.remoteConfig?.webhookUrl;
      _remoteCanManage = apiKeyState.remoteConfig?.canManage ?? false;
      _enabled = prefs.getBool(_enabledKey) ?? false;
      _librarySongs = librarySongs;
      _libraryAlbums = libraryAlbums;
      _preferences = preferences;
      _libraryReady = libraryReady;
      _rawSnapshot = cached;
      _wishlist = cachedWishlist;
      _applyOwnedFilter();
      _dismissedKeys = dismissed;
      _loading = false;
    });
    if (client != null) unawaited(_syncRemoteWishlist(client));
    if (_enabled && _hasApiKey && _isStale(cached) && !_isOffline) unawaited(_refresh());
  }

  static MusicDiscoveryPreferences _readPreferences(SharedPreferences prefs) {
    try {
      final decoded = jsonDecode(prefs.getString(_preferencesKey) ?? '');
      if (decoded is Map<String, dynamic>) return MusicDiscoveryPreferences.fromJson(decoded);
    } catch (_) {}
    return const MusicDiscoveryPreferences();
  }

  static bool _isStale(MusicRecommendationSnapshot? snapshot) =>
      snapshot == null || DateTime.now().toUtc().difference(snapshot.generatedAt) > _refreshAge;

  Future<MusicRecommendationSnapshot?> _readCachedSnapshot(SharedPreferences prefs, MusicDiscoveryPreferences preferences) =>
      _cache.readSnapshot(
        prefs,
        preferences: preferences,
        scopes: MusicDiscoveryCache.scopesFor(prefs, serverInfo: _connection.serverInfo, userId: _connection.userId),
      );

  Iterable<OwnedMusicTrack> _ownedTracks() {
    final albums = _library.state.albums.isNotEmpty ? _library.state.albums : _libraryAlbums;
    final albumsById = {for (final a in albums) a.id: a};
    return _activeLibrarySongs.map((s) {
      final album = s.albumId == null ? null : albumsById[s.albumId!];
      return OwnedMusicTrack(title: s.title, artist: s.artist, album: album?.title, albumArtist: album?.artist);
    });
  }

  void _setWishlist(List<MusicRecommendation> items) {
    _wishlist = items;
    if (_wishlist.isEmpty) _showSavedOnly = false;
  }

  void _applyOwnedFilter() {
    final owned = _ownedTracks().toList(growable: false);
    if (_wishlist.isNotEmpty) _setWishlist(MusicDiscoveryCache.filterOwnedWishlist(_wishlist, owned));
    _snapshot = _rawSnapshot == null ? null : MusicDiscoveryCache.filterOwnedRecommendations(_rawSnapshot!, owned);
  }

  Future<void> _syncRemoteWishlist(ApiClient client) async {
    try {
      final response = await client.getMusicDiscoveryWishlist();
      if (!mounted) return;
      _applyWishlistResponse(response);
      await _persistWishlistCache();
      if (mounted) setState(() {});
    } catch (_) {}
  }

  void _applyWishlistResponse(Map<String, dynamic> response) {
    if (response['items'] case final List<dynamic> rawItems) {
      final parsed = rawItems
          .whereType<Map<String, dynamic>>()
          .map(MusicRecommendation.fromJson)
          .where((i) => i.name.trim().isNotEmpty && i.lastFmUrl.hasScheme)
          .toList(growable: false);
      _setWishlist(MusicDiscoveryCache.filterOwnedWishlist(parsed, _ownedTracks()));
    }
    final token = (response['feedToken'] as String?)?.trim();
    if (token != null && token.isNotEmpty) _feedToken = token;
    if (response.containsKey('webhookUrl')) {
      final raw = (response['webhookUrl'] as String?)?.trim();
      _webhookUrl = raw == null || raw.isEmpty ? null : raw;
    }
    if (response['canManage'] is bool) _remoteCanManage = response['canManage'] as bool;
  }

  Future<void> _persistWishlistCache() async {
    try { await _cache.writeWishlist(await _prefs, _wishlist); } catch (_) {}
  }

  Future<void> _toggleWishlist(MusicRecommendation item) async {
    final key = item.identityKey, wasSaved = _isWishlisted(item);
    setState(() {
      if (wasSaved) {
        _setWishlist(_wishlist.where((e) => e.identityKey != key).toList(growable: false));
      } else {
        final saved = item.copyWith(savedAt: item.savedAt ?? DateTime.now().toUtc());
        _wishlist = [saved, ..._wishlist.where((e) => e.identityKey != key)];
      }
    });
    await _persistWishlistCache();

    final client = _connection.apiClient;
    if (client == null || _isOffline) return;
    try {
      final response = wasSaved
          ? await client.removeMusicDiscoveryWishlistItem(key)
          : await client.addMusicDiscoveryWishlistItem(item);
      if (!mounted || _isWishlisted(item) == wasSaved) return;
      setState(() => _applyWishlistResponse(response));
      await _persistWishlistCache();
    } catch (_) {}
  }

  LastFmRecommendationClient _obtainLastFmClient(String apiKey) {
    if (_lastFm?.apiKey == apiKey) return _lastFm!;
    _lastFm?.close();
    return _lastFm = LastFmRecommendationClient(apiKey: apiKey);
  }

  void _closeLastFm() { _lastFm?.close(); _lastFm = null; }

  void _setError(
    String? message, {
    _DiscoveryErrorKind kind = _DiscoveryErrorKind.general,
    bool coldStart = false,
    bool stopRefreshing = false,
  }) =>
      setState(() {
        if (stopRefreshing) _refreshing = false;
        _error = message;
        _errorKind = kind;
        _coldStart = coldStart;
      });

  Future<void> _refresh({bool force = false}) async {
    if ((!force && _refreshing) || !_enabled || !_hasApiKey || _isOffline) return;
    if (!_libraryReady) {
      _setError('Your library is not ready yet, so Ariami cannot safely remove owned music.');
      return;
    }
    final token = ++_refreshToken, preferences = _preferences, scope = _apiKeyCacheScope, apiKey = _effectiveApiKey;
    setState(() { _refreshing = true; _error = null; _errorKind = _DiscoveryErrorKind.general; _coldStart = false; });

    final List<MusicRecommendationSeed> seeds;
    try {
      seeds = await _buildSeeds(preferences);
    } catch (_) {
      if (_isStaleToken(token)) return;
      _setError(
        'Ariami could not load your listening stats for ${preferences.tasteRange.title().toLowerCase()}. '
        'Try again when connected to your server.',
        stopRefreshing: true,
      );
      return;
    }

    if (_isStaleToken(token)) return;
    if (seeds.isEmpty && preferences.preferredTags.isEmpty && !preferences.instrumentalOnly) {
      _setError(null, coldStart: true, stopRefreshing: true);
      return;
    }

    final service = MusicRecommendationService(lastFm: _obtainLastFmClient(apiKey), musicBrainz: _musicBrainz);
    try {
      final result = await service.discover(
        seeds: seeds, ownedTracks: _ownedTracks().toList(growable: false),
        limit: preferences.resultLimit, mix: preferences.mix, preferredTags: preferences.preferredTags,
        libraryTags: splitMusicDiscoveryGenreTags(_activeLibrarySongs.map((s) => s.genre)),
        instrumentalOnly: preferences.instrumentalOnly,
      );
      if (_isStaleToken(token)) return;
      final prefs = await _prefs;
      if (_isStaleToken(token)) return;
      await _cache.writeSnapshot(prefs, scope: scope, preferences: preferences, snapshot: result);
      if (_isStaleToken(token)) return;
      setState(() { _rawSnapshot = result; _applyOwnedFilter(); _coldStart = false; });
    } on LastFmRecommendationException catch (e) {
      if (_isStaleToken(token)) return;
      final (msg, kind) = e.isInvalidApiKey
          ? ('That Last.fm API key was rejected. Update it and try again.', _DiscoveryErrorKind.invalidApiKey)
          : e.isRateLimited
              ? ('Last.fm is receiving too many requests. Try again shortly.', _DiscoveryErrorKind.rateLimited)
              : (e.message, _DiscoveryErrorKind.general);
      _setError(msg, kind: kind);
    } catch (_) {
      if (_isStaleToken(token)) return;
      _setError('Recommendations could not be refreshed.');
    } finally {
      if (!_isStaleToken(token)) setState(() => _refreshing = false);
    }
  }

  Future<List<MusicRecommendationSeed>> _buildSeeds(MusicDiscoveryPreferences preferences) async {
    final range = preferences.tasteRange;
    if (range.isAllTime) {
      return buildTasteSeeds(
        artists: _stats.getTopArtists().map(
          (a) => TasteSeedEntry.artist(a.artistName, a.totalTime.inMilliseconds, lastPlayedMs: a.lastPlayed?.millisecondsSinceEpoch),
        ),
        tracks: _stats.getTopSongs().map(
          (s) => TasteSeedEntry.track(
            artist: s.songArtist ?? '', title: s.songTitle ?? '',
            listenedMs: s.totalTime.inMilliseconds, lastPlayedMs: s.lastPlayed?.millisecondsSinceEpoch,
          ),
        ),
        depth: preferences.seedDepth,
      );
    }
    final period = await _periodLoader.load(range, limit: 50);
    if (period == null) throw StateError('period stats unavailable');
    return buildTasteSeeds(
      artists: period.artists.map((a) => TasteSeedEntry.artist(a.artistDisplay ?? a.artistKey, a.listenedMs)),
      tracks: period.songs.map((s) => TasteSeedEntry.track(artist: s.songArtist ?? '', title: s.songTitle ?? '', listenedMs: s.listenedMs)),
      depth: preferences.seedDepth,
    );
  }

  void _updatePrefs(MusicDiscoveryPreferences next, {bool enable = false}) => unawaited(_persistAndReload(next, enable: enable));

  Future<void> _persistAndReload(
    MusicDiscoveryPreferences next, {
    SharedPreferences? prefs,
    bool enable = false,
    bool reuseSnapshotIfUnchanged = false,
    String? error,
  }) async {
    _refreshToken++;
    final normalized = next.mix != MusicDiscoveryMix.tracks && next.instrumentalOnly ? next.copyWith(instrumentalOnly: false) : next;
    final store = prefs ?? await _prefs;
    await store.setString(_preferencesKey, jsonEncode(normalized.toJson()));
    if (enable) await store.setBool(_enabledKey, true);
    final changed = !reuseSnapshotIfUnchanged || _preferences.cacheKey != normalized.cacheKey;
    final cached = changed ? await _readCachedSnapshot(store, normalized) : _rawSnapshot;
    if (!mounted) return;
    setState(() {
      _refreshing = _coldStart = false;
      if (enable) _enabled = true;
      _preferences = normalized;
      _rawSnapshot = cached;
      _applyOwnedFilter();
      _error = error;
      _errorKind = _DiscoveryErrorKind.general;
    });
    if (((reuseSnapshotIfUnchanged && !changed) || _isStale(cached)) && !_isOffline) {
      unawaited(_refresh(force: true));
    }
  }

  Future<void> _clearDiscoveryData(
    SharedPreferences prefs, {
    bool disable = false,
    MusicDiscoveryApiKeySyncState? nextKeyState,
    String? error,
  }) async {
    final clearSnapshot = disable || (nextKeyState != null && (nextKeyState.effectiveKey ?? '').isEmpty);
    if (clearSnapshot) {
      _refreshToken++;
      _refreshing = false;
      _closeLastFm();
      if (disable) await prefs.setBool(_enabledKey, false);
      await MusicDiscoveryCache.clearAll(prefs);
      if (!mounted) return;
    }
    setState(() {
      if (nextKeyState != null) _apiKeyState = nextKeyState;
      if (disable) _enabled = _showSavedOnly = false;
      if (clearSnapshot) { _refreshing = _coldStart = false; _rawSnapshot = _snapshot = null; }
      _error = error;
      _errorKind = _DiscoveryErrorKind.general;
    });
  }

  Future<void> _showSetup() async {
    final needsPersonalKey = _embeddedLastFmApiKey.isEmpty, canManageWebhook = _canManageHousehold;
    final result = await showDialog<DiscoverySetupResult>(
      context: context,
      builder: (_) => DiscoverySetupDialog(
        config: (
          enabled: _enabled, needsPersonalKey: needsPersonalKey,
          hasLocalKey: needsPersonalKey && _apiKeyState.localKey != null,
          canManageWebhook: canManageWebhook, apiKeyState: _apiKeyState, preferences: _preferences,
          libraryTags: splitMusicDiscoveryGenreTags(_activeLibrarySongs.map((s) => s.genre)),
          webhookUrl: _resolvedWebhookUrl, feedUrls: _feedUrls, onOpenUrl: (uri) => unawaited(_open(uri)),
        ),
      ),
    );
    if (result != null) {
      await _handleSetupResult(result, needsPersonalKey: needsPersonalKey, canManageWebhook: canManageWebhook);
    }
  }

  Future<void> _handleSetupResult(
    DiscoverySetupResult result, {
    required bool needsPersonalKey,
    required bool canManageWebhook,
  }) async {
    final prefs = await _prefs;
    switch (result) {
      case RemoveHouseholdKeyResult():
        final sync = _apiKeySync;
        if (sync == null) return;
        final removal = await sync.removeHouseholdKey(_apiKeyState);
        if (!mounted) return;
        await _clearDiscoveryData(
          prefs,
          nextKeyState: removal.state,
          error: removal.syncSucceeded
              ? null
              : 'Ariami could not remove the shared API key. Try again when connected as the server owner.',
        );
      case ClearLocalKeyResult():
        await _apiKeyStore.delete(prefs);
        if (!mounted) return;
        await _clearDiscoveryData(
          prefs,
          nextKeyState: MusicDiscoveryApiKeySyncState(
            embeddedKey: _apiKeyState.embeddedKey, localKey: null,
            householdKey: _apiKeyState.householdKey, remoteConfig: _apiKeyState.remoteConfig,
          ),
        );
      case DisableDiscoveryResult():
        await _clearDiscoveryData(prefs, disable: true);
      case EnableDiscoveryResult():
        _refreshToken++;
        String? syncWarning;
        if (needsPersonalKey && result.apiKey != null) {
          try {
            final saved = await _apiKeySync!.save(_apiKeyState, result.apiKey!);
            _apiKeyState = saved.state;
            if (saved.syncAttempted && !saved.syncSucceeded) {
              syncWarning = 'The API key was saved on this device, but Ariami '
                  'could not share it with the server. Try saving again when connected.';
            }
          } catch (_) {
            if (!mounted) return;
            _setError('Ariami could not save the API key locally. Try again.');
            return;
          }
        }
        await _persistAndReload(
          result.preferences, prefs: prefs, enable: true, reuseSnapshotIfUnchanged: true, error: syncWarning,
        );
        if (canManageWebhook && (result.webhookUrl ?? '') != (_resolvedWebhookUrl ?? '')) {
          await _saveWebhookUrl(result.webhookUrl);
        }
    }
  }

  Future<void> _saveWebhookUrl(String? webhookUrl) async {
    final client = _connection.apiClient;
    if (client == null || _isOffline) return;
    try {
      final updated = await client.putMusicDiscoveryWebhookUrl(webhookUrl);
      if (!mounted) return;
      setState(() { _webhookUrl = updated.webhookUrl; _feedToken = updated.feedToken ?? _feedToken; });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save webhook URL: $e')));
    }
  }

  List<MusicRecommendation> _itemsFor(
    MusicRecommendationKind kind,
    List<MusicRecommendation> Function(MusicRecommendationSnapshot) select,
  ) {
    if (_showSavedOnly) return _wishlist.where((i) => i.kind == kind).toList(growable: false);
    final snapshot = _snapshot;
    if (snapshot == null) return const [];
    final items = select(snapshot);
    return _dismissedKeys.isEmpty
        ? items
        : items.where((i) => !_dismissedKeys.contains(MusicDiscoveryCache.keyFor(i))).toList(growable: false);
  }

  Future<void> _dismiss(MusicRecommendation item) async {
    setState(() => _dismissedKeys = {..._dismissedKeys, MusicDiscoveryCache.keyFor(item)});
    final updated = await _cache.dismiss(await _prefs, item);
    if (mounted) setState(() => _dismissedKeys = updated);
  }

  Future<void> _restoreDismissed() async {
    setState(() => _dismissedKeys = {});
    await _cache.restoreAll(await _prefs);
  }

  String? _matchedLibraryArtist(MusicRecommendation item) {
    final candidate = (item.kind == MusicRecommendationKind.artist ? item.name : item.artist)?.trim();
    if (candidate == null || candidate.isEmpty) return null;
    return _library.artistTracks(candidate).isEmpty && _library.artistAlbums(candidate).isEmpty ? null : candidate;
  }

  void _openArtist(String artistName) => Navigator.of(context).pushNamed('/artist', arguments: artistName);

  static List<String> _quickStartTags(Iterable<String?> genres) {
    final library = splitMusicDiscoveryGenreTags(genres).toList()..sort();
    return {...library, ...MusicDiscoveryPreferences.commonTags}.take(8).toList(growable: false);
  }

  Future<void> _open(Uri uri) async {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open that link.')));
  }

  void _showFindLinks(MusicRecommendation item) {
    final links = [
      (Icons.radio_rounded, 'Last.fm', item.lastFmUrl),
      if (item.musicBrainzUrl != null) (Icons.fingerprint_rounded, 'MusicBrainz', item.musicBrainzUrl!),
      (Icons.play_circle_outline_rounded, 'YouTube Music', item.youtubeMusicUrl),
      (Icons.storefront_rounded, 'Bandcamp', item.bandcampUrl),
    ];
    showMiniPlayerAwareBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(item.displayTitle), subtitle: item.displaySubtitle == null ? null : Text(item.displaySubtitle!)),
            for (final (icon, label, uri) in links)
              ListTile(leading: Icon(icon), title: Text(label), onTap: () { Navigator.pop(sheetContext); _open(uri); }),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Discover'),
          centerTitle: false,
          backgroundColor: Colors.transparent,
          actions: [
            IconButton(tooltip: 'Discovery preferences', onPressed: _loading ? null : _showSetup, icon: const Icon(Icons.tune_rounded)),
            if (_enabled)
              IconButton(
                tooltip: 'Refresh recommendations',
                onPressed: _refreshing || _isOffline ? null : () => unawaited(_refresh()),
                icon: _refreshing
                    ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh_rounded),
              ),
          ],
        ),
        body: ContentWidthLimiter(child: _buildBody()),
      );

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (!_enabled || !_hasApiKey) return _buildOptInView();

    final isOffline = _isOffline, savedOnly = _showSavedOnly, snapshot = _snapshot;
    final groups = [
      (savedOnly ? 'Saved tracks' : 'Tracks to find', _itemsFor(MusicRecommendationKind.track, (s) => s.tracks)),
      (savedOnly ? 'Saved artists' : 'Artists to explore', _itemsFor(MusicRecommendationKind.artist, (s) => s.artists)),
      (savedOnly ? 'Saved albums' : 'Albums to try', _itemsFor(MusicRecommendationKind.album, (s) => s.albums)),
    ];
    final hasVisible = groups.any((g) => g.$2.isNotEmpty);
    final allDismissed = !savedOnly && snapshot != null && snapshot.recommendations.isNotEmpty && !hasVisible;
    final (errorLabel, errorAction) = switch (_errorKind) {
      _DiscoveryErrorKind.invalidApiKey => ('Update API key', () => unawaited(_showSetup())),
      _ => (isOffline ? null : 'Retry', isOffline ? null : () => unawaited(_refresh(force: true))),
    };

    return MiniPlayerScrollPaddingBuilder(
      builder: (context, bottomPadding) => ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPadding + 24),
        children: [
          DiscoveryHeader(
            snapshot: snapshot, preferences: _preferences, dismissedCount: _dismissedKeys.length,
            savedCount: _wishlist.length, showSavedOnly: savedOnly,
            onToggleSavedOnly: (v) => setState(() => _showSavedOnly = v),
            onUpdatePreferences: _updatePrefs,
            onOpenSetup: () => unawaited(_showSetup()),
            onRestoreDismissed: () => unawaited(_restoreDismissed()),
          ),
          if (!savedOnly && isOffline && snapshot != null)
            const DiscoveryBannerCard(icon: Icons.cloud_off_rounded, message: 'Offline — showing cached results.'),
          if (!savedOnly && _error != null)
            DiscoveryBannerCard(isError: true, message: _error!, actionLabel: errorLabel, onAction: errorAction),
          if (!savedOnly && _refreshing && snapshot == null)
            const Padding(padding: EdgeInsets.symmetric(vertical: 48), child: Center(child: CircularProgressIndicator()))
          else if (!savedOnly && _error != null && snapshot == null)
            const SizedBox.shrink()
          else if (!savedOnly && isOffline && snapshot == null)
            const DiscoveryStatusView(
              icon: Icons.cloud_off_rounded,
              title: 'Connect to discover new music',
              subtitle: 'No cached recommendations are saved for this filter.',
            )
          else if (!savedOnly && _coldStart && snapshot == null)
            _buildColdStartView()
          else if ((!savedOnly && snapshot == null) || !hasVisible)
            DiscoveryStatusView(
              icon: Icons.travel_explore_rounded,
              title: allDismissed ? 'All recommendations hidden' : 'No unowned matches yet',
              subtitle: allDismissed
                  ? 'Restore hidden recommendations or refresh for new ones.'
                  : 'Try changing your refinements or refresh later.',
              actions: [
                if (allDismissed) FilledButton(onPressed: () => unawaited(_restoreDismissed()), child: const Text('Restore hidden')),
                OutlinedButton(onPressed: () => unawaited(_showSetup()), child: const Text('Adjust filters')),
                OutlinedButton(onPressed: () => unawaited(_refresh(force: true)), child: const Text('Try again')),
              ],
            )
          else ...[
            for (final (title, items) in groups)
              if (items.isNotEmpty)
                DiscoveryRecommendationGroup(
                  title: title, items: items, matchedArtistFor: _matchedLibraryArtist, isWishlisted: _isWishlisted,
                  onToggleWishlist: (i) => unawaited(_toggleWishlist(i)), onOpenArtist: _openArtist,
                  onDismiss: savedOnly ? null : (i) => unawaited(_dismiss(i)), onFind: _showFindLinks,
                ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(children: [
                const Text(
                  'Ranked by Last.fm · identities assisted by MusicBrainz · full listening history stays in Ariami',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 12),
                ),
                Wrap(alignment: WrapAlignment.center, children: [
                  TextButton(onPressed: () => _open(Uri.parse('https://www.last.fm')), child: const Text('Powered by Last.fm')),
                  TextButton(onPressed: () => _open(Uri.parse('https://musicbrainz.org')), child: const Text('MusicBrainz')),
                ]),
              ]),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOptInView() => DiscoveryStatusView(
        prominent: true,
        icon: Icons.explore_rounded,
        title: 'Discover music from your Ariami listening',
        subtitle: 'Ariami calculates favourites privately and sends only a few selected names '
            'or exploration tags. There is no scrobbling and no Last.fm account connection.',
        extra: _error == null ? null : DiscoveryBannerCard(message: _error!, isError: true),
        actions: [
          FilledButton.icon(
            onPressed: _hasApiKey ? () => _updatePrefs(const MusicDiscoveryPreferences(), enable: true) : () => unawaited(_showSetup()),
            icon: const Icon(Icons.explore_rounded),
            label: Text(_hasApiKey ? 'Enable music discovery' : 'Add API key and enable'),
          ),
          if (_hasApiKey) OutlinedButton(onPressed: () => unawaited(_showSetup()), child: const Text('Customize')),
        ],
      );

  Widget _buildColdStartView() {
    final isAllTime = _preferences.tasteRange.isAllTime;
    final quickTags = _quickStartTags(_activeLibrarySongs.map((s) => s.genre));
    return DiscoveryStatusView(
      icon: Icons.explore_outlined,
      padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
      title: isAllTime ? 'Pick a genre to start exploring' : 'No listening recorded in ${_preferences.tasteRange.title()}',
      subtitle: isAllTime
          ? 'Ariami does not have listening favourites yet. Choose a tag below to discover music right away, or listen in your library first.'
          : 'Try exploring a tag below, or switch back to all-time listening.',
      extra: quickTags.isEmpty
          ? null
          : Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
              for (final tag in quickTags)
                ActionChip(
                  label: Text(musicDiscoveryTagLabel(tag)),
                  onPressed: () => _updatePrefs(_preferences.copyWith(preferredTags: {..._preferences.preferredTags, tag})),
                ),
            ]),
      actions: [
        if (!isAllTime)
          FilledButton(onPressed: () => _updatePrefs(_preferences.copyWith(tasteRange: StatsRange.all)), child: const Text('Use all-time listening')),
        OutlinedButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Browse library')),
      ],
    );
  }
}
