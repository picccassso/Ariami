import 'package:just_audio/just_audio.dart';

import '../../main.dart' show audioHandler;
import '../../models/song.dart';
import 'audio_handler.dart';

class AudioPlayerService {
  static final AudioPlayerService _instance = AudioPlayerService._internal();
  factory AudioPlayerService() => _instance;
  AudioPlayerService._internal();

  AriamiAudioHandler get _requireHandler =>
      audioHandler ??
      (throw Exception(
        'AudioService not initialized. Background audio is not available.',
      ));

  Future<void> loadSong(
    Song song,
    String streamUrl, {
    Uri? artworkUri,
    GaplessPlaybackItem? upcoming,
    Duration initialPosition = Duration.zero,
  }) =>
      _requireHandler.loadSong(
        song,
        streamUrl,
        artworkUri: artworkUri,
        upcoming: upcoming,
        initialPosition: initialPosition,
      );

  Future<void> playSong(
    Song song,
    String streamUrl, {
    Uri? artworkUri,
    GaplessPlaybackItem? upcoming,
    Duration initialPosition = Duration.zero,
  }) =>
      _requireHandler.playSong(
        song,
        streamUrl,
        artworkUri: artworkUri,
        upcoming: upcoming,
        initialPosition: initialPosition,
      );

  Future<void> pause() async => audioHandler?.pause();
  Future<void> pauseLocal() async => audioHandler?.pauseLocal();
  Future<void> clearLocalSource() async => audioHandler?.clearLocalSource();
  Future<void> resume() async => audioHandler?.play();
  Future<void> resumeLocal() async => audioHandler?.playLocal();
  Future<void> seekLocal(Duration position) async =>
      audioHandler?.seekLocal(position);
  Future<void> stop() async => audioHandler?.stop();
  Future<void> seek(Duration position) async => audioHandler?.seek(position);
  Future<void> setVolume(double volume) async {}
  Future<void> setSpeed(double speed) async => audioHandler?.setSpeed(speed);

  Future<void> setUpcomingGaplessItem(
    Song expectedCurrentSong,
    GaplessPlaybackItem? upcoming,
  ) async =>
      audioHandler?.setUpcomingGaplessItem(expectedCurrentSong, upcoming);

  PlayerState get playerState {
    final handler = audioHandler;
    return handler == null
        ? PlayerState(false, ProcessingState.idle)
        : PlayerState(handler.isPlaying, ProcessingState.ready);
  }

  Stream<PlayerState> get playerStateStream =>
      audioHandler?.playerStateStream ??
      Stream.value(PlayerState(false, ProcessingState.idle));

  Stream<Duration> get seekStream =>
      audioHandler?.onSeek ?? const Stream<Duration>.empty();

  Stream<GaplessPlaybackTransition> get gaplessTransitionStream =>
      audioHandler?.onGaplessTransition ??
      const Stream<GaplessPlaybackTransition>.empty();

  Stream<Duration> get positionStream =>
      audioHandler?.positionStream ?? Stream.value(Duration.zero);

  Stream<Duration> get bufferedPositionStream =>
      audioHandler?.bufferedPositionStream ?? Stream.value(Duration.zero);

  Stream<Duration?> get durationStream =>
      audioHandler?.durationStream ?? Stream.value(null);

  Duration get position => audioHandler?.position ?? Duration.zero;
  Duration? get duration => audioHandler?.duration;
  Song? get currentSong => audioHandler?.currentSong;
  String? get loadedLocalSongId => audioHandler?.loadedLocalSongId;
  Duration get bufferedPosition =>
      audioHandler?.bufferedPosition ?? Duration.zero;
  bool get isPlaying => audioHandler?.isPlaying ?? false;
  bool get isLoading => audioHandler?.isLoading ?? false;

  Future<void> dispose() async {}
}
