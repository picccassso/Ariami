import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../../../services/audio_controller.dart';
import '../../../../services/player_api_client.dart';

/// Isolated preview player for Wrapped Story slides.
/// Never mutates the main AudioController queue and never emits listening stats.
class WrappedPreviewAudio extends ChangeNotifier {
  WrappedPreviewAudio({
    required this.client,
    required this.mainAudio,
  });

  final PlayerApiClient? client;
  final AudioController? mainAudio;

  final AudioPlayer _player = AudioPlayer();
  bool _muted = false;
  bool _disposed = false;
  bool _pausedMain = false;
  String? _activeSongId;
  int _requestSeq = 0;
  Timer? _fadeTimer;

  bool get muted => _muted;
  String? get activeSongId => _activeSongId;
  Duration get position => _player.position;
  bool get isPlaying => _player.playing;
  bool _startFromBeginning = false;

  Future<void> toggleMute() async {
    _muted = !_muted;
    notifyListeners();
    if (_muted) {
      await _stopPlayer();
    } else if (_activeSongId != null) {
      await _startSong(_activeSongId!);
    }
  }

  Future<void> previewTrack(
    String? songId, {
    bool startFromBeginning = false,
  }) async {
    if (_disposed) return;
    _startFromBeginning = startFromBeginning;
    if (songId == null || songId.isEmpty) {
      if (_activeSongId != null) {
        _activeSongId = null;
        notifyListeners();
      }
      await _stopPlayer();
      return;
    }
    if (songId == _activeSongId && !_muted && _player.playing) return;
    _activeSongId = songId;
    notifyListeners();
    if (_muted) return;
    await _startSong(songId);
  }

  Future<void> _startSong(String songId) async {
    final api = client;
    if (api == null || _disposed) return;
    final seq = ++_requestSeq;

    try {
      if (mainAudio != null && mainAudio!.isPlaying) {
        _pausedMain = true;
        await mainAudio!.pause();
      }
      final ticket = await api.requestStreamTicket(songId);
      if (_disposed || _muted || seq != _requestSeq) return;

      final url = api.streamUrl(songId, ticket.streamToken);
      await _player.setVolume(0.0);
      final duration = await _player.setAudioSource(AudioSource.uri(Uri.parse(url)));
      if (_disposed || _muted || seq != _requestSeq) return;

      if (!_startFromBeginning && duration != null && duration.inSeconds > 24) {
        final seekMs = (duration.inMilliseconds * 0.25).round();
        await _player.seek(Duration(milliseconds: seekMs));
      }
      await _player.setLoopMode(LoopMode.one);
      unawaited(_player.play());
      _fadeIn(seq);
    } catch (_) {
      // Silently ignore preview stream failures so Story never breaks.
    }
  }

  void _fadeIn(int seq) {
    _fadeTimer?.cancel();
    var step = 0;
    const totalSteps = 12;
    _fadeTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (_disposed || _muted || seq != _requestSeq) {
        timer.cancel();
        return;
      }
      step++;
      final vol = (step / totalSteps) * 0.8;
      unawaited(_player.setVolume(vol.clamp(0.0, 0.8)));
      if (step >= totalSteps) timer.cancel();
    });
  }

  Future<void> _stopPlayer() async {
    _fadeTimer?.cancel();
    try {
      await _player.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    _fadeTimer?.cancel();
    unawaited(_player.dispose());
    // Intentionally leave main playback paused cleanly if we paused it so exit isn't jarring.
    if (_pausedMain) _pausedMain = false;
    super.dispose();
  }
}
