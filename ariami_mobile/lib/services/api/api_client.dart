import 'dart:convert';
import 'dart:typed_data';

import 'package:ariami_core/models/library_curation.dart';
import 'package:ariami_core/models/lyrics_models.dart';
import 'package:ariami_core/models/music_availability.dart';
import 'package:ariami_core/models/wrapped_models.dart';
import 'package:ariami_core/services/recommendations/music_discovery_api_key_config.dart';
import 'package:ariami_core/services/recommendations/music_recommendation_models.dart';
import 'package:http/http.dart' as http;

import '../../models/api_models.dart';
import '../../models/auth_models.dart';
import '../../models/quality_settings.dart';
import '../../models/server_info.dart';

class ApiClient {
  MusicAvailability musicAvailability = MusicAvailability.unknown;
  void Function(MusicAvailability)? onMusicAvailabilityChanged;

  final ServerInfo serverInfo;
  final Duration timeout;
  final String? deviceId;
  final String? deviceName;
  final http.Client _client;
  String? sessionToken;
  void Function()? onSessionExpired;

  ApiClient({
    required this.serverInfo,
    this.timeout = const Duration(seconds: 10),
    this.deviceId,
    this.deviceName,
    this.sessionToken,
    this.onSessionExpired,
    http.Client? client,
  }) : _client = client ?? http.Client();

  void close() {
    onMusicAvailabilityChanged = null;
    _client.close();
  }

  String get baseUrl => '${serverInfo.baseUrl}/api';

  Future<Map<String, dynamic>> ping({String? deviceId}) async {
    final response = await _get(
      deviceId == null
          ? '/ping'
          : '/ping?deviceId=${Uri.encodeComponent(deviceId)}',
    );
    musicAvailability =
        MusicAvailability.fromJson(response['musicAvailability']);
    onMusicAvailabilityChanged?.call(musicAvailability);
    return response;
  }

  Future<ConnectResponse> connect(ConnectRequest request) async =>
      ConnectResponse.fromJson(await _post('/connect', request.toJson()));

  Future<DisconnectResponse> disconnect(DisconnectRequest request) async =>
      DisconnectResponse.fromJson(await _post('/disconnect', request.toJson()));

  Future<Map<String, dynamic>> updateEndpointAliases({
    String? lanAlias,
    String? tailscaleAlias,
  }) =>
      _post(
        '/server-info/aliases',
        {'lanAlias': lanAlias, 'tailscaleAlias': tailscaleAlias},
        tokenOverride: (sessionToken?.isNotEmpty ?? false) ? sessionToken : null,
      );

  Future<RegisterResponse> register(RegisterRequest request) async =>
      RegisterResponse.fromJson(await _post('/auth/register', request.toJson()));

  Future<LoginResponse> login(LoginRequest request) async =>
      LoginResponse.fromJson(await _post('/auth/login', request.toJson()));

  Future<LogoutResponse> logout(String sessionToken) async =>
      LogoutResponse.fromJson(
        await _post('/auth/logout', const {}, tokenOverride: sessionToken),
      );

  Future<Map<String, dynamic>> getCurrentUser(String sessionToken) =>
      _get('/me', tokenOverride: sessionToken);

  Future<SongLyrics?> getLyrics(String songId) async {
    try {
      return SongLyrics.fromJson(
        await _get('/lyrics/${Uri.encodeComponent(songId)}'),
      );
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> getCurrentUserAvatar(String sessionToken) =>
      _getBytes('/me/avatar', tokenOverride: sessionToken);

  Future<Map<String, dynamic>> uploadCurrentUserAvatar(
    String sessionToken, {
    required Uint8List bytes,
    required String contentType,
  }) =>
      _putBytesJson(
        '/me/avatar',
        bytes: bytes,
        contentType: contentType,
        tokenOverride: sessionToken,
      );

  Future<void> deleteCurrentUserAvatar(String sessionToken) => _send(
        '/me/avatar',
        (uri, headers) => _client.delete(uri, headers: headers),
        _checkStatus,
        tokenOverride: sessionToken,
      );

  Future<ServerInfo> getServerInfo() async =>
      ServerInfo.fromJson(await _get('/server-info'));

  Future<List<AlbumModel>> getAlbums() =>
      _getModelList('/albums', 'albums', AlbumModel.fromJson);

  Future<AlbumDetailResponse> getAlbumDetail(String albumId) async =>
      AlbumDetailResponse.fromJson(await _get('/albums/$albumId'));

  Future<List<SongModel>> getSongs() =>
      _getModelList('/songs', 'songs', SongModel.fromJson);

  Future<V2BootstrapResponse> getV2BootstrapPage(String? cursor, int limit) async =>
      V2BootstrapResponse.fromJson(await _get(_endpointWithQuery(
        '/v2/bootstrap',
        {if (cursor != null && cursor.isNotEmpty) 'cursor': cursor, 'limit': '$limit'},
      )));

  Future<V2ChangesResponse> getV2Changes(int since, int limit) async =>
      V2ChangesResponse.fromJson(await _get(
        _endpointWithQuery('/v2/changes', {'since': '$since', 'limit': '$limit'}),
      ));

  Future<DownloadJobCreateResponse> createV2DownloadJob(
    DownloadJobCreateRequest request,
  ) async =>
      DownloadJobCreateResponse.fromJson(
        await _post('/v2/download-jobs', request.toJson()),
      );

  Future<DownloadJobStatusResponse> getV2DownloadJobStatus(String jobId) async =>
      DownloadJobStatusResponse.fromJson(
        await _get('/v2/download-jobs/${Uri.encodeComponent(jobId)}'),
      );

  Future<DownloadJobItemsResponse> getV2DownloadJobItems(
    String jobId, {
    String? cursor,
    int limit = 100,
  }) async =>
      DownloadJobItemsResponse.fromJson(await _get(_endpointWithQuery(
        '/v2/download-jobs/${Uri.encodeComponent(jobId)}/items',
        {if (cursor != null && cursor.isNotEmpty) 'cursor': cursor, 'limit': '$limit'},
      )));

  Future<DownloadJobCancelResponse> cancelV2DownloadJob(String jobId) async =>
      DownloadJobCancelResponse.fromJson(
        await _post('/v2/download-jobs/${Uri.encodeComponent(jobId)}/cancel', const {}),
      );

  Future<Map<String, dynamic>> postListeningEvents(
    List<Map<String, dynamic>> events,
  ) =>
      _post('/v2/listening/events', {'events': events});

  Future<Map<String, dynamic>> getListeningSummary() =>
      _get('/v2/listening/summary');

  Future<Map<String, dynamic>> getListeningDay(String date, {int limit = 50}) =>
      _get(_endpointWithQuery('/v2/listening/day', {'date': date, 'limit': '$limit'}));

  Future<Map<String, dynamic>> getListeningPeriod({
    required String from,
    required String to,
    int limit = 50,
  }) =>
      _get(_endpointWithQuery(
        '/v2/listening/period',
        {'from': from, 'to': to, 'limit': '$limit'},
      ));

  Future<Map<String, dynamic>> getListeningArtists({int? days, int limit = 50}) =>
      _get(_endpointWithQuery(
        '/v2/listening/artists',
        {if (days != null) 'days': '$days', 'limit': '$limit'},
      ));

  Future<Map<String, dynamic>> postListeningReset() =>
      _post('/v2/listening/reset', const {});

  Future<WrappedYearsSummary?> getWrappedYears({bool includeImported = true}) =>
      _getOrNullOn404(
        _endpointWithQuery('/v2/listening/wrapped/years', {'includeImported': '$includeImported'}),
        WrappedYearsSummary.fromJson,
      );

  Future<WrappedReport?> getWrappedReport({
    WrappedScope scope = WrappedScope.year,
    int? year,
    bool includeImported = true,
  }) =>
      _getOrNullOn404(
        _endpointWithQuery('/v2/listening/wrapped', {
          'scope': scope.wire,
          if (scope == WrappedScope.year && year != null) 'year': '$year',
          'includeImported': '$includeImported',
        }),
        WrappedReport.fromJson,
      );

  Future<List<Map<String, dynamic>>> getPins() async =>
      _mapList((await _get('/pins'))['pins']);

  Future<void> pinItem(String type, String targetId) async =>
      _post('/pins', {'type': type, 'targetId': targetId});

  Future<void> unpinItem(String type, String targetId) async => _delete(
        '/pins/${Uri.encodeComponent(type)}/${Uri.encodeComponent(targetId)}',
      );

  Future<UserLibraryCuration> getCuration() async =>
      UserLibraryCuration.fromJson(await _get('/v2/curation'));

  Future<UserLibraryCuration> putCuration(Map<String, dynamic> body) async =>
      UserLibraryCuration.fromJson(await _put('/v2/curation', body));

  Future<List<Map<String, dynamic>>> importPins(
    List<dynamic> pins, {
    required bool replace,
  }) async =>
      _mapList((await _post('/pins/import', {'pins': pins, 'replace': replace}))['pins']);

  Future<
      ({
        List<Map<String, dynamic>> edits,
        List<Map<String, dynamic>> images,
      })> getPlaylistEditsAndImages() async {
    final response = await _get('/playlists/edits');
    return (edits: _mapList(response['edits']), images: _mapList(response['images']));
  }

  Future<void> putPlaylistEdit(
    String playlistId, {
    required List<String> songIds,
    String? name,
    required List<String> baseSnapshot,
  }) async =>
      _put('/playlists/${Uri.encodeComponent(playlistId)}/edit', {
        'songIds': songIds,
        'name': name,
        'baseSnapshot': baseSnapshot,
      });

  Future<void> deletePlaylistEdit(String playlistId) async =>
      _delete('/playlists/${Uri.encodeComponent(playlistId)}/edit');

  Future<int?> putPlaylistImage(
    String playlistId, {
    required Uint8List bytes,
    required String contentType,
  }) =>
      _putVersionedImage(
        '/playlists/${Uri.encodeComponent(playlistId)}/image',
        bytes: bytes,
        contentType: contentType,
      );

  Future<Uint8List?> getPlaylistImage(String playlistId) =>
      _getBytes('/playlists/${Uri.encodeComponent(playlistId)}/image');

  Future<void> deletePlaylistImage(String playlistId) async =>
      _delete('/playlists/${Uri.encodeComponent(playlistId)}/image');

  Future<Map<String, int>> getArtistImages() async {
    try {
      final list = (await _get('/v2/artists/images'))['images'];
      if (list is! List) return const {};
      return {
        for (final item in list.whereType<Map>())
          if ((item['artistKey'] as String? ?? '').isNotEmpty &&
              item['updatedAt'] is num)
            item['artistKey'] as String: (item['updatedAt'] as num).toInt(),
      };
    } catch (_) {
      return const {};
    }
  }

  String artistImageUrl(String artistName, {int? version}) => _mediaUrl(
        '/artists/${Uri.encodeComponent(artistName)}/image',
        {if (version != null) 'v': '$version'},
      );

  Future<int?> putArtistImage(
    String artistName, {
    required Uint8List bytes,
    required String contentType,
  }) =>
      _putVersionedImage(
        '/artists/${Uri.encodeComponent(artistName)}/image',
        bytes: bytes,
        contentType: contentType,
      );

  Future<void> deleteArtistImage(String artistName) async =>
      _delete('/artists/${Uri.encodeComponent(artistName)}/image');

  Future<void> putLicenseFile(String licenseFile) async =>
      _put('/license', {'licenseFile': licenseFile});

  Future<MusicDiscoveryApiKeyConfig> getMusicDiscoveryApiKeyConfig() async =>
      MusicDiscoveryApiKeyConfig.fromJson(await _get('/music-discovery/config'));

  Future<MusicDiscoveryApiKeyConfig> putMusicDiscoveryApiKey(
    String apiKey, {
    bool onlyIfMissing = false,
  }) async =>
      MusicDiscoveryApiKeyConfig.fromJson(await _put('/music-discovery/config', {
        'lastFmApiKey': apiKey,
        if (onlyIfMissing) 'onlyIfMissing': true,
      }));

  Future<MusicDiscoveryApiKeyConfig> deleteMusicDiscoveryApiKey() async =>
      MusicDiscoveryApiKeyConfig.fromJson(
        await _delete('/music-discovery/config'),
      );

  Future<MusicDiscoveryApiKeyConfig> putMusicDiscoveryWebhookUrl(
    String? webhookUrl,
  ) async =>
      MusicDiscoveryApiKeyConfig.fromJson(
        await _put('/music-discovery/config', {'webhookUrl': webhookUrl ?? ''}),
      );

  Future<Map<String, dynamic>> getMusicDiscoveryWishlist() =>
      _get('/music-discovery/wishlist');

  Future<Map<String, dynamic>> addMusicDiscoveryWishlistItem(
    MusicRecommendation item,
  ) =>
      _post('/music-discovery/wishlist', item.toJson());

  Future<Map<String, dynamic>> removeMusicDiscoveryWishlistItem(String key) =>
      _delete(_endpointWithQuery('/music-discovery/wishlist', {'key': key}));

  Future<StreamTicketResponse> getStreamTicket(
    String songId, {
    String? quality,
  }) async =>
      StreamTicketResponse.fromJson(await _post(
        '/stream-ticket',
        StreamTicketRequest(songId: songId, quality: quality).toJson(),
      ));

  Future<void> warmStreams(List<String> songIds, {String? quality}) async {
    if (songIds.isEmpty) return;
    await _post('/stream-warmup', {
      'songIds': songIds.take(3).toList(),
      if (quality != null) 'quality': quality,
    });
  }

  Future<DownloadTicketResponse> getDownloadTicket(
    String songId, {
    String? quality,
    String? format,
  }) async =>
      DownloadTicketResponse.fromJson(await _post(
        '/download-ticket',
        DownloadTicketRequest(songId: songId, quality: quality, format: format)
            .toJson(),
      ));

  String getStreamUrlWithQuality(String songId, StreamingQuality quality) =>
      _mediaUrl('/stream/$songId', {
        if (quality != StreamingQuality.high) 'quality': quality.toApiParam(),
      });

  String getStreamUrlWithToken(
    String songId,
    String streamToken, {
    StreamingQuality? quality,
  }) =>
      _mediaUrl('/stream/$songId', {
        'streamToken': streamToken,
        if (quality != null && quality != StreamingQuality.high)
          'quality': quality.toApiParam(),
      });

  String getDownloadUrl(String songId) => '$baseUrl/download/$songId';

  String getDownloadUrlWithQuality(
    String songId,
    StreamingQuality quality, {
    String? format,
  }) =>
      _mediaUrl('/download/$songId', {
        if (quality != StreamingQuality.high || format != null)
          'quality': quality.toApiParam(),
        if (format != null) 'format': format,
      });

  String getDownloadUrlWithToken(
    String songId,
    String streamToken, {
    StreamingQuality? quality,
  }) =>
      _mediaUrl('/download/$songId', {
        'streamToken': streamToken,
        if (quality != null && quality != StreamingQuality.high)
          'quality': quality.toApiParam(),
      });

  String getDownloadUrlWithDownloadToken(
    String songId,
    String downloadToken, {
    StreamingQuality? quality,
    String? format,
  }) =>
      _mediaUrl('/download/$songId', {
        'downloadToken': downloadToken,
        if (quality != null &&
            (quality != StreamingQuality.high || format != null))
          'quality': quality.toApiParam(),
        if (format != null) 'format': format,
      });

  String _mediaUrl(String path, Map<String, String> params) =>
      Uri.parse('$baseUrl$path')
          .replace(queryParameters: params.isEmpty ? null : params)
          .toString();

  Future<List<T>> _getModelList<T>(
    String endpoint,
    String key,
    T Function(Map<String, dynamic>) fromJson,
  ) async =>
      ((await _get(endpoint))[key] as List<dynamic>? ?? const [])
          .map((e) => fromJson(e as Map<String, dynamic>))
          .toList();

  Future<T?> _getOrNullOn404<T>(
    String endpoint,
    T Function(Map<String, dynamic>) fromJson,
  ) async {
    try {
      return fromJson(await _get(endpoint));
    } catch (e) {
      if (e.toString().contains('404')) return null;
      rethrow;
    }
  }

  List<Map<String, dynamic>> _mapList(dynamic value) =>
      (value as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList(growable: false);

  Future<int?> _putVersionedImage(
    String endpoint, {
    required Uint8List bytes,
    required String contentType,
  }) async {
    final json = await _putBytesJson(
      endpoint,
      bytes: bytes,
      contentType: contentType,
    );
    final image = json['image'];
    return image is Map ? (image['updatedAt'] as num?)?.toInt() : null;
  }

  Future<Map<String, dynamic>> _putBytesJson(
    String endpoint, {
    required Uint8List bytes,
    required String contentType,
    String? tokenOverride,
  }) =>
      _jsonRequest(
        endpoint,
        (uri, headers) => _client.put(uri, headers: headers, body: bytes),
        tokenOverride: tokenOverride,
        contentType: contentType,
      );

  Future<Uint8List?> _getBytes(String endpoint, {String? tokenOverride}) =>
      _send(
        endpoint,
        (uri, headers) => _client.get(uri, headers: headers),
        (response) {
          if (response.statusCode == 404) return null;
          _checkStatus(response);
          return response.bodyBytes;
        },
        tokenOverride: tokenOverride,
      );

  Future<Map<String, dynamic>> _get(String endpoint, {String? tokenOverride}) =>
      _jsonRequest(
        endpoint,
        (uri, headers) => _client.get(uri, headers: headers),
        tokenOverride: tokenOverride,
      );

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> body, {
    String? tokenOverride,
  }) =>
      _jsonRequest(
        endpoint,
        (uri, headers) =>
            _client.post(uri, headers: headers, body: jsonEncode(body)),
        tokenOverride: tokenOverride,
        contentType: 'application/json',
      );

  Future<Map<String, dynamic>> _put(
    String endpoint,
    Map<String, dynamic> body,
  ) =>
      _jsonRequest(
        endpoint,
        (uri, headers) =>
            _client.put(uri, headers: headers, body: jsonEncode(body)),
        contentType: 'application/json',
      );

  Future<Map<String, dynamic>> _delete(String endpoint) => _jsonRequest(
        endpoint,
        (uri, headers) => _client.delete(uri, headers: headers),
      );

  Future<Map<String, dynamic>> _jsonRequest(
    String endpoint,
    Future<http.Response> Function(Uri uri, Map<String, String> headers) call, {
    String? tokenOverride,
    String? contentType,
  }) =>
      _send(
        endpoint,
        call,
        _decodeJsonResponse,
        tokenOverride: tokenOverride,
        contentType: contentType,
      );

  Future<T> _send<T>(
    String endpoint,
    Future<http.Response> Function(Uri uri, Map<String, String> headers) call,
    T Function(http.Response response) parse, {
    String? tokenOverride,
    String? contentType,
  }) async {
    try {
      final uri = _withDeviceParams(Uri.parse('$baseUrl$endpoint'));
      final token = tokenOverride ?? sessionToken;
      final headers = <String, String>{
        if (contentType != null) 'Content-Type': contentType,
        if (token != null) 'Authorization': 'Bearer $token',
      };
      return parse(await call(uri, headers).timeout(timeout));
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException(
        code: ApiErrorCodes.serverError,
        message: 'Network error: $e',
      );
    }
  }

  Uri _withDeviceParams(Uri uri) {
    if (deviceId == null || deviceId!.isEmpty) return uri;
    return uri.replace(queryParameters: {
      ...uri.queryParameters,
      'deviceId': deviceId!,
      if (deviceName != null && deviceName!.isNotEmpty)
        'deviceName': deviceName!,
    });
  }

  String _endpointWithQuery(String endpoint, Map<String, String?> params) {
    final filtered = {
      for (final e in params.entries)
        if (e.value != null) e.key: e.value!,
    };
    return filtered.isEmpty
        ? endpoint
        : '$endpoint?${Uri(queryParameters: filtered).query}';
  }

  Map<String, dynamic> _decodeJsonResponse(http.Response response) {
    _checkStatus(response, parseAvailability: true);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  void _checkStatus(http.Response response, {bool parseAvailability = false}) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;
    try {
      final errorJson =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (parseAvailability && errorJson.containsKey('musicAvailability')) {
        musicAvailability =
            MusicAvailability.fromJson(errorJson['musicAvailability']);
        onMusicAvailabilityChanged?.call(musicAvailability);
      }
      final error = ErrorResponse.fromJson(errorJson).error;
      if (response.statusCode == 401 &&
          (error.code == ApiErrorCodes.sessionExpired ||
              error.code == ApiErrorCodes.authRequired) &&
          sessionToken != null) {
        onSessionExpired?.call();
      }
      throw ApiException(
        code: error.code,
        message: error.message,
        details: error.details,
      );
    } catch (e) {
      if (e is ApiException) rethrow;
      throw ApiException(
        code: ApiErrorCodes.serverError,
        message: 'HTTP ${response.statusCode}: ${response.reasonPhrase}',
      );
    }
  }
}

class ApiException implements Exception {
  final String code;
  final String message;
  final Map<String, dynamic>? details;

  ApiException({required this.code, required this.message, this.details});

  @override
  String toString() => 'ApiException($code): $message';

  bool isCode(String errorCode) => code == errorCode;
}
