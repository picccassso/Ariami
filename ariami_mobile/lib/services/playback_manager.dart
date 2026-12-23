import 'dart:async';
import 'dart:collection';

import 'package:ariami_core/models/connect_models.dart';
import 'package:ariami_core/services/connect/remote_playback.dart';
import 'package:ariami_core/utils/play_next_position.dart';
import 'package:ariami_core/utils/playback_operation_guard.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';
import 'package:flutter_volume_controller/flutter_volume_controller.dart';
import 'package:just_audio/just_audio.dart';

import '../main.dart' show audioHandler;
import '../models/api_models.dart';
import '../models/download_task.dart';
import '../models/playback_queue.dart';
import '../models/quality_settings.dart';
import '../models/repeat_mode.dart';
import '../models/song.dart';
import 'api/api_client.dart';
import 'api/connection_service.dart';
import 'audio/audio_handler.dart';
import 'audio/audio_player_service.dart';
import 'audio/gapless_playback_service.dart';
import 'audio/keep_queue_on_tap_service.dart';
import 'audio/play_buttons_follow_playback_service.dart';
import 'audio/playback_state_manager.dart';
import 'audio/shuffle_service.dart';
import 'audio/stack_play_next_service.dart';
import 'cache/cache_manager.dart';
import 'cast/cast_playback_watchdog.dart';
import 'cast/chrome_cast_service.dart';
import 'color_extraction_service.dart';
import 'download/download_manager.dart';
import 'library/album_metadata_resolver.dart';
import 'library/library_repository.dart';
import 'media/media_request_scheduler.dart';
import 'offline/offline_playback_service.dart';
import 'quality/quality_settings_service.dart';
import 'stats/streaming_stats_service.dart';

part 'playback_manager_queue_impl.dart';
part 'playback_manager_casting_impl.dart';
part 'playback_manager_connect_impl.dart';
part 'playback_manager_streaming_impl.dart';

class PlaybackManager extends ChangeNotifier {
  static const Set<String> connectSupportedCommands =
      AriamiConnectCommand.supportedWithoutVolume;
  static const _saveDebounceDuration = Duration(seconds: 30);
  static const _connectSuppression = Duration(milliseconds: 1500);
  static const _backgroundMirrorIdleTimeout = Duration(minutes: 5);

  static final PlaybackManager _instance = PlaybackManager._internal();
  factory PlaybackManager() => _instance;
  PlaybackManager._internal() {
    _castPlaybackWatchdog = CastPlaybackWatchdog(
      onFailure: () => unawaited(_recoverFromCastFailureImpl()),
    );
  }

  static String albumSource(String albumId) => 'album:$albumId';
  static String playlistSource(String playlistId) => 'playlist:$playlistId';
  static String artistSource(String name) => 'artist:$name';

  final AudioPlayerService _audioPlayer = AudioPlayerService();
  final GaplessPlaybackService _gaplessPlayback = GaplessPlaybackService();
  final ShuffleService<Song> _shuffleService = ShuffleService<Song>();
  final ConnectionService _connectionService = ConnectionService();
  final PlaybackStateManager _stateManager = PlaybackStateManager();
  final OfflinePlaybackService _offlineService = OfflinePlaybackService();
  final CacheManager _cacheManager = CacheManager();
  final DownloadManager _downloadManager = DownloadManager();
  final LibraryRepository _libraryRepository = LibraryRepository();
  final StreamingStatsService _statsService = StreamingStatsService();
  final QualitySettingsService _qualityService = QualitySettingsService();
  final ChromeCastService _castService = ChromeCastService();

  PlaybackQueue _queue = PlaybackQueue();
  PlaybackQueue? _connectQueueCacheOwner;
  int _connectQueueCacheRevision = -1;
  bool _connectQueueCacheShuffled = false;
  List<Map<String, dynamic>> _connectQueueJsonCache = const [];
  List<int> _connectBackingOrderCache = const [];
  final HashSet<Song> _oneShotQueuedSongs = HashSet<Song>.identity();
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  Song? _playNextTail;
  (int, String)? _connectPlayNextTail;
  bool _isShuffleEnabled = false;
  RepeatMode _repeatMode = RepeatMode.none;
  String? _sourceId;

  bool _pausedBySilence = false;
  Timer? _saveTimer;
  bool _saveInFlight = false;
  bool _savePending = false;
  Duration? _restoredPosition;
  Duration? _pendingUiPosition;
  bool _isInitialized = false;
  int _restoreGeneration = 0;

  bool _isCastTransitionInProgress = false;
  bool _isHandoffPausing = false;
  bool _lastCastConnected = false;
  String? _lastCastDeviceName;
  bool _lastCastPlaying = false;
  bool _lastCastBuffering = false;
  double _lastCastVolume = -1;
  Duration _lastCastPosition = Duration.zero;
  CastMediaPlayerState? _lastObservedCastPlayerState;
  bool _isHandlingCastCompletion = false;
  late final CastPlaybackWatchdog _castPlaybackWatchdog;
  bool _isHandlingCastFailure = false;
  bool _castFailureRecoveryPending = false;
  int _castFailureSkipStreak = 0;
  Timer? _castStatsForwardTimer;

  String? _lastWarmupKey;
  int _gaplessRefreshGeneration = 0;
  bool _isHandlingGaplessTransition = false;
  String? _deferredGaplessSongId;

  final _localPlaybackGuard = PlaybackOperationGuard();
  int _playCurrentSongGeneration = 0;
  int _unplayableSkipStreak = 0;
  final _unplayableSongController = StreamController<Song>.broadcast();
  final _queueReplacedController =
      StreamController<Future<void> Function()>.broadcast();

  Song? _resumeSong;
  Duration _resumeSongPosition = Duration.zero;

  AriamiRemotePlayback? _connectRemote;
  List<Song> _connectRemoteSongs = const [];
  PlaybackQueue? _connectRemoteQueue;
  void Function(String command, [Map<String, dynamic>? arguments])?
      _sendConnectCommand;
  Timer? _connectTicker;
  bool _connectSupportsVolume = false;
  Timer? _connectVolumeTimer;
  double? _pendingConnectVolume;
  String? _pendingVolumeOutputId;
  Timer? _connectSuppressionTimer;
  DateTime? _connectSuppressedAt;
  String? _connectSuppressedDeviceId;
  String? _connectMirrorSongId;
  Uri? _connectMirrorArtwork;
  bool _isAppInForeground = true;
  bool _connectMirrorSuspendedForBackground = false;
  Timer? _backgroundMirrorIdleTimer;

  final ValueNotifier<Duration> positionNotifier = ValueNotifier(Duration.zero);

  Stream<Song> get unplayableSongStream => _unplayableSongController.stream;
  Stream<Future<void> Function()> get queueReplacedStream =>
      _queueReplacedController.stream;

  Song? get currentSong {
    final remote = _connectRemote;
    if (remote == null) return _localCurrentSong;
    final i = remote.snapshot.currentIndex;
    return (i >= 0 && i < _connectRemoteSongs.length)
        ? _connectRemoteSongs[i]
        : null;
  }

  bool get isPlaying => _connectRemote?.snapshot.isPlaying ?? _localIsPlaying;
  bool get isPlayingHere =>
      _connectRemote == null &&
      !_castService.isConnected &&
      _audioPlayer.isPlaying;
  bool get isLoading => _connectRemote != null
      ? false
      : (_castService.isConnected
          ? _castService.isRemoteBuffering
          : _audioPlayer.isLoading);
  Duration get position => _connectRemote != null
      ? Duration(milliseconds: _connectRemote!.positionMs)
      : _localPosition;
  Duration? get duration {
    final remote = _connectRemote;
    if (remote == null) return _localDuration;
    return remote.snapshot.durationMs > 0
        ? Duration(milliseconds: remote.snapshot.durationMs)
        : currentSong?.duration;
  }

  bool get isShuffleEnabled =>
      _connectRemote?.snapshot.shuffle ?? _isShuffleEnabled;
  RepeatMode get repeatMode => _connectRemote == null
      ? _repeatMode
      : _repeatModeFromConnect(_connectRemote!.snapshot.repeatMode);
  PlaybackQueue get queue => _connectRemoteQueue ?? _queue;

  bool get hasNext => _connectRemote != null
      ? _connectRemote!.snapshot.repeatMode != 'off' ||
          _connectRemote!.snapshot.currentIndex <
              _connectRemote!.snapshot.queue.length - 1
      : _queue.hasNext ||
          (_queue.isNotEmpty && _repeatMode.allowsBoundaryRestart);

  bool get hasPrevious =>
      _connectRemote != null ||
      _queue.hasPrevious ||
      (_queue.isNotEmpty && _repeatMode.allowsBoundaryRestart);

  bool get isCastTransitionInProgress => _isCastTransitionInProgress;
  bool get isCastActive => _castService.isConnected;
  bool get isHandoffPausing => _isHandoffPausing;
  void Function()? onLocalTakeoverIntent;
  Song? get localCurrentSong => _localCurrentSong;
  bool get localIsPlaying => _localIsPlaying;
  bool get isLocalPlaybackAllowed => !_localPlaybackGuard.isSuspended;
  String? get sourceId =>
      _connectRemote != null ? _connectRemote!.snapshot.sourceId : _sourceId;
  String? get localSourceId => _sourceId;
  bool get isConnectRemoteActive => _connectRemote != null;
  String? get connectRemoteDeviceName => _connectRemote?.deviceName;

  Song? get _localCurrentSong => _queue.currentSong;
  bool get _localIsPlaying => _castService.isConnected
      ? _castService.isRemotePlaying
      : _audioPlayer.isPlaying;
  Duration get _localPosition => _castService.isConnected
      ? _castService.remotePosition
      : (_pendingUiPosition ?? _audioPlayer.position);
  Duration? get _localDuration => _castService.isConnected
      ? (_castService.remoteDuration ?? _queue.currentSong?.duration)
      : (_audioPlayer.duration ?? _queue.currentSong?.duration);

  String? get volumeOutputId {
    final remote = _connectRemote;
    if (remote != null) {
      final supportsRemoteOutput = remote.deviceType == 'desktop' ||
          remote.snapshot.castDeviceName != null;
      if (!supportsRemoteOutput ||
          !_connectSupportsVolume ||
          _sendConnectCommand == null) {
        return null;
      }
      return 'connect:${remote.deviceId}:${remote.snapshot.castDeviceName ?? ''}';
    }
    if (!_castService.isConnected) return null;
    final session = GoogleCastSessionManager.instance.currentSession;
    return 'cast:${session?.device?.deviceID}:${session?.sessionID}';
  }

  bool get canControlOutputVolume => volumeOutputId != null;
  double get outputVolume =>
      _connectRemote?.snapshot.volume ??
      (_castService.isConnected ? _castService.deviceVolume : 1);
  String get outputVolumeLabel =>
      (_connectRemote?.snapshot.castDeviceName != null ||
              (_connectRemote == null && _castService.isConnected))
          ? 'Cast volume'
          : 'Desktop volume';

  void setOutputVolume(double value, {required String outputId}) {
    if (outputId != volumeOutputId || !value.isFinite) return;
    final volume = value.clamp(0.0, 1.0).toDouble();
    if (_connectRemote == null) {
      _castService.setDeviceVolume(volume);
      notifyListeners();
      return;
    }
    _pendingConnectVolume = volume;
    _pendingVolumeOutputId = outputId;
    _applyConnectOptimistic(volume: volume);
    _connectVolumeTimer ??=
        Timer(const Duration(milliseconds: 150), _flushConnectVolume);
  }

  void flushOutputVolume({required String outputId}) {
    if (outputId == volumeOutputId) _flushConnectVolume();
  }

  void _flushConnectVolume() {
    final volume = _pendingConnectVolume;
    final outputId = _pendingVolumeOutputId;
    _cancelConnectVolume();
    if (volume == null || outputId != volumeOutputId) return;
    _sendConnect(AriamiConnectCommand.setVolume, {'volume': volume});
  }

  void _cancelConnectVolume() {
    _connectVolumeTimer?.cancel();
    _connectVolumeTimer = null;
    _pendingConnectVolume = null;
    _pendingVolumeOutputId = null;
  }

  ({List<Map<String, dynamic>> queue, List<int> backingOrder})
      get _connectQueueData {
    if (!identical(_connectQueueCacheOwner, _queue) ||
        _connectQueueCacheRevision != _queue.revision ||
        _connectQueueCacheShuffled != _isShuffleEnabled) {
      final songs = _queue.songs;
      _connectQueueCacheOwner = _queue;
      _connectQueueCacheRevision = _queue.revision;
      _connectQueueCacheShuffled = _isShuffleEnabled;
      _connectQueueJsonCache = List<Map<String, dynamic>>.unmodifiable(
        [for (final s in songs) s.toJson()],
      );
      _connectBackingOrderCache = List<int>.unmodifiable(
        _shuffleService.backingOrderFor(songs),
      );
    }
    return (
      queue: _connectQueueJsonCache,
      backingOrder: _connectBackingOrderCache,
    );
  }

  AriamiPlaybackSnapshot get connectSnapshot {
    final data = _connectQueueData;
    return AriamiPlaybackSnapshot.fromValidatedQueue(
      queue: data.queue,
      backingOrder: data.backingOrder,
      currentIndex: _queue.isEmpty ? -1 : _queue.currentIndex,
      positionMs: _localPosition.inMilliseconds,
      durationMs:
          (_localDuration ?? _localCurrentSong?.duration ?? Duration.zero)
              .inMilliseconds,
      isPlaying: _localIsPlaying,
      sourceId: _sourceId,
      shuffle: _isShuffleEnabled,
      repeatMode: _repeatMode == RepeatMode.none ? 'off' : _repeatMode.name,
      volume: _castService.isConnected ? _castService.deviceVolume : 1,
      castDeviceName:
          _castService.isConnected ? _castService.connectedDeviceName : null,
    );
  }

  static RepeatMode _repeatModeFromConnect(String mode) => switch (mode) {
        'all' => RepeatMode.all,
        'one' => RepeatMode.one,
        _ => RepeatMode.none,
      };

  void _invalidateLocalPlayback({bool suspend = false}) {
    _localPlaybackGuard.invalidate(suspend: suspend);
    _playCurrentSongGeneration++;
    _gaplessRefreshGeneration++;
    _pausedBySilence = false;
  }

  void _notifyStateChanged() => notifyListeners();
  void _useRepeatAllForNewSongSelection() =>
      _repeatMode = _repeatMode.forNewSongSelection;

  void _enterCastNotificationMode(
    Song song,
    bool isPlaying, {
    Duration? position,
  }) {
    final payload = _castService.lastSyncPayload;
    audioHandler?.enterCastMode(
      song,
      payload?.streamUrl,
      payload?.artworkUri,
      position ?? payload?.position ?? _castService.remotePosition,
      isPlaying,
    );
  }

  void initialize() {
    if (_isInitialized) return;
    _isInitialized = true;
    _queue = PlaybackQueue();
    _oneShotQueuedSongs.clear();
    _isShuffleEnabled = false;
    _repeatMode = RepeatMode.none;
    _shuffleService.reset();
    _restoredPosition = null;
    _pendingUiPosition = null;

    _gaplessPlayback
      ..initialize()
      ..addListener(_onGaplessPreferenceChanged);
    PlayButtonsFollowPlaybackService().initialize();
    KeepQueueOnTapService().initialize();
    StackPlayNextService().initialize();
    _castService
      ..initialize()
      ..addListener(_onCastStateChanged);
    _castService.positionNotifier.addListener(_onCastPositionTick);

    _subscriptions.addAll([
      _qualityService.networkTypeStream.listen((_) {
        if (!_qualityService.allowsSpeculativeMediaDownloads) {
          _cacheManager.cancelPendingSongCaches();
        } else if (_deferredGaplessSongId == _queue.currentSong?.id) {
          unawaited(_refreshGaplessQueueImpl());
        }
      }),
      _audioPlayer.bufferedPositionStream.listen((buffered) {
        if (_deferredGaplessSongId != _queue.currentSong?.id) return;
        if (!hasSpeculativeGaplessHeadroom(
          position: _audioPlayer.position,
          bufferedPosition: buffered,
          duration: _audioPlayer.duration,
        )) {
          return;
        }
        _deferredGaplessSongId = null;
        unawaited(_refreshGaplessQueueImpl());
      }),
      _audioPlayer.positionStream.listen((pos) {
        if (_connectRemote != null || _localPlaybackGuard.isSuspended) return;
        if (_pendingUiPosition != null && pos >= _pendingUiPosition!) {
          _pendingUiPosition = null;
        }
        _statsService.updatePosition(pos);
        positionNotifier.value = pos;
      }),
      _audioPlayer.durationStream.listen((dur) {
        if (dur != null &&
            dur > Duration.zero &&
            _audioPlayer.loadedLocalSongId == _queue.currentSong?.id) {
          _updateCurrentSongDurationImpl(dur);
        }
        notifyListeners();
      }),
      _audioPlayer.playerStateStream.listen(_onPlayerState),
      if (audioHandler != null) ...[
        audioHandler!.onSkipNext.listen((_) {
          _extendBackgroundMirrorGrace();
          skipNext();
        }),
        audioHandler!.onSkipPrevious.listen((_) {
          _extendBackgroundMirrorGrace();
          skipPrevious();
        }),
        audioHandler!.onPlayPause.listen((_) {
          _extendBackgroundMirrorGrace();
          unawaited(togglePlayPause());
        }),
      ],
      _audioPlayer.seekStream.listen((pos) {
        _statsService.markPositionDiscontinuity();
        if (_connectRemote != null) {
          _extendBackgroundMirrorGrace();
          unawaited(seek(pos));
        }
      }),
      _audioPlayer.gaplessTransitionStream
          .listen((t) => unawaited(_handleGaplessTransitionImpl(t))),
      FlutterVolumeController.addListener(
        _onSystemVolumeChanged,
        category: AudioSessionCategory.playback,
      ),
    ]);

    _saveTimer = Timer.periodic(_saveDebounceDuration, (_) async {
      if (_connectRemote == null &&
          _localCurrentSong != null &&
          _localIsPlaying) {
        await _saveStateImpl();
      }
    });
    _restoreStateImpl();
  }

  void _onPlayerState(PlayerState state) {
    if (!_castService.isConnected) {
      _statsService.setPlaybackActive(
        state.playing &&
            !_localPlaybackGuard.isSuspended &&
            _connectRemote == null &&
            state.processingState == ProcessingState.ready,
      );
    }
    notifyListeners();

    final completion = _localPlaybackGuard.observePlayerState(
      playing: state.playing &&
          _connectRemote == null &&
          !_castService.isConnected &&
          _audioPlayer.loadedLocalSongId == _queue.currentSong?.id,
      ready: state.processingState == ProcessingState.ready,
      completed: state.processingState == ProcessingState.completed,
    );
    if (completion != null) {
      unawaited(() async {
        try {
          await _onSongCompletedImpl();
        } catch (e) {
          debugPrint('[PlaybackManager] Error in _onSongCompleted: $e');
        } finally {
          _localPlaybackGuard.finishCompletion(completion);
        }
      }());
    }
  }

  void _onGaplessPreferenceChanged() => unawaited(_refreshGaplessQueueImpl());

  void _onSystemVolumeChanged(double volume) {
    if (_castService.isConnected ||
        _connectRemote != null ||
        _localPlaybackGuard.isSuspended) {
      return;
    }
    final generation = _localPlaybackGuard.generation;
    if (volume <= 0.0001) {
      if (_audioPlayer.isPlaying && !_pausedBySilence) {
        _pausedBySilence = true;
        unawaited(() async {
          try {
            await _statsService.onSongStopped();
            if (!_localPlaybackGuard.isCurrent(generation)) return;
            await _audioPlayer.pauseLocal();
            await _saveStateImpl();
            notifyListeners();
          } catch (e) {
            debugPrint('[PlaybackManager] Error pausing for silence: $e');
          }
        }());
      }
    } else if (_pausedBySilence) {
      _pausedBySilence = false;
      if (currentSong != null && !_audioPlayer.isPlaying) {
        unawaited(() async {
          try {
            _statsService.onSongStarted(currentSong!, isResume: true);
            await _audioPlayer.resumeLocal();
            notifyListeners();
          } catch (e) {
            debugPrint('[PlaybackManager] Error resuming after silence: $e');
          }
        }());
      }
    }
  }

  void _onCastPositionTick() {
    if (!_castService.isConnected) return;
    final pos = _castService.positionNotifier.value;
    _lastCastConnected = true;
    _lastCastPosition = pos;
    _statsService.updatePosition(pos);
    positionNotifier.value = pos;
    audioHandler?.updateCastPlaybackState(
      position: pos,
      isPlaying: _castService.isRemotePlaying,
      duration: _castService.remoteDuration ?? currentSong?.duration,
      isBuffering: _castService.isRemoteBuffering,
    );
  }

  void _onCastStateChanged() {
    final status = _castService.mediaStatus;
    final nextState = status?.playerState;
    final idleReason = status?.idleReason;

    _castPlaybackWatchdog.update(
      isConnected: _castService.isConnected,
      songId: _castService.castedSongId ?? _queue.currentSong?.id,
      playerState: nextState,
      idleReason: idleReason,
    );
    if (nextState == CastMediaPlayerState.playing ||
        nextState == CastMediaPlayerState.paused) {
      _castFailureSkipStreak = 0;
      _castFailureRecoveryPending = false;
    }

    final wasAdvancing =
        _lastObservedCastPlayerState == CastMediaPlayerState.playing ||
            _lastObservedCastPlayerState == CastMediaPlayerState.buffering ||
            _lastObservedCastPlayerState == CastMediaPlayerState.loading;
    final completedRemotely = !_isCastTransitionInProgress &&
        wasAdvancing &&
        nextState == CastMediaPlayerState.idle &&
        idleReason == GoogleCastMediaIdleReason.finished;
    _lastObservedCastPlayerState = nextState;

    final wasConnected = _lastCastConnected;
    final connected = _castService.isConnected;
    final deviceName = _castService.connectedDeviceName;
    final remotePlaying = _castService.isRemotePlaying;
    final remoteBuffering = _castService.isRemoteBuffering;
    final volume = connected ? _castService.deviceVolume : -1.0;
    if (connected) {
      _lastCastPosition = _castService.remotePosition;
    }
    final structuralChanged = connected != wasConnected ||
        deviceName != _lastCastDeviceName ||
        remotePlaying != _lastCastPlaying ||
        remoteBuffering != _lastCastBuffering ||
        (volume - _lastCastVolume).abs() >= 0.005;
    _lastCastConnected = connected;
    _lastCastDeviceName = deviceName;
    _lastCastPlaying = remotePlaying;
    _lastCastBuffering = remoteBuffering;
    _lastCastVolume = volume;

    if (!connected) {
      if (wasConnected &&
          !_isHandoffPausing &&
          _connectRemote == null &&
          _queue.currentSong != null &&
          _lastCastPosition > Duration.zero) {
        _restoredPosition = _lastCastPosition;
        _pendingUiPosition = _lastCastPosition;
        positionNotifier.value = _lastCastPosition;
      }
      _lastCastPosition = Duration.zero;
      audioHandler?.exitCastMode();
      _lastObservedCastPlayerState = null;
      _castFailureRecoveryPending = false;
      _castStatsForwardTimer?.cancel();
      _castStatsForwardTimer = null;
      _statsService.setPlaybackActive(false);
      if (structuralChanged) notifyListeners();
      return;
    }

    final willAutoAdvance = completedRemotely &&
        (_repeatMode == RepeatMode.one ||
            _queue.hasNext ||
            (_repeatMode == RepeatMode.all && _queue.songs.isNotEmpty));

    _statsService.setPlaybackActive(remotePlaying && !remoteBuffering);
    positionNotifier.value = _castService.remotePosition;
    audioHandler?.updateCastPlaybackState(
      position: _castService.remotePosition,
      isPlaying: willAutoAdvance || remotePlaying,
      duration: _castService.remoteDuration ?? currentSong?.duration,
      isBuffering: willAutoAdvance || remoteBuffering,
    );

    if (remotePlaying) {
      _castStatsForwardTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (_castService.isConnected && _castService.isRemotePlaying) {
          final pos = _castService.remotePosition;
          _statsService.updatePosition(pos);
          positionNotifier.value = pos;
        }
      });
    } else {
      _castStatsForwardTimer?.cancel();
      _castStatsForwardTimer = null;
    }

    if (completedRemotely && !_isHandlingCastCompletion) {
      _isHandlingCastCompletion = true;
      unawaited(() async {
        try {
          await _onSongCompletedImpl();
        } catch (e) {
          debugPrint('[PlaybackManager] Error in remote _onSongCompleted: $e');
        } finally {
          _isHandlingCastCompletion = false;
        }
      }());
    }
    if (structuralChanged) notifyListeners();
  }

  void setConnectRemoteMirror(
    AriamiRemotePlayback? remote, {
    void Function(String command, [Map<String, dynamic>? arguments])?
        sendCommand,
    bool? supportsVolume,
  }) =>
      _setConnectRemoteMirrorImpl(
        remote,
        sendCommand: sendCommand,
        supportsVolume: supportsVolume,
      );

  Future<void> handleConnectCommand(
    String command,
    Map<String, dynamic> arguments,
  ) =>
      _handleConnectCommandImpl(command, arguments);

  Future<void> pauseLocal() => _pauseLocalImpl();

  Future<void> applyConnectSnapshot(AriamiPlaybackSnapshot snapshot) =>
      _applyConnectSnapshotImpl(snapshot);

  Future<void> onConnectTransferCommitted(AriamiPlaybackSnapshot snapshot) =>
      _onConnectTransferCommittedImpl(snapshot);

  Future<void> playNowKeepingQueue(Song song, {Duration? startPosition}) async {
    final hasQueue = _connectRemote != null
        ? _connectRemote!.snapshot.queue.isNotEmpty
        : _queue.currentSong != null;
    if (!hasQueue) {
      await playSong(song);
      if (startPosition != null && startPosition > Duration.zero) {
        await seek(startPosition);
      }
      return;
    }
    await _playNowKeepingQueueImpl(song, startPosition: startPosition);
  }

  Future<void> playSong(Song song) => _playSingle(song, forceRepeatAll: false);
  Future<void> playSingleRepeated(Song song) =>
      _playSingle(song, forceRepeatAll: true);

  Future<void> _playSingle(Song song, {required bool forceRepeatAll}) {
    if (_keepsQueueForTap([song], null)) return _playNowKeepingQueueImpl(song);
    _offerQueueReplacementUndo([song], null);
    if (_connectRemote != null) {
      _sendConnectPlayContext(
        [song],
        shuffle: false,
        forceRepeatAll: forceRepeatAll,
      );
      return Future.value();
    }
    _suppressConnectMirror();
    _sourceId = null;
    return _startNewLocalQueue(
      [song],
      forceRepeatAll: forceRepeatAll,
      reason: 'playSong',
    );
  }

  Future<void> playSongs(
    List<Song> songs, {
    int startIndex = 0,
    String? sourceId,
  }) {
    _offerQueueReplacementUndo(songs, sourceId);
    if (_connectRemote != null) {
      _sendConnectPlayContext(
        songs,
        currentIndex: startIndex,
        shuffle: false,
        sourceId: sourceId,
      );
      return Future.value();
    }
    _suppressConnectMirror();
    _sourceId = sourceId;
    return _startNewLocalQueue(
      songs,
      startIndex: startIndex,
      reason: 'playSongs',
    );
  }

  Future<void> playTappedSong(
    List<Song> songs, {
    required int index,
    String? sourceId,
  }) =>
      _keepsQueueForTap(songs, sourceId)
          ? _playNowKeepingQueueImpl(songs[index])
          : playSongs(songs, startIndex: index, sourceId: sourceId);

  Future<void> playShuffled(List<Song> songs, {String? sourceId}) {
    _offerQueueReplacementUndo(songs, sourceId);
    if (_connectRemote != null) {
      final order = List<int>.generate(songs.length, (i) => i)..shuffle();
      _sendConnectPlayContext(
        [for (final i in order) songs[i]],
        shuffle: true,
        backingOrder: connectBackingOrderFor(order, songs.length),
        sourceId: sourceId,
      );
      return Future.value();
    }
    _suppressConnectMirror();
    _sourceId = sourceId;
    return _startNewLocalQueue(songs, shuffled: true, reason: 'playShuffled');
  }

  int addToQueue(Song song) => addAllToQueue([song]);

  int addAllToQueue(List<Song> songs) {
    if (songs.isEmpty) return -1;
    return _connectRemote != null
        ? _appendConnectQueue(_connectRemote!, songs)
        : _addAllToQueueImpl(songs);
  }

  int playNext(Song song) => _connectRemote != null
      ? _playNextConnectQueue(_connectRemote!, song)
      : _playNextImpl(song);

  Future<void> togglePlayPause() async {
    if (_connectRemote case final remote?) {
      _sendConnect(AriamiConnectCommand.toggle);
      _applyConnectOptimistic(isPlaying: !remote.snapshot.isPlaying);
      return;
    }
    await _togglePlayPauseImpl();
  }

  Future<void> skipNext() async {
    if (_connectRemote != null) {
      _sendConnect(AriamiConnectCommand.next);
      return;
    }
    _invalidateLocalPlayback();
    await _skipNextImpl(completedNaturally: false);
  }

  Future<void> skipPrevious() async {
    if (_connectRemote != null) {
      _sendConnect(AriamiConnectCommand.previous);
      return;
    }
    _invalidateLocalPlayback();
    await _skipPreviousImpl();
  }

  Future<void> skipToQueueItem(int index) async {
    if (_connectRemote != null) {
      _sendConnect(AriamiConnectCommand.playQueueIndex, {'index': index});
      return;
    }
    _invalidateLocalPlayback();
    await _skipToQueueItemImpl(index);
  }

  Future<QueueItemRemoval?> removeQueueItem(int index) async =>
      _connectRemote != null
          ? _removeConnectQueueItem(_connectRemote!, index)
          : _removeQueueItemImpl(index);

  Future<void> undoRemoveQueueItem(QueueItemRemoval removal) async {
    if (removal.wasRemote) {
      _undoConnectQueueRemoval(removal);
      return;
    }
    if (_connectRemote != null) return;
    await _undoRemoveQueueItemImpl(removal);
  }

  Future<void> seek(Duration position) async {
    if (_connectRemote != null) {
      _sendConnect(
        AriamiConnectCommand.seek,
        {'positionMs': position.inMilliseconds},
      );
      _applyConnectOptimistic(positionMs: position.inMilliseconds);
      return;
    }
    await _seekImpl(position);
  }

  Future<void> startCastingToDevice(GoogleCastDevice device) =>
      _startCastingToDeviceImpl(device);
  Future<void> stopCastingAndResumeLocal() => _stopCastingAndResumeLocalImpl();

  void toggleShuffle() => _connectRemote != null
      ? _sendConnect(AriamiConnectCommand.toggleShuffle)
      : _toggleShuffleImpl();

  void reorderQueueFromDisplayOrder(int oldDisplayIndex, int newDisplayIndex) {
    if (_connectRemote case final remote?) {
      _reorderConnectQueueFromDisplayOrder(
        remote,
        oldDisplayIndex,
        newDisplayIndex,
      );
      return;
    }
    _reorderQueueFromDisplayOrderImpl(oldDisplayIndex, newDisplayIndex);
  }

  void toggleRepeat() => _connectRemote != null
      ? _sendConnect(AriamiConnectCommand.cycleRepeat)
      : _toggleRepeatImpl();

  Future<void> clearQueue() async => _connectRemote != null
      ? _clearConnectQueue(_connectRemote!)
      : _clearUpcomingImpl();

  Future<void> stopAndClearQueue() async {
    if (_connectRemote == null) await _clearQueueImpl();
  }

  void setAppInForeground(bool inForeground) {
    if (_isAppInForeground == inForeground) return;
    _isAppInForeground = inForeground;
    if (inForeground) {
      _backgroundMirrorIdleTimer?.cancel();
      _backgroundMirrorIdleTimer = null;
      final wasSuspended = _connectMirrorSuspendedForBackground;
      _connectMirrorSuspendedForBackground = false;
      _syncConnectTicker();
      if (_connectRemote != null) {
        positionNotifier.value = position;
        if (wasSuspended) _publishConnectMirrorToNotification();
      }
    } else {
      _syncConnectTicker();
      _scheduleBackgroundMirrorRelease();
    }
  }

  void _extendBackgroundMirrorGrace() {
    if (!_isAppInForeground && _connectRemote != null) {
      _connectMirrorSuspendedForBackground = false;
      _scheduleBackgroundMirrorRelease();
    }
  }

  void _scheduleBackgroundMirrorRelease() {
    _backgroundMirrorIdleTimer?.cancel();
    _backgroundMirrorIdleTimer = null;
    if (_isAppInForeground ||
        _connectRemote == null ||
        _connectMirrorSuspendedForBackground) {
      return;
    }
    _backgroundMirrorIdleTimer = Timer(_backgroundMirrorIdleTimeout, () {
      _backgroundMirrorIdleTimer = null;
      if (!_isAppInForeground && _connectRemote != null) {
        _connectMirrorSuspendedForBackground = true;
        audioHandler?.exitConnectMirror();
      }
    });
  }

  Future<void> saveStateImmediately() => _saveStateImpl();

  @override
  void dispose() {
    _isInitialized = false;
    _castService.removeListener(_onCastStateChanged);
    _castService.positionNotifier.removeListener(_onCastPositionTick);
    _castPlaybackWatchdog.dispose();
    _castStatsForwardTimer?.cancel();
    _connectTicker?.cancel();
    _backgroundMirrorIdleTimer?.cancel();
    _cancelConnectVolume();
    _connectSuppressionTimer?.cancel();
    _saveTimer?.cancel();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
    _gaplessPlayback.removeListener(_onGaplessPreferenceChanged);
    _unplayableSongController.close();
    _queueReplacedController.close();
    FlutterVolumeController.removeListener();
    super.dispose();
  }
}
