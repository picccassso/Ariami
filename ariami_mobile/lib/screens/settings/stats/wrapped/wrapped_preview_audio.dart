import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../../../services/api/connection_service.dart';
import '../../../../services/playback_manager.dart';

class WrappedPreviewAudio extends ChangeNotifier {
  WrappedPreviewAudio() {
    PlaybackManager().addListener(_onMainPlaybackChanged);
  }

  final _player = AudioPlayer();
  bool _muted = false;
  bool _paused = false;
  bool _disposed = false;
  bool _startFromBeginning = false;
  String? _activeSongId;
  String? _loadedSongId;
  int _requestSeq = 0;
  Timer? _fadeTimer;
  Future<void> _opChain = Future<void>.value();

  bool get muted => _muted;
  bool get paused => _paused;
  String? get activeSongId => _activeSongId;
  Duration get position => _player.position;
  bool get isPlaying => !_muted && !_paused && _activeSongId != null;

  void _onMainPlaybackChanged() {
    if (_disposed) return;
    if (PlaybackManager().isPlayingHere && isPlaying) {
      unawaited(setPaused(true));
    }
  }

  Future<void> _pauseMainIfPlaying() async {
    final playback = PlaybackManager();
    if (playback.isPlayingHere) {
      await playback.pauseLocal();
    } else if (playback.isPlaying) {
      await playback.togglePlayPause();
    }
  }

  Future<void> _enqueue(Future<void> Function() op) {
    final next = _opChain.then((_) => op()).catchError((_) {});
    _opChain = next;
    return next;
  }

  Future<void> toggleMute() => setMuted(!_muted);

  Future<void> setMuted(bool muted) async {
    if (_disposed || _muted == muted) return;
    _muted = muted;
    notifyListeners();
    if (_muted) {
      _fadeTimer?.cancel();
      if (_loadedSongId != _activeSongId) _requestSeq++;
      await _enqueue(() async {
        if (!_disposed) await _player.pause();
      });
    } else if (!_paused && _activeSongId != null) {
      await _resumeOrLoadActive();
    }
  }

  Future<void> setPaused(bool paused) async {
    if (_disposed || _paused == paused) return;
    _paused = paused;
    notifyListeners();
    if (_paused) {
      _fadeTimer?.cancel();
      if (_loadedSongId != _activeSongId) _requestSeq++;
      await _enqueue(() async {
        if (!_disposed) await _player.pause();
      });
    } else if (!_muted && _activeSongId != null) {
      await _resumeOrLoadActive();
    }
  }

  Future<void> previewTrack(
    String? songId, {
    bool startFromBeginning = false,
    bool autoplay = true,
    bool unmute = false,
  }) async {
    if (_disposed) return;
    _startFromBeginning = startFromBeginning;
    if (unmute) _muted = false;

    if (songId == null || songId.isEmpty) {
      _requestSeq++;
      _activeSongId = null;
      _loadedSongId = null;
      _paused = false;
      notifyListeners();
      await _stopPlayer();
      return;
    }

    _paused = !autoplay;

    if (songId == _activeSongId && _loadedSongId == songId) {
      notifyListeners();
      if (_muted || _paused) {
        _fadeTimer?.cancel();
        await _enqueue(() async {
          if (!_disposed) await _player.pause();
        });
      } else {
        final seq = ++_requestSeq;
        await _pauseMainIfPlaying();
        await _enqueue(() async {
          if (_disposed || _muted || _paused || seq != _requestSeq) return;
          if (_startFromBeginning) await _player.seek(Duration.zero);
          await _player.setVolume(0.8);
          if (!_player.playing) unawaited(_player.play());
        });
      }
      return;
    }

    _activeSongId = songId;
    _loadedSongId = null;
    final seq = ++_requestSeq;
    _fadeTimer?.cancel();
    notifyListeners();

    await _enqueue(() async {
      if (!_disposed) await _player.stop();
    });
    if (_disposed || _muted || _paused || seq != _requestSeq) return;
    await _loadAndPlay(songId, seq);
  }

  Future<void> _resumeOrLoadActive() async {
    final songId = _activeSongId;
    if (songId == null || _disposed || _muted || _paused) return;
    final seq = ++_requestSeq;
    if (_loadedSongId == songId) {
      await _pauseMainIfPlaying();
      await _enqueue(() async {
        if (_disposed || _muted || _paused || seq != _requestSeq) return;
        await _player.setVolume(0.8);
        if (!_player.playing) unawaited(_player.play());
      });
      return;
    }
    await _loadAndPlay(songId, seq);
  }

  Future<void> _loadAndPlay(String songId, int seq) async {
    final client = ConnectionService().apiClient;
    if (client == null || _disposed) return;

    try {
      await _pauseMainIfPlaying();
      final ticket = await client.getStreamTicket(songId);
      if (_disposed || _muted || _paused || seq != _requestSeq) return;

      final url = client.getStreamUrlWithToken(songId, ticket.streamToken);
      await _enqueue(() async {
        if (_disposed || _muted || _paused || seq != _requestSeq) return;
        try {
          await _player.setVolume(0.0);
          final duration = await _player.setAudioSource(AudioSource.uri(Uri.parse(url)));
          if (_disposed || _muted || _paused || seq != _requestSeq) {
            await _player.stop();
            return;
          }
          _loadedSongId = songId;
          if (!_startFromBeginning && duration != null && duration.inSeconds > 24) {
            await _player.seek(Duration(milliseconds: (duration.inMilliseconds * 0.25).round()));
          }
          if (_disposed || _muted || _paused || seq != _requestSeq) {
            await _player.pause();
            return;
          }
          await _player.setLoopMode(LoopMode.one);
          unawaited(_player.play());
          _fadeIn(seq);
        } catch (_) {
          _loadedSongId = null;
          try {
            await _player.stop();
          } catch (_) {}
        }
      });
    } catch (_) {
      _loadedSongId = null;
    }
  }

  void _fadeIn(int seq) {
    _fadeTimer?.cancel();
    var step = 0;
    const totalSteps = 12;
    _fadeTimer = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      if (_disposed || _muted || _paused || seq != _requestSeq) {
        timer.cancel();
        return;
      }
      step++;
      unawaited(_player.setVolume(((step / totalSteps) * 0.8).clamp(0.0, 0.8)));
      if (step >= totalSteps) timer.cancel();
    });
  }

  Future<void> _stopPlayer() {
    _fadeTimer?.cancel();
    return _enqueue(() async {
      if (!_disposed) await _player.stop();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    PlaybackManager().removeListener(_onMainPlaybackChanged);
    _requestSeq++;
    _fadeTimer?.cancel();
    unawaited(_enqueue(() => _player.dispose()));
    super.dispose();
  }
}
