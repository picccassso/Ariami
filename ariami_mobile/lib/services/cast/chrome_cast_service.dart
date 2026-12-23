import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';

import '../../models/api_models.dart';
import '../../models/quality_settings.dart';
import '../../models/song.dart';
import '../api/api_client.dart';
import '../api/connection_service.dart';
import '../offline/offline_playback_service.dart';
import '../quality/network_monitor_service.dart';
import '../quality/quality_settings_service.dart';

class ChromeCastService extends ChangeNotifier {
  static final ChromeCastService _instance = ChromeCastService._internal();
  factory ChromeCastService() => _instance;
  ChromeCastService._internal();

  static const _defaultCastAppId = 'CC1AD845';
  static const _volumeEpsilon = 0.01;
  static const _pendingPlayingGrace = Duration(seconds: 4);

  final ValueNotifier<Duration> positionNotifier = ValueNotifier(Duration.zero);

  final ConnectionService _connectionService = ConnectionService();
  final QualitySettingsService _qualityService = QualitySettingsService();
  final List<GoogleCastDevice> _devices = [];

  StreamSubscription<List<GoogleCastDevice>>? _devicesSub;
  StreamSubscription<dynamic>? _sessionSub;
  StreamSubscription<dynamic>? _mediaStatusSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<OfflineMode>? _offlineSub;
  StreamSubscription<NetworkType>? _networkSub;

  bool _isInitialized = false;
  bool _isDiscoveryActive = false;
  String? _connectedDeviceName;
  String? _lastCastedSongId;
  bool? _lastSentPlaying;
  bool _isSyncing = false;
  bool _forceLocalPlayback = false;
  bool _attachedToExistingPlayback = false;
  Duration _lastKnownRemotePosition = Duration.zero;
  DateTime? _lastRemotePositionUpdatedAt;
  CastMediaPlayerState? _lastRemotePlayerState;
  CastSyncPayload? _lastSyncPayload;

  Duration? _pendingTargetPosition;
  DateTime? _pendingTargetSetAt;
  bool? _pendingPlayingState;
  DateTime? _pendingPlayingSetAt;
  bool _isConnectingHandoff = false;
  double? _requestedVolume;
  double? _reportedVolumeAtRequest;

  CastSyncPayload? get lastSyncPayload => _lastSyncPayload;
  bool get isSupportedPlatform =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  bool get isInitialized => _isInitialized;
  bool get isDiscoveryActive => _isDiscoveryActive;
  List<GoogleCastDevice> get devices => List.unmodifiable(_devices);
  String? get connectedDeviceName => _connectedDeviceName;
  String? get castedSongId => _lastCastedSongId;
  bool get attachedToExistingPlayback => _attachedToExistingPlayback;

  GoogleCastConnectState get connectionState =>
      GoogleCastSessionManager.instance.connectionState;
  bool get hasActiveSession =>
      connectionState == GoogleCastConnectState.connected;
  bool get isConnected => hasActiveSession && !_forceLocalPlayback;
  bool get isConnecting => connectionState == GoogleCastConnectState.connecting;
  bool get isBlockedByOffline =>
      OfflinePlaybackService().isOfflineModeEnabled ||
      NetworkMonitorService().isOffline;

  bool canInteractWithCastButton({
    required bool isConnected,
    required bool isBusy,
  }) =>
      isSupportedPlatform && !isBusy && (!isBlockedByOffline || isConnected);

  double get deviceVolume {
    final reported =
        GoogleCastSessionManager.instance.currentSession?.currentDeviceVolume ??
            0.0;
    final requested = _requestedVolume;
    if (requested == null) return reported;

    final confirmed = (reported - requested).abs() < _volumeEpsilon;
    final changedElsewhere =
        (reported - (_reportedVolumeAtRequest ?? reported)).abs() >=
            _volumeEpsilon;
    if (confirmed || changedElsewhere) {
      _requestedVolume = null;
      _reportedVolumeAtRequest = null;
      return reported;
    }
    return requested;
  }

  GoggleCastMediaStatus? get mediaStatus =>
      GoogleCastRemoteMediaClient.instance.mediaStatus;
  Duration get rawRemotePosition =>
      GoogleCastRemoteMediaClient.instance.playerPosition;
  Duration get remotePosition => _estimateRemotePosition();
  Duration? get remoteDuration => mediaStatus?.mediaInformation?.duration;
  bool get isRemotePlaying {
    final reported = _isAdvancingState(mediaStatus?.playerState);
    final pending = _pendingPlayingState;
    final setAt = _pendingPlayingSetAt;
    if (pending != null && setAt != null) {
      if (DateTime.now().difference(setAt) < _pendingPlayingGrace) {
        return pending;
      }
      _pendingPlayingState = null;
      _pendingPlayingSetAt = null;
    }
    return reported;
  }
  bool get isRemoteBuffering =>
      mediaStatus?.playerState == CastMediaPlayerState.buffering ||
      mediaStatus?.playerState == CastMediaPlayerState.loading;

  void _ensureOfflineListeners() {
    _offlineSub ??= OfflinePlaybackService()
        .offlineModeStream
        .listen((_) => notifyListeners());
    unawaited(NetworkMonitorService().initialize());
    _networkSub ??= NetworkMonitorService()
        .networkTypeStream
        .listen((_) => notifyListeners());
  }

  Future<void> initialize() async {
    _ensureOfflineListeners();
    if (_isInitialized || !isSupportedPlatform) return;

    try {
      final GoogleCastOptions options = Platform.isIOS
          ? IOSGoogleCastOptions(
              GoogleCastDiscoveryCriteriaInitialize.initWithApplicationID(
                _defaultCastAppId,
              ),
              physicalVolumeButtonsWillControlDeviceVolume: true,
              stopCastingOnAppTerminated: true,
            )
          : GoogleCastOptionsAndroid(
              appId: _defaultCastAppId,
              stopCastingOnAppTerminated: true,
            );
      await GoogleCastContext.instance.setSharedInstanceWithOptions(options);

      _devicesSub ??=
          GoogleCastDiscoveryManager.instance.devicesStream.listen((devices) {
        _devices
          ..clear()
          ..addAll(devices);
        notifyListeners();
      });
      _sessionSub ??= GoogleCastSessionManager.instance.currentSessionStream
          .listen((_) => _handleSessionUpdate());
      _mediaStatusSub ??= GoogleCastRemoteMediaClient.instance.mediaStatusStream
          .listen((_) => _handleMediaStatusChanged());
      _positionSub ??= GoogleCastRemoteMediaClient.instance.playerPositionStream
          .listen((pos) {
        if (isConnected && applyRemotePositionUpdate(pos)) {
          positionNotifier.value = remotePosition;
        }
      });

      _isInitialized = true;
      _handleSessionUpdate();
    } catch (e) {
      debugPrint('[ChromeCastService] Failed to initialize: $e');
    }
  }

  Future<void> startDiscovery() async {
    if (!isSupportedPlatform) return;
    await initialize();
    if (_isDiscoveryActive) return;
    await GoogleCastDiscoveryManager.instance.startDiscovery();
    _isDiscoveryActive = true;
    notifyListeners();
  }

  Future<void> stopDiscovery() async {
    if (!isSupportedPlatform || !_isDiscoveryActive) return;
    await GoogleCastDiscoveryManager.instance.stopDiscovery();
    _isDiscoveryActive = false;
    notifyListeners();
  }

  Future<void> connectToDevice(
    GoogleCastDevice device, {
    Duration? initialPosition,
  }) async {
    if (!isSupportedPlatform) return;
    await initialize();
    _forceLocalPlayback = false;
    _attachedToExistingPlayback = false;
    _isConnectingHandoff = initialPosition != null;
    if (initialPosition != null) {
      _setPendingTargetPosition(initialPosition);
    } else {
      _clearPendingTargetPosition();
    }

    try {
      final started =
          await GoogleCastSessionManager.instance.startSessionWithDevice(device);
      if (!started) throw StateError('Failed to start Chromecast session.');

      if (!isConnected) {
        await GoogleCastSessionManager.instance.currentSessionStream
            .firstWhere(
              (s) => s?.connectionState == GoogleCastConnectState.connected,
            )
            .timeout(
              const Duration(seconds: 10),
              onTimeout: () =>
                  throw TimeoutException('Chromecast connection timed out.'),
            );
      }

      _connectedDeviceName = device.friendlyName;
      notifyListeners();
    } catch (_) {
      _isConnectingHandoff = false;
      if (!hasActiveSession) {
        _clearPendingTargetPosition();
        _lastKnownRemotePosition = Duration.zero;
        _lastRemotePositionUpdatedAt = null;
      }
      rethrow;
    } finally {
      _isConnectingHandoff = false;
    }
  }

  GoogleCastDevice? findDeviceByName(String normalizedName) {
    for (final d in _devices) {
      if (d.friendlyName.trim().toLowerCase() == normalizedName) return d;
    }
    return null;
  }

  Future<GoogleCastDevice?> findOrWaitForDevice(
    String normalizedName, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final immediate = findDeviceByName(normalizedName);
    if (immediate != null) return immediate;

    final wasDiscovering = _isDiscoveryActive;
    if (!wasDiscovering) await startDiscovery();
    final afterStart = findDeviceByName(normalizedName);
    if (afterStart != null) {
      if (!wasDiscovering) unawaited(stopDiscovery());
      return afterStart;
    }

    final completer = Completer<GoogleCastDevice?>();
    void onUpdate() {
      final found = findDeviceByName(normalizedName);
      if (found != null && !completer.isCompleted) completer.complete(found);
    }

    addListener(onUpdate);
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) completer.complete(null);
    });
    try {
      return await completer.future;
    } finally {
      timer.cancel();
      removeListener(onUpdate);
      if (!wasDiscovering) unawaited(stopDiscovery());
    }
  }

  Future<void> attachToExistingPlayback(
    GoogleCastDevice device, {
    String? songId,
    Duration? initialPosition,
  }) async {
    try {
      await connectToDevice(device);
      final status = mediaStatus ??
          (await GoogleCastRemoteMediaClient.instance.mediaStatusStream
              .firstWhere((v) => v != null)
              .timeout(const Duration(seconds: 6)))!;
      if (status.playerState == CastMediaPlayerState.idle) {
        throw StateError('The Cast receiver has no active media to hand off.');
      }
      _attachedToExistingPlayback = true;
      _lastCastedSongId = songId;
      _lastSentPlaying = _isAdvancingState(status.playerState);
      if (initialPosition != null &&
          initialPosition > Duration.zero &&
          rawRemotePosition == Duration.zero) {
        _recordRemotePosition(initialPosition);
      }
      _handleMediaStatusChanged();
      notifyListeners();
    } catch (_) {
      await disconnect(stopCasting: false);
      rethrow;
    }
  }

  Future<void> disconnect({bool stopCasting = true}) async {
    if (!isSupportedPlatform || !hasActiveSession) return;
    logDebugSnapshot('before-disconnect');
    if (stopCasting) {
      await GoogleCastSessionManager.instance.endSessionAndStopCasting();
    } else {
      await GoogleCastSessionManager.instance.endSession();
    }
    _clearSessionMetadata();
    _clearPendingTargetPosition();
    notifyListeners();
  }

  void _setPendingPlaying(bool playing) {
    _pendingPlayingState = playing;
    _pendingPlayingSetAt = DateTime.now();
  }

  void _clearPendingPlaying() {
    _pendingPlayingState = null;
    _pendingPlayingSetAt = null;
  }

  Future<void> play() async {
    if (!isConnected) return;
    _setPendingPlaying(true);
    _lastRemotePlayerState = CastMediaPlayerState.playing;
    _lastRemotePositionUpdatedAt = DateTime.now();
    notifyListeners();
    try {
      await GoogleCastRemoteMediaClient.instance.play();
    } catch (_) {
      _clearPendingPlaying();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> pause() async {
    if (!isConnected) return;
    final frozen = _estimateRemotePosition();
    _setPendingPlaying(false);
    _recordRemotePosition(frozen);
    _lastRemotePlayerState = CastMediaPlayerState.paused;
    positionNotifier.value = frozen;
    notifyListeners();
    try {
      await GoogleCastRemoteMediaClient.instance.pause();
    } catch (_) {
      _clearPendingPlaying();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> stopForAppTermination({String reason = 'app-termination'}) async {
    if (!hasActiveSession &&
        GoogleCastSessionManager.instance.currentSession == null) {
      return;
    }

    _recordRemotePosition(_estimateRemotePosition());
    _lastSentPlaying = false;

    final state = mediaStatus?.playerState;
    if (state == CastMediaPlayerState.paused ||
        state == CastMediaPlayerState.idle) {
      _lastRemotePlayerState = state;
    } else {
      await _runWithTimeout(
        () async {
          await GoogleCastRemoteMediaClient.instance.stop();
          _lastRemotePlayerState = CastMediaPlayerState.idle;
        },
        const Duration(milliseconds: 750),
        '$reason/stop',
      );
    }

    await _runWithTimeout(
      GoogleCastSessionManager.instance.endSessionAndStopCasting,
      const Duration(milliseconds: 900),
      '$reason/end-session',
    );

    _clearSessionMetadata(resetForceLocal: true);
    _clearPendingTargetPosition();
    notifyListeners();
  }

  Future<void> seek(Duration position, {required bool playAfterSeek}) async {
    if (!isConnected) return;
    _setPendingTargetPosition(position);
    _setPendingPlaying(playAfterSeek);
    positionNotifier.value = position;
    await GoogleCastRemoteMediaClient.instance.seek(
      GoogleCastMediaSeekOption(
        position: position,
        resumeState: playAfterSeek
            ? GoogleCastMediaResumeState.play
            : GoogleCastMediaResumeState.pause,
      ),
    );
    _setPendingTargetPosition(position);
    _lastRemotePlayerState = playAfterSeek
        ? CastMediaPlayerState.playing
        : CastMediaPlayerState.paused;
  }

  void setDeviceVolume(double value) {
    if (!hasActiveSession) return;
    final target = value.clamp(0.0, 1.0).toDouble();
    _reportedVolumeAtRequest =
        GoogleCastSessionManager.instance.currentSession?.currentDeviceVolume;
    _requestedVolume = target;
    GoogleCastSessionManager.instance.setDeviceVolume(target);
  }

  Future<bool> syncFromPlayback({
    required Song? song,
    required Duration position,
    required bool isPlaying,
    bool force = false,
  }) async {
    if (!isConnected || song == null || _isSyncing) return false;

    if (!force && _lastCastedSongId == song.id) {
      if (_lastSentPlaying == isPlaying) return false;
      if (isPlaying) {
        await GoogleCastRemoteMediaClient.instance.play();
      } else {
        await GoogleCastRemoteMediaClient.instance.pause();
      }
      _lastSentPlaying = isPlaying;
      return true;
    }

    _isSyncing = true;
    _setOrClearTarget(position);
    try {
      final apiClient = _connectionService.apiClient;
      if (apiClient == null) return false;

      final quality = _qualityService.getCurrentStreamingQuality();
      final streamUrl = await _getStreamUrlWithRetry(
        apiClient: apiClient,
        song: song,
        quality: quality,
      );
      if (streamUrl == null) return false;

      final artworkUri = _buildArtworkUri(song, streamUrl);
      await GoogleCastRemoteMediaClient.instance.loadMedia(
        GoogleCastMediaInformation(
          contentId: streamUrl,
          contentUrl: Uri.parse(streamUrl),
          streamType: CastMediaStreamType.buffered,
          contentType: _resolveContentType(song, quality),
          duration: song.duration,
          metadata: GoogleCastMusicMediaMetadata(
            title: song.title,
            artist: song.artist,
            albumName: song.album,
            albumArtist: song.albumArtist,
            trackNumber: song.trackNumber,
            discNumber: song.discNumber,
            images: artworkUri != null ? [GoogleCastImage(url: artworkUri)] : null,
          ),
        ),
        autoPlay: isPlaying,
        playPosition: position,
      );

      _setOrClearTarget(position);
      _setPendingPlaying(isPlaying);
      _lastRemotePlayerState = isPlaying
          ? CastMediaPlayerState.playing
          : CastMediaPlayerState.paused;
      _lastCastedSongId = song.id;
      _lastSentPlaying = isPlaying;
      _lastSyncPayload = CastSyncPayload(
        streamUrl: streamUrl,
        artworkUri: artworkUri,
        position: position,
      );
      positionNotifier.value = position;
      return true;
    } finally {
      _isSyncing = false;
    }
  }

  void _setOrClearTarget(Duration position) {
    if (position > Duration.zero) {
      _setPendingTargetPosition(position);
    } else {
      _clearPendingTargetPosition();
      _recordRemotePosition(Duration.zero);
    }
  }

  Uri? _buildArtworkUri(Song song, String streamUrl) {
    try {
      final apiClient = _connectionService.apiClient;
      final String base;
      if (apiClient != null) {
        base = apiClient.baseUrl;
      } else {
        final uri = Uri.parse(streamUrl);
        if (uri.scheme != 'http' && uri.scheme != 'https') return null;
        base = '${uri.scheme}://${uri.host}:${uri.port}/api';
      }
      var artworkUri = Uri.parse(
        song.albumId != null
            ? '$base/artwork/${song.albumId}'
            : '$base/song-artwork/${song.id}',
      );
      final token = Uri.parse(streamUrl).queryParameters['streamToken'];
      if (token != null && token.isNotEmpty) {
        artworkUri = artworkUri.replace(queryParameters: {'streamToken': token});
      }
      return artworkUri;
    } catch (e) {
      debugPrint('[ChromeCastService] Error building artwork URI: $e');
      return null;
    }
  }

  Future<String?> _getStreamUrlWithRetry({
    required ApiClient apiClient,
    required Song song,
    required StreamingQuality quality,
  }) async {
    if (!_connectionService.isAuthenticated) {
      return apiClient.getStreamUrlWithQuality(song.id, quality);
    }
    final qualityParam =
        quality == StreamingQuality.high ? null : quality.toApiParam();
    Future<String> fetchUrl() async {
      final ticket =
          await apiClient.getStreamTicket(song.id, quality: qualityParam);
      return apiClient.getStreamUrlWithToken(
        song.id,
        ticket.streamToken,
        quality: quality,
      );
    }

    try {
      return await fetchUrl();
    } on ApiException catch (e) {
      if (!e.isCode(ApiErrorCodes.streamTokenExpired)) rethrow;
      return fetchUrl();
    }
  }

  String _resolveContentType(Song song, StreamingQuality quality) {
    if (quality != StreamingQuality.high) return 'audio/aac';
    final path = song.filePath.toLowerCase();
    if (path.endsWith('.flac')) return 'audio/flac';
    if (path.endsWith('.m4a') || path.endsWith('.mp4')) return 'audio/mp4';
    if (path.endsWith('.aac')) return 'audio/aac';
    if (path.endsWith('.ogg') || path.endsWith('.opus')) return 'audio/ogg';
    if (path.endsWith('.wav')) return 'audio/wav';
    return 'audio/mpeg';
  }

  void _clearSessionMetadata({bool resetForceLocal = false}) {
    _connectedDeviceName = null;
    _lastCastedSongId = null;
    _lastSentPlaying = null;
    _lastSyncPayload = null;
    _attachedToExistingPlayback = false;
    _clearPendingPlaying();
    if (resetForceLocal) _forceLocalPlayback = false;
  }

  void _handleSessionUpdate() {
    if (!hasActiveSession) {
      _clearSessionMetadata(resetForceLocal: true);
      _lastRemotePlayerState = null;
      _requestedVolume = null;
      _reportedVolumeAtRequest = null;
      if (!_isConnectingHandoff && !isConnecting) {
        _clearPendingTargetPosition();
        _lastKnownRemotePosition = Duration.zero;
        _lastRemotePositionUpdatedAt = null;
      }
    }
    notifyListeners();
  }

  void detachForLocalPlaybackHandoff({
    required Duration capturedPosition,
    required bool wasPlaying,
  }) {
    if (!hasActiveSession) return;
    _clearPendingTargetPosition();
    _recordRemotePosition(capturedPosition);
    _lastRemotePlayerState =
        wasPlaying ? CastMediaPlayerState.playing : CastMediaPlayerState.paused;
    _forceLocalPlayback = true;
    notifyListeners();
    unawaited(() async {
      if (wasPlaying) {
        await _runWithTimeout(
          () async {
            await GoogleCastRemoteMediaClient.instance.pause();
            _recordRemotePosition(capturedPosition);
            _lastRemotePlayerState = CastMediaPlayerState.paused;
          },
          const Duration(milliseconds: 750),
          'local-handoff/pause',
        );
      }
      await _runWithTimeout(
        disconnect,
        const Duration(seconds: 5),
        'background-disconnect',
      );
    }());
  }

  Future<void> _runWithTimeout(
    Future<void> Function() action,
    Duration timeout,
    String tag,
  ) async {
    try {
      await action().timeout(timeout);
    } on TimeoutException {
      debugPrint('[ChromeCastService][$tag] timed out, continuing');
    } catch (e) {
      debugPrint('[ChromeCastService][$tag] failed: $e');
    }
  }

  void _handleMediaStatusChanged() {
    final now = DateTime.now();
    final nextState = mediaStatus?.playerState;
    final wasAdvancing = _isAdvancingState(_lastRemotePlayerState);
    final isAdvancing = _isAdvancingState(nextState);

    if (_pendingTargetPosition != null &&
        _isLoadingOrIdleState(_lastRemotePlayerState) &&
        !_isLoadingOrIdleState(nextState)) {
      _lastRemotePositionUpdatedAt = now;
    } else if (wasAdvancing && !isAdvancing) {
      _recordRemotePosition(_estimateRemotePosition(now: now), at: now);
    } else if (!wasAdvancing && isAdvancing) {
      _lastRemotePositionUpdatedAt = now;
    }
    if (nextState == CastMediaPlayerState.playing ||
        nextState == CastMediaPlayerState.paused ||
        nextState == CastMediaPlayerState.idle) {
      if (_pendingPlayingState == null ||
          _isAdvancingState(nextState) == _pendingPlayingState ||
          nextState == CastMediaPlayerState.idle) {
        _clearPendingPlaying();
      }
    }
    _lastRemotePlayerState = nextState;
    positionNotifier.value = _estimateRemotePosition(now: now);
    notifyListeners();
  }

  bool _isAdvancingState(CastMediaPlayerState? state) =>
      state == CastMediaPlayerState.playing ||
      state == CastMediaPlayerState.buffering ||
      state == CastMediaPlayerState.loading;

  bool _isLoadingOrIdleState(CastMediaPlayerState? state) =>
      state == null ||
      state == CastMediaPlayerState.idle ||
      state == CastMediaPlayerState.loading ||
      state == CastMediaPlayerState.buffering;

  void _setPendingTargetPosition(Duration position, {DateTime? at}) {
    final clamped = position < Duration.zero ? Duration.zero : position;
    final now = at ?? DateTime.now();
    _pendingTargetPosition = clamped;
    _pendingTargetSetAt = now;
    _recordRemotePosition(clamped, at: now);
  }

  void _clearPendingTargetPosition() {
    _pendingTargetPosition = null;
    _pendingTargetSetAt = null;
  }

  @visibleForTesting
  void seedHandoffPositionForTest(
    Duration position, {
    DateTime? at,
    bool connecting = false,
  }) {
    _isConnectingHandoff = connecting;
    _setPendingTargetPosition(position, at: at);
  }

  @visibleForTesting
  void handleSessionUpdateForTest() => _handleSessionUpdate();

  @visibleForTesting
  void resetPositionStateForTest() {
    _isConnectingHandoff = false;
    _isSyncing = false;
    _forceLocalPlayback = false;
    _clearPendingTargetPosition();
    _clearPendingPlaying();
    _lastKnownRemotePosition = Duration.zero;
    _lastRemotePositionUpdatedAt = null;
    _lastRemotePlayerState = null;
  }

  @visibleForTesting
  bool applyRemotePositionUpdate(
    Duration pos, {
    CastMediaPlayerState? playerState,
    DateTime? now,
  }) {
    if (_isConnectingHandoff || _isSyncing || _forceLocalPlayback) return false;

    final currentTime = now ?? DateTime.now();
    final effectiveState = playerState ?? mediaStatus?.playerState;
    final target = _pendingTargetPosition;
    if (target != null) {
      final elapsed = currentTime.difference(_pendingTargetSetAt ?? currentTime);
      if (_isLoadingOrIdleState(effectiveState)) {
        if (elapsed < const Duration(seconds: 15)) return false;
      } else {
        const tolerance = Duration(seconds: 2);
        const forwardWindow = Duration(seconds: 5);
        final lower = target > tolerance ? target - tolerance : Duration.zero;
        final caughtUp = pos >= lower && pos <= target + forwardWindow;
        if (!caughtUp && elapsed < const Duration(seconds: 5)) return false;
      }
      _clearPendingTargetPosition();
    }
    _recordRemotePosition(pos, at: currentTime);
    return true;
  }

  void _recordRemotePosition(Duration position, {DateTime? at}) {
    _lastKnownRemotePosition =
        position < Duration.zero ? Duration.zero : position;
    _lastRemotePositionUpdatedAt = at ?? DateTime.now();
  }

  Duration _estimateRemotePosition({DateTime? now}) {
    if (_pendingTargetPosition != null &&
        (_isConnectingHandoff ||
            _isSyncing ||
            _isLoadingOrIdleState(mediaStatus?.playerState))) {
      return _pendingTargetPosition!;
    }

    var position = _lastKnownRemotePosition;
    final capturedAt = _lastRemotePositionUpdatedAt;
    if (_isAdvancingState(mediaStatus?.playerState) && capturedAt != null) {
      position += (now ?? DateTime.now()).difference(capturedAt);
    }
    final duration = remoteDuration;
    if (duration != null && duration > Duration.zero && position > duration) {
      return duration;
    }
    return position < Duration.zero ? Duration.zero : position;
  }

  void logDebugSnapshot(String label) {
    debugPrint(
      '[ChromeCastService][$label] connected=$isConnected '
      'state=${mediaStatus?.playerState} raw=${rawRemotePosition.inMilliseconds}ms '
      'estimated=${_estimateRemotePosition().inMilliseconds}ms '
      'duration=${remoteDuration?.inMilliseconds}ms songId=$_lastCastedSongId',
    );
  }
}

class CastSyncPayload {
  final String streamUrl;
  final Uri? artworkUri;
  final Duration position;

  const CastSyncPayload({
    required this.streamUrl,
    required this.artworkUri,
    required this.position,
  });
}
