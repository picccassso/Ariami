import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../models/song.dart';
import '../cast/chrome_cast_service.dart';
import 'equalizer_service.dart';

class GaplessPlaybackItem {
  final Song song;
  final String streamUrl;
  final Uri? artworkUri;

  const GaplessPlaybackItem({
    required this.song,
    required this.streamUrl,
    this.artworkUri,
  });
}

class GaplessPlaybackTransition {
  final Song previousSong;
  final Song currentSong;

  const GaplessPlaybackTransition(this.previousSong, this.currentSong);
}

class AriamiAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  static const _systemActions = {
    MediaAction.seek,
    MediaAction.seekForward,
    MediaAction.seekBackward,
  };
  static const _compactActions = [0, 1, 2];
  static const _positionTolerance = Duration(milliseconds: 1500);

  final AudioPlayer _player;
  final ChromeCastService _castService = ChromeCastService();
  final _skipNextController = StreamController<void>.broadcast();
  final _skipPreviousController = StreamController<void>.broadcast();
  final _seekController = StreamController<Duration>.broadcast();
  final _playPauseController = StreamController<void>.broadcast();
  final _gaplessTransitionController =
      StreamController<GaplessPlaybackTransition>.broadcast();

  int _sourceGeneration = 0;
  Song? _currentSong;
  String? _loadedLocalSongId;
  List<GaplessPlaybackItem> _playlistItems = const [];
  int? _activePlaylistIndex;
  bool _isCastMode = false;
  bool _isConnectMirror = false;
  Song? _mirroredSong;

  static AudioPlayer _createPlayer() => AudioPlayer(
        useLazyPreparation: false,
        audioPipeline: AudioPipeline(
          androidAudioEffects: EqualizerService.isAndroidPlatform
              ? [EqualizerService().androidEqualizer]
              : const [],
          darwinAudioEffects: EqualizerService.isDarwinPlatform
              ? [EqualizerService().darwinEqualizer]
              : const [],
        ),
      );

  Stream<void> get onSkipNext => _skipNextController.stream;
  Stream<void> get onSkipPrevious => _skipPreviousController.stream;
  Stream<Duration> get onSeek => _seekController.stream;
  Stream<void> get onPlayPause => _playPauseController.stream;
  Stream<GaplessPlaybackTransition> get onGaplessTransition =>
      _gaplessTransitionController.stream;

  AriamiAudioHandler({AudioPlayer? player})
      : _player = player ?? _createPlayer() {
    _init();
  }

  void _init() {
    _player.playbackEventStream.listen(_broadcastState);
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        _broadcastState(_player.playbackEvent);
      }
    });
    _player.currentIndexStream.listen((currentIndex) {
      final previousIndex = _activePlaylistIndex;
      if (currentIndex == null ||
          previousIndex == null ||
          currentIndex == previousIndex) {
        return;
      }
      _activePlaylistIndex = currentIndex;
      if (previousIndex < 0 ||
          currentIndex < 0 ||
          previousIndex >= _playlistItems.length ||
          currentIndex >= _playlistItems.length) {
        return;
      }
      final previous = _playlistItems[previousIndex];
      final current = _playlistItems[currentIndex];
      _loadedLocalSongId = current.song.id;
      _activatePlaylistItem(current);
      _gaplessTransitionController.add(
        GaplessPlaybackTransition(previous.song, current.song),
      );
    });
    _player.playerStateStream.listen(
      (_) {},
      onError: (Object e, StackTrace _) =>
          debugPrint('[AriamiAudioHandler] Player error: $e'),
    );
  }

  MediaItem _songToMediaItem(
    Song song,
    String? streamUrl, {
    Uri? artworkUri,
    Duration? duration,
  }) =>
      MediaItem(
        id: song.id,
        title: song.title,
        artist: song.artist,
        album: song.album ?? 'Unknown Album',
        duration: duration ?? song.duration,
        artUri: artworkUri ??
            (streamUrl == null ? null : _getAlbumArtUri(song, streamUrl)),
        extras: {
          'filePath': song.filePath,
          if (streamUrl != null) 'streamUrl': streamUrl,
        },
      );

  Uri? _getAlbumArtUri(Song song, String streamUrl) {
    try {
      final uri = Uri.parse(streamUrl);
      if (uri.scheme != 'http' && uri.scheme != 'https') return null;
      final baseUrl = '${uri.scheme}://${uri.host}:${uri.port}';
      var artworkUri = Uri.parse(
        song.albumId != null
            ? '$baseUrl/api/artwork/${song.albumId}'
            : '$baseUrl/api/song-artwork/${song.id}',
      );
      final streamToken = uri.queryParameters['streamToken'];
      if (streamToken != null && streamToken.isNotEmpty) {
        artworkUri =
            artworkUri.replace(queryParameters: {'streamToken': streamToken});
      }
      return artworkUri;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearLocalSource() async {
    _sourceGeneration++;
    _loadedLocalSongId = null;
    _playlistItems = const [];
    _activePlaylistIndex = null;
    await _player.stop();
  }

  Future<void> pauseLocal() async {
    _sourceGeneration++;
    await _player.pause();
  }

  Future<void> playLocal() async => unawaited(_player.play());
  Future<void> seekLocal(Duration position) => _player.seek(position);

  Future<void> loadSong(
    Song song,
    String streamUrl, {
    Uri? artworkUri,
    GaplessPlaybackItem? upcoming,
    Duration initialPosition = Duration.zero,
  }) async {
    _sourceGeneration++;
    final current = GaplessPlaybackItem(
      song: song,
      streamUrl: streamUrl,
      artworkUri: artworkUri,
    );
    _playlistItems = [current, if (upcoming != null) upcoming];
    _activePlaylistIndex = 0;
    _loadedLocalSongId = song.id;
    _activatePlaylistItem(current);

    await _player.setAudioSources(
      [
        for (final item in _playlistItems)
          AudioSource.uri(Uri.parse(item.streamUrl), tag: item.song.id),
      ],
      initialIndex: 0,
      initialPosition: initialPosition > Duration.zero
          ? initialPosition
          : Duration.zero,
    );
  }

  Future<void> playSong(
    Song song,
    String streamUrl, {
    Uri? artworkUri,
    GaplessPlaybackItem? upcoming,
    Duration initialPosition = Duration.zero,
  }) async {
    final generation = _sourceGeneration + 1;
    await loadSong(
      song,
      streamUrl,
      artworkUri: artworkUri,
      upcoming: upcoming,
      initialPosition: initialPosition,
    );
    if (generation != _sourceGeneration) return;
    unawaited(_player.play());
  }

  Future<void> setUpcomingGaplessItem(
    Song expectedCurrentSong,
    GaplessPlaybackItem? upcoming,
  ) async {
    final generation = _sourceGeneration;
    if (_isCastMode ||
        _isConnectMirror ||
        _currentSong?.id != expectedCurrentSong.id) {
      return;
    }
    final currentIndex = _player.currentIndex;
    if (currentIndex == null ||
        currentIndex < 0 ||
        currentIndex >= _playlistItems.length) {
      return;
    }

    final removeStart = currentIndex + 1;
    if (removeStart < _playlistItems.length) {
      await _player.removeAudioSourceRange(removeStart, _playlistItems.length);
      if (generation != _sourceGeneration) return;
      _playlistItems = _playlistItems.sublist(0, removeStart);
    }
    if (upcoming != null && _currentSong?.id == expectedCurrentSong.id) {
      await _player.addAudioSource(
        AudioSource.uri(Uri.parse(upcoming.streamUrl), tag: upcoming.song.id),
      );
      if (generation != _sourceGeneration) return;
      _playlistItems = [..._playlistItems, upcoming];
    }
    _broadcastPlaylistQueue();
  }

  void _activatePlaylistItem(GaplessPlaybackItem item) {
    _currentSong = item.song;
    if (_isConnectMirror) return;
    mediaItem.add(
      _songToMediaItem(item.song, item.streamUrl, artworkUri: item.artworkUri),
    );
    _broadcastPlaylistQueue();
  }

  void _broadcastPlaylistQueue() {
    queue.add([
      for (final item in _playlistItems)
        _songToMediaItem(item.song, item.streamUrl, artworkUri: item.artworkUri),
    ]);
  }

  void _publishPlaybackState({
    required AudioProcessingState processingState,
    required bool playing,
    required Duration position,
    required Duration bufferedPosition,
    required double speed,
    required int queueIndex,
  }) {
    final prev = playbackState.value;
    if (prev.playing == playing &&
        prev.processingState == processingState &&
        prev.speed == speed &&
        prev.queueIndex == queueIndex &&
        (position - prev.position).abs() < _positionTolerance) {
      return;
    }
    playbackState.add(
      prev.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: _systemActions,
        androidCompactActionIndices: _compactActions,
        processingState: processingState,
        playing: playing,
        updatePosition: position,
        bufferedPosition: bufferedPosition,
        speed: speed,
        queueIndex: queueIndex,
      ),
    );
  }

  void _broadcastState(PlaybackEvent _) {
    if (_isCastMode || _isConnectMirror) return;
    _publishPlaybackState(
      processingState: _mapProcessingState(_player.processingState),
      playing: _player.playing,
      position: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _player.currentIndex ?? 0,
    );
  }

  void _broadcastRemoteState({
    required Duration position,
    required bool isPlaying,
    required bool isBuffering,
  }) {
    _publishPlaybackState(
      processingState: isBuffering
          ? AudioProcessingState.buffering
          : AudioProcessingState.ready,
      playing: isPlaying,
      position: position,
      bufferedPosition: position,
      speed: 1.0,
      queueIndex: 0,
    );
  }

  void enterCastMode(
    Song song,
    String? streamUrl,
    Uri? artworkUri,
    Duration position,
    bool isPlaying,
  ) {
    _isCastMode = true;
    _currentSong = song;
    mediaItem.add(_songToMediaItem(song, streamUrl, artworkUri: artworkUri));
    _broadcastRemoteState(
      position: position,
      isPlaying: isPlaying,
      isBuffering: false,
    );
  }

  void updateCastPlaybackState({
    required Duration position,
    required bool isPlaying,
    Duration? duration,
    required bool isBuffering,
  }) {
    if (!_isCastMode) return;
    _broadcastRemoteState(
      position: position,
      isPlaying: isPlaying,
      isBuffering: isBuffering,
    );
  }

  void exitCastMode() {
    if (!_isCastMode) return;
    _isCastMode = false;
    _broadcastState(_player.playbackEvent);
  }

  void updateConnectMirror({
    required Song song,
    required Uri? artworkUri,
    required Duration position,
    required Duration duration,
    required bool isPlaying,
  }) {
    if (_isCastMode) return;
    final previous = mediaItem.value;
    final changed = !_isConnectMirror ||
        _mirroredSong?.id != song.id ||
        previous?.artUri != artworkUri ||
        previous?.duration != duration;
    _isConnectMirror = true;
    _mirroredSong = song;
    if (changed) {
      mediaItem.add(
        _songToMediaItem(song, null, artworkUri: artworkUri, duration: duration),
      );
    }
    _broadcastRemoteState(
      position: position,
      isPlaying: isPlaying,
      isBuffering: false,
    );
  }

  void exitConnectMirror() {
    if (!_isConnectMirror) return;
    _isConnectMirror = false;
    _mirroredSong = null;
    final index = _activePlaylistIndex;
    if (index != null && index >= 0 && index < _playlistItems.length) {
      _activatePlaylistItem(_playlistItems[index]);
    } else {
      mediaItem.add(null);
    }
    _broadcastState(_player.playbackEvent);
  }

  AudioProcessingState _mapProcessingState(ProcessingState state) =>
      switch (state) {
        ProcessingState.idle => AudioProcessingState.idle,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.completed,
      };

  @override
  Future<void> play() async {
    if (_isConnectMirror) {
      _playPauseController.add(null);
      return;
    }
    if (_isCastMode) {
      await _castService.play();
      updateCastPlaybackState(
        position: _castService.remotePosition,
        isPlaying: true,
        duration: _castService.remoteDuration ?? _currentSong?.duration,
        isBuffering: _castService.isRemoteBuffering,
      );
      return;
    }
    unawaited(_player.play());
  }

  @override
  Future<void> pause() async {
    if (_isConnectMirror) {
      _playPauseController.add(null);
      return;
    }
    if (_isCastMode) {
      await _castService.pause();
      updateCastPlaybackState(
        position: _castService.remotePosition,
        isPlaying: false,
        duration: _castService.remoteDuration ?? _currentSong?.duration,
        isBuffering: false,
      );
      return;
    }
    await _player.pause();
  }

  @override
  Future<void> stop() async {
    _sourceGeneration++;
    _isCastMode = false;
    _isConnectMirror = false;
    _mirroredSong = null;
    await _player.stop();
    await _player.seek(Duration.zero);

    mediaItem.add(null);
    _currentSong = null;
    _loadedLocalSongId = null;
    _playlistItems = const [];
    _activePlaylistIndex = null;
    queue.add(const []);
    playbackState.add(
      playbackState.value.copyWith(
        processingState: AudioProcessingState.idle,
        playing: false,
      ),
    );
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    _seekController.add(position);
    if (_isConnectMirror) return;
    if (_isCastMode) {
      await _castService.seek(
        position,
        playAfterSeek: _castService.isRemotePlaying,
      );
      updateCastPlaybackState(
        position: position,
        isPlaying: _castService.isRemotePlaying,
        duration: _castService.remoteDuration ?? _currentSong?.duration,
        isBuffering: _castService.isRemoteBuffering,
      );
      return;
    }
    await _player.seek(position);
  }

  @override
  Future<void> skipToNext() async => _skipNextController.add(null);

  @override
  Future<void> skipToPrevious() async => _skipPreviousController.add(null);

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> onTaskRemoved() async {
    try {
      await _castService.stopForAppTermination(reason: 'task-removed');
    } catch (e) {
      debugPrint(
        '[AriamiAudioHandler] Failed to stop Chromecast during task removal: $e',
      );
    }
    await stop();
  }

  bool get isPlaying =>
      _isCastMode ? _castService.isRemotePlaying : _player.playing;

  bool get isLoading => _isCastMode
      ? _castService.isRemoteBuffering
      : _player.processingState == ProcessingState.loading ||
          _player.processingState == ProcessingState.buffering;

  Duration get position =>
      _isCastMode ? _castService.remotePosition : _player.position;

  Duration? get duration => _isCastMode
      ? (_castService.remoteDuration ?? _currentSong?.duration)
      : _player.duration;

  Duration get bufferedPosition => _player.bufferedPosition;
  Song? get currentSong => _currentSong;
  String? get loadedLocalSongId => _loadedLocalSongId;
  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;
  Stream<Duration> get bufferedPositionStream => _player.bufferedPositionStream;

  Future<void> dispose() async {
    await _skipNextController.close();
    await _skipPreviousController.close();
    await _seekController.close();
    await _playPauseController.close();
    await _gaplessTransitionController.close();
    await _player.dispose();
    await super.stop();
  }
}
