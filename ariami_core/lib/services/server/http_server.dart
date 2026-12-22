import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:shelf_static/shelf_static.dart';
import 'package:path/path.dart' as p;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:ariami_core/services/server/http_server_limiters.dart';
import 'package:ariami_core/services/server/connection_manager.dart';
import 'package:ariami_core/services/server/streaming_service.dart';
import 'package:ariami_core/services/server/response_compression.dart';
import 'package:ariami_core/services/server/tailscale_path_diagnostics.dart';
import 'package:ariami_core/services/transcoding/transcode_slots_policy.dart';
import 'package:ariami_core/services/transcoding/transcoding_service.dart';
import 'package:ariami_core/services/artwork/artwork_service.dart';
import 'package:ariami_core/services/artwork/image_normalizer.dart';
import 'package:ariami_core/models/quality_preset.dart';
import 'package:ariami_core/models/artwork_batch_codec.dart';
import 'package:ariami_core/models/artwork_size.dart';
import 'package:ariami_core/models/server_origin.dart';
import 'package:ariami_core/models/websocket_models.dart';
import 'package:ariami_core/models/connect_models.dart';
import 'package:ariami_core/models/feature_flags.dart';
import 'package:ariami_core/models/host_controls.dart';
import 'package:ariami_core/services/library/library_manager.dart';
import 'package:ariami_core/services/library/library_upload_paths.dart';
import 'package:ariami_core/services/library/playlist_decision_store.dart';
import 'package:ariami_core/services/catalog/catalog_repository.dart';
import 'package:ariami_core/services/catalog/song_attribute_query.dart';
import 'package:ariami_core/services/catalog/song_attribute_repository.dart';
import 'package:ariami_core/services/auth/auth_service.dart';
import 'package:ariami_core/services/auth/user_store.dart'
    show UserExistsException;
import 'package:ariami_core/models/auth_models.dart';
import 'package:ariami_core/models/api_models.dart' show ApiErrorCodes;
import 'package:ariami_core/models/download_job_models.dart';
import 'package:ariami_core/models/user_activity_row.dart';
import 'package:ariami_core/services/discovery/discovery_responder.dart';
import 'package:ariami_core/services/server/device_name_store.dart';
import 'package:ariami_core/services/server/stream_tracker.dart';
import 'package:ariami_core/services/server/download_job_service.dart';
import 'package:ariami_core/services/server/metrics_service.dart';
import 'package:ariami_core/services/server/network_endpoint_monitor.dart';
import 'package:ariami_core/services/server/server_port_policy.dart';
import 'package:ariami_core/services/server/v2_handlers.dart';
import 'package:ariami_core/services/connect/connect_hub.dart';
import 'package:ariami_core/app_version.dart';
import 'package:ariami_core/services/setup/music_folder_path_helper.dart';
import 'package:ariami_core/services/reset/reset_service.dart' show ResetScope;
import 'package:ariami_core/models/listening_stats_models.dart';
import 'package:ariami_core/models/wrapped_models.dart';
import 'package:ariami_core/services/library/album_identity.dart';
import 'package:ariami_core/services/library/library_genre_index.dart';
import 'package:ariami_core/services/stats/listening_stats_store.dart';
import 'package:ariami_core/services/stats/wrapped/wrapped_calculator.dart';
import 'package:ariami_core/models/hidden_item.dart';
import 'package:ariami_core/models/library_curation.dart';
import 'package:ariami_core/models/pinned_item.dart';
import 'package:ariami_core/services/curation/user_library_curation_store.dart';
import 'package:ariami_core/services/hidden/hidden_item_store.dart';
import 'package:ariami_core/services/server/server_data_layout.dart';
import 'package:ariami_core/services/pins/pinned_item_store.dart';
import 'package:ariami_core/services/playlists/created_playlist_id.dart';
import 'package:ariami_core/services/playlists/playlist_edit_reconcile.dart';
import 'package:ariami_core/services/playlists/playlist_edit_store.dart';
import 'package:ariami_core/services/playlists/playlist_image_store.dart';
import 'package:ariami_core/models/artist_image_info.dart';
import 'package:ariami_core/services/artists/artist_image_store.dart';
import 'package:ariami_core/services/stats/credited_artist_splitter.dart';
import 'package:ariami_core/services/license/license_file_store.dart';
import 'package:ariami_core/services/update/server_update_checker.dart';
import 'package:ariami_core/services/recommendations/household_music_discovery_store.dart';
import 'package:ariami_core/services/recommendations/music_recommendation_models.dart';
import 'package:ariami_core/services/recommendations/music_recommendation_service.dart';
import 'package:ariami_core/services/recommendations/musicbrainz_identity_client.dart';
import 'package:ariami_core/models/library_structure.dart';

part 'http_server_parts/lifecycle_and_config_part.dart';
part 'http_server_parts/router_registration_part.dart';
part 'http_server_parts/middleware_and_metrics_part.dart';
part 'http_server_parts/setup_and_stats_handlers_part.dart';
part 'http_server_parts/auth_handlers_part.dart';
part 'http_server_parts/admin_handlers_part.dart';
part 'http_server_parts/media_ticket_handlers_part.dart';
part 'http_server_parts/connection_handlers_part.dart';
part 'http_server_parts/download_jobs_handlers_part.dart';
part 'http_server_parts/library_and_artwork_handlers_part.dart';
part 'http_server_parts/stream_and_download_handlers_part.dart';
part 'http_server_parts/websocket_and_static_part.dart';
part 'http_server_parts/listening_stats_handlers_part.dart';
part 'http_server_parts/pins_handlers_part.dart';
part 'http_server_parts/hidden_handlers_part.dart';
part 'http_server_parts/curation_handlers_part.dart';
part 'http_server_parts/playlist_edits_handlers_part.dart';
part 'http_server_parts/artist_images_handlers_part.dart';
part 'http_server_parts/image_normalization_part.dart';
part 'http_server_parts/license_handlers_part.dart';
part 'http_server_parts/music_discovery_config_handlers_part.dart';
part 'http_server_parts/playlist_suggestions_handlers_part.dart';
part 'http_server_parts/song_attributes_handlers_part.dart';
part 'http_server_parts/library_upload_handlers_part.dart';

class AriamiHttpServer {
  static final AriamiHttpServer _instance = AriamiHttpServer._internal();
  factory AriamiHttpServer() => _instance;
  AriamiHttpServer._internal() {
    _downloadLimiter = WeightedFairDownloadLimiter(
      maxConcurrent: _maxConcurrentDownloads,
      maxQueue: _maxDownloadQueue,
      maxConcurrentPerUser: _maxConcurrentDownloadsPerUser,
      maxQueuePerUser: _maxDownloadQueuePerUser,
    );
  }

  HttpServer? _server;
  final ConnectionManager _connectionManager = ConnectionManager();
  final StreamingService _streamingService = StreamingService();
  final LibraryManager _libraryManager = LibraryManager();
  final AuthService _authService = AuthService();
  final StreamTracker _streamTracker = StreamTracker();
  TranscodingService? _transcodingService;
  ArtworkService? _artworkService;

  /// Downsizes user-uploaded images (avatars, playlist covers, artist photos).
  final ImageNormalizer _imageNormalizer = ImageNormalizer();
  String? _tailscaleIp;
  String? _lanIp;
  String? _advertisedIp; // The IP to show in QR code (Tailscale or LAN IP)
  String? _lanServerAlias;
  String? _tailscaleServerAlias;
  Future<void> Function({String? lanAlias, String? tailscaleAlias})?
      _onEndpointAliasesChanged;
  String? _publicOrigin; // HTTPS origin exposed by a trusted reverse proxy.
  int _port = 8080;
  int? _attemptedPort;
  bool _portFallbackUsed = false;

  // Port clients are told to connect on, when it differs from the port the
  // server binds. Only set behind a port remap the server cannot observe —
  // `docker run -p 2000:8080` binds 8080 inside the container while clients
  // must use 2000. Null means "advertise the port we bound", which is the
  // right answer for every non-remapped install.
  int? _advertisedPortOverride;
  int get _advertisedPort => _advertisedPortOverride ?? _port;
  final List<WebSocketChannel> _webSocketClients = [];
  final Map<WebSocketChannel, String> _webSocketDeviceIds = {};
  final Map<WebSocketChannel, String> _webSocketSessionTokens = {};
  final AriamiConnectHub _connectHub = AriamiConnectHub();
  late final TailscalePathDiagnostics _tailscalePathDiagnostics =
      TailscalePathDiagnostics(
    shouldSample: () =>
        _connectionManager.clientCount > 0 ||
        _webSocketClients.isNotEmpty ||
        _streamTracker.activeStreamCount > 0,
  );

  /// User-chosen device display names, overlaid on the names clients report
  /// when they identify. Initialized in [initializeAuth] beside sessions.
  final DeviceNameStore _deviceNameStore = DeviceNameStore();

  /// Per-account listening statistics (event log + rollups). Initialized in
  /// [initializeAuth] next to the auth stores; stays open for the process
  /// lifetime so server restarts within one run don't churn the database.
  ListeningStatsStore? _listeningStatsStore;
  final Map<String, ({int cachedAtMs, Map<String, dynamic> payload})>
      _wrappedCache = {};

  /// Account-scoped album/playlist shortcuts. This database is deliberately
  /// separate from the catalog so a library rescan cannot remove user data.
  PinnedItemStore? _pinnedItemStore;

  /// Account-scoped "keep this out of my library lists" choices. Separate from
  /// the catalog for the same reason as the pins above.
  HiddenItemStore? _hiddenItemStore;

  /// Account-scoped library curation rules and mode (superset of legacy hidden
  /// items). Exposed so local server dashboards can read summaries in-process.
  UserLibraryCurationStore? _curationStore;

  UserLibraryCurationStore? get curationStore =>
      (_curationStore != null && _curationStore!.isInitialized)
          ? _curationStore
          : null;

  /// Account-scoped server playlist edits. This database is deliberately
  /// separate from the catalog so a library rescan cannot remove user data.
  PlaylistEditStore? _playlistEditStore;

  /// Account-scoped custom playlist cover images. Lives beside the edit
  /// store so a library rescan cannot remove user data.
  PlaylistImageStore? _playlistImageStore;

  /// Account-scoped custom artist photos. Lives beside the other user data
  /// stores so a library rescan cannot remove user data.
  ArtistImageStore? _artistImageStore;

  /// Opaque client-uploaded license file, relayed verbatim to other
  /// devices on this server. Clients verify it themselves.
  LicenseFileStore? _licenseFileStore;

  /// Household Last.fm application key and wishlist shared by authenticated clients.
  HouseholdMusicDiscoveryStore? _householdMusicDiscoveryStore;
  MusicBrainzIdentityClient? _musicBrainzClient;

  MusicBrainzIdentityClient get _musicBrainz =>
      _musicBrainzClient ??= MusicBrainzIdentityClient();

  void setMusicBrainzClientForTesting(MusicBrainzIdentityClient? client) {
    _musicBrainzClient?.close();
    _musicBrainzClient = client;
  }

  /// User profile pictures stored beside auth/account data.
  String? _userAvatarsDirectoryPath;

  final Set<String> _degradedStores = <String>{};

  Set<String> get degradedStores => Set<String>.unmodifiable(_degradedStores);

  // Download concurrency controls (multi-user fairness)
  static const int _defaultMaxConcurrentDownloads = 4;
  static const int _defaultMaxDownloadQueue = 10000;
  static const int _defaultMaxConcurrentDownloadsPerUser = 2;
  static const int _defaultMaxDownloadQueuePerUser = 10000;
  static const int _defaultMaxDownloadJobQueuePerUser = 10000;

  /// How long an active download may make no progress before its concurrency
  /// slot is reclaimed. Long enough that a genuinely slow client is never
  /// penalised — this exists to free slots held by connections that are gone
  /// but have not been reaped yet.
  static const Duration _downloadSlotStallTimeout = Duration(minutes: 2);
  int _maxConcurrentDownloads = _defaultMaxConcurrentDownloads;
  int _maxDownloadQueue = _defaultMaxDownloadQueue;
  int _maxConcurrentDownloadsPerUser = _defaultMaxConcurrentDownloadsPerUser;
  int _maxDownloadQueuePerUser = _defaultMaxDownloadQueuePerUser;
  late WeightedFairDownloadLimiter _downloadLimiter;
  final Map<String, int> _inFlightDownloadTranscodesByUser = <String, int>{};

  // Artwork request quotas (only enforced for server-managed FFmpeg resizing).
  static const int _defaultMaxConcurrentArtworkPerUser = 4;
  static const int _defaultMaxArtworkQueuePerUser = 24;
  final Map<String, SimpleLimiter> _artworkUserLimiters = {};
  static const int _defaultRetryAfterSeconds = 5;
  static const String _desktopDashboardAdminDeviceId =
      'desktop_dashboard_admin';
  static const String _desktopDashboardAdminDeviceName =
      'Ariami Desktop Dashboard';
  static const String _cliWebDashboardDeviceName = 'Ariami CLI Web Dashboard';
  static const String _clientTypeDashboard = 'dashboard';
  static const String _clientTypeUserDevice = 'user_device';
  static const String _clientTypeUnauthenticated = 'unauthenticated';
  bool _libraryListenersRegistered = false;
  void Function()? _scanCompleteListener;
  void Function()? _durationsReadyListener;

  String? _musicFolderPath;

  bool _isContainerized = false;
  final ServerUpdateChecker _serverUpdateChecker = ServerUpdateChecker();
  ServerUpdateInfo? _serverUpdateInfo;
  Timer? _serverUpdateTimer;
  String? _lastLoggedUpdateVersion;

  bool _authRequired = false;
  bool _legacyMode = true;
  AriamiFeatureFlags _featureFlags = const AriamiFeatureFlags();
  final AriamiMetricsService _metricsService = AriamiMetricsService();
  final Map<String, _AuthEndpointRateLimitTracker> _authEndpointAttempts =
      <String, _AuthEndpointRateLimitTracker>{};
  final Map<String, DateTime> _registrationTokens = <String, DateTime>{};
  int _lastBroadcastSyncToken = 0;
  final Random _secureRandom = Random.secure();
  static const Duration _registrationTokenTtl = Duration(minutes: 10);

  // Whether the pre-auth account picker endpoints (/api/auth/users and
  // /api/auth/user-avatar/<username>) answer. Default OFF: while enabled, any
  // LAN/tailnet device can enumerate household usernames before signing in.
  // Owners opt in from the desktop/CLI dashboards for the TV picker
  // experience; TV falls back to typed sign-in while disabled.
  bool _publicUserPickerEnabled = false;

  // Whether X-Forwarded-For headers are trusted when resolving client IPs
  // for rate limiting. Off by default: a direct client can forge the header
  // to rotate rate-limit buckets. Only enable when Ariami runs behind a
  // reverse proxy the owner controls.
  bool _trustProxyHeaders = false;

  /// Trust `X-Forwarded-For` when resolving client IPs (rate limiting).
  ///
  /// Leave disabled unless Ariami is deployed behind a trusted reverse
  /// proxy; otherwise clients can spoof their address.
  void setTrustProxyHeaders(bool enabled) {
    _trustProxyHeaders = enabled;
  }

  /// Advertise the HTTPS origin clients should use outside the private LAN.
  ///
  /// The origin is configuration, not request-derived data: trusting Host or
  /// X-Forwarded-Host here would allow header injection into QR payloads and
  /// media URLs. Invalid or non-HTTPS values fail startup instead.
  void setPublicOrigin(String? value) {
    if (value == null || value.trim().isEmpty) {
      _publicOrigin = null;
      return;
    }
    final normalized = normalizeSecurePublicOrigin(value);
    if (normalized == null) {
      throw ArgumentError.value(
        value,
        'value',
        'Public origin must be an HTTPS origin with no credentials, path, '
            'query, or fragment',
      );
    }
    _publicOrigin = normalized;
  }

  /// Advertise [value] as the port clients should connect on, instead of the
  /// port the server binds.
  ///
  /// Only needed when something outside the process remaps the port and the
  /// server cannot see it — a container published as `-p 2000:8080`. Call
  /// before [start] so LAN discovery answers with the same port. Pass null to
  /// advertise the bound port (the default).
  void setAdvertisedPort(int? value) {
    if (value != null && (value < 1 || value > 65535)) {
      throw ArgumentError.value(
        value,
        'value',
        'Advertised port must be between 1 and 65535',
      );
    }
    _advertisedPortOverride = value;
  }

  String? get lanServerAlias => _lanServerAlias;

  String? get tailscaleServerAlias => _tailscaleServerAlias;

  /// Normalizes a user-supplied endpoint display alias.
  ///
  /// Returns null if empty/blank. Throws [ArgumentError] if longer than 40 chars.
  static String? normalizeEndpointAlias(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length > 40) {
      throw ArgumentError.value(
        value,
        'alias',
        'Endpoint alias must not exceed 40 characters',
      );
    }
    return trimmed;
  }

  void setEndpointAliases({String? lanAlias, String? tailscaleAlias}) {
    _lanServerAlias = normalizeEndpointAlias(lanAlias);
    _tailscaleServerAlias = normalizeEndpointAlias(tailscaleAlias);
  }

  /// Registers a persistence callback invoked when endpoint aliases are updated via API.
  void setOnEndpointAliasesChanged(
    Future<void> Function({String? lanAlias, String? tailscaleAlias})? callback,
  ) {
    _onEndpointAliasesChanged = callback;
  }

  // One-time code that authorizes creating the FIRST owner account from a
  // non-local client (e.g. the CLI web dashboard opened from another machine
  // on a headless install). Displayed only on the server's own console;
  // cleared as soon as an owner exists.
  String? _ownerBootstrapCode;

  // Unauthenticated WebSocket guardrails: sockets must identify promptly and
  // each client IP may only hold a few unidentified sockets at once.
  static const int _maxPendingWebSocketsPerIp = 8;
  static const Duration _webSocketIdentifyTimeout = Duration(seconds: 20);
  static const Duration _webSocketShutdownGrace = Duration(seconds: 2);
  final Map<WebSocketChannel, _PendingWebSocketState> _pendingWebSockets = {};
  final Map<String, int> _pendingWebSocketCountByIp = <String, int>{};

  bool get publicUserPickerEnabled => _publicUserPickerEnabled;

  /// In-process read of [userId]'s Spotify import status. The HTTP equivalent is
  /// `GET /api/v2/listening/import-status`.
  /// Null while the stats database is not ready.
  SpotifyImportStatus? getSpotifyImportStatus(String userId) {
    final store = _listeningStatsStore;
    if (store == null || !store.isInitialized) return null;
    return store.getSpotifyImportStatus(userId);
  }

  /// Enable/disable the unauthenticated sign-in account picker at runtime.
  ///
  /// Hosts own persistence: they apply their saved setting on every start
  /// (the flag resets to off on [stop]) and register
  /// [setPublicUserPickerPersistCallback] so changes made through the admin
  /// endpoint survive restarts.
  void setPublicUserPickerEnabled(bool enabled) {
    _publicUserPickerEnabled = enabled;
  }

  Future<void> Function(bool enabled)? _publicUserPickerPersistCallback;

  /// Called with the new value when `/api/admin/user-picker` changes the
  /// setting, so the hosting app can persist the owner's choice.
  void setPublicUserPickerPersistCallback(
    Future<void> Function(bool enabled)? callback,
  ) {
    _publicUserPickerPersistCallback = callback;
  }

  String? _webAssetsPath;
  String? _webPlayerAssetsPath;

  // Callback for getting Tailscale status (optional)
  Future<Map<String, dynamic>> Function()? _tailscaleStatusCallback;

  Future<NetworkEndpoints> Function()? _endpointDiscoveryCallback;
  NetworkEndpointMonitor? _endpointMonitor;

  // Answers LAN discovery probes (UDP beacon + mDNS) while the server runs,
  // so client apps find this server without scanning. Best-effort:
  // its failures never affect the HTTP server. Hosts may opt out before
  // start() via [setDiscoveryResponderEnabled].
  final DiscoveryResponder _discoveryResponder = DiscoveryResponder();
  bool _discoveryResponderEnabled = true;
  final StreamController<Map<String, dynamic>> _endpointsChangedController =
      StreamController<Map<String, dynamic>>.broadcast();

  // Callbacks for setup operations (optional)
  Future<String?> Function()? _getConfiguredMusicFolderPathCallback;
  Future<bool> Function(String path)? _setMusicFolderCallback;
  Future<bool> Function()? _startScanCallback;
  Future<Map<String, dynamic>> Function()? _getScanStatusCallback;
  Future<bool> Function()? _markSetupCompleteCallback;
  Future<bool> Function()? _getSetupStatusCallback;
  Future<Map<String, dynamic>> Function()? _transitionToBackgroundCallback;

  // Callbacks for transcode slot configuration (optional)
  Future<TranscodeSlotsSnapshot> Function()? _getTranscodeSlotsSnapshotCallback;
  Future<TranscodeSlotsSnapshot> Function(int? slots)?
      _setTranscodeSlotsOverrideCallback;

  // Callbacks for host-level controls: start-at-boot and self-reset (CLI use).
  // Desktop manages both in-process and leaves these unset.
  Future<HostControlsSnapshot> Function()? _getHostControlsCallback;
  Future<HostControlsSnapshot> Function(bool enabled)? _setAutostartCallback;
  Future<HostResetOutcome> Function(ResetScope scope)? _resetHostCallback;

  String _generateRegistrationTokenValue() {
    final buffer = StringBuffer();
    for (var i = 0; i < 32; i++) {
      final byte = _secureRandom.nextInt(256);
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Generate a short, human-typeable invite code (canonical form: uppercase,
  /// no separators). Uses an unambiguous alphabet (no 0/1/I/L/O/U) so it can be
  /// read aloud or relayed without confusion. Displayed grouped (e.g. XXXX-XXXX)
  /// by clients, but stored/validated in this canonical form.
  String _generateInviteCodeValue() {
    const alphabet = '23456789ABCDEFGHJKMNPQRSTVWXYZ';
    final buffer = StringBuffer();
    for (var i = 0; i < 8; i++) {
      buffer.write(alphabet[_secureRandom.nextInt(alphabet.length)]);
    }
    return buffer.toString();
  }
}

/// Tracks an unidentified WebSocket so it can be evicted if it never
/// identifies, and so per-IP pending caps can be released on close.
class _PendingWebSocketState {
  _PendingWebSocketState({required this.remoteIp, required this.timeout});

  final String remoteIp;
  final Timer timeout;
}
