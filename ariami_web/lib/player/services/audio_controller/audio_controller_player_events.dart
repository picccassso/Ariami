part of '../audio_controller.dart';

extension _AudioControllerPlayerEvents on AudioController {
  void _wireStreams() {
    _player.playerStateStream.listen(
      (state) {
        final previousState = _lastLocalProcessingState;
        final previousPlaying = _isPlaying;
        final previousLoading = _isLoading;
        final previousAutoplayBlocked = _autoplayBlocked;
        _lastLocalProcessingState = state.processingState;
        if (state.processingState == ProcessingState.idle &&
            previousState != ProcessingState.idle &&
            !_loadInFlight &&
            !_settingNativePlaylist) {
          _loadedLocalTrackId = null;
        }
        _isPlaying = state.playing;
        if (state.playing) _autoplayBlocked = false;
        _isLoading = state.processingState == ProcessingState.loading ||
            state.processingState == ProcessingState.buffering;
        _observeLocalPlayerState(state.playing, state.processingState);
        if (state.processingState != previousState ||
            _isPlaying != previousPlaying ||
            _isLoading != previousLoading ||
            _autoplayBlocked != previousAutoplayBlocked) {
          notifyListeners();
        }
        if (state.playing &&
            state.processingState == ProcessingState.idle &&
            previousState != ProcessingState.idle) {
          _recoverOrPauseFromEngineDrop();
        }
      },
      onError: (_) {},
    );
    _player.errorStream.listen(
      (error) => _recoverOrPauseFromEngineDrop(errorMessage: error.message),
      onError: (_) {},
    );
    _player.positionStream.listen((p) {
      if (p == _position) return;
      // A seek or track change shows at once; steady playback is coalesced.
      final delta = p - _position;
      final jumped = delta.abs() > const Duration(seconds: 1);
      if (_errorRecoveryTrackId != null &&
          _errorRecoveryAt != null &&
          _isPlaying &&
          _player.processingState == ProcessingState.ready &&
          DateTime.now().difference(_errorRecoveryAt!) >=
              const Duration(seconds: 10)) {
        _errorRecoveryTrackId = null;
        _errorRecoveryAt = null;
      }
      _position = p;
      _maybeAppendGaplessTail();
      _notifyProgress(now: jumped);
    });
    _player.bufferedPositionStream.listen((p) {
      if (p == _bufferedPosition) return;
      _bufferedPosition = p;
      // Buffered progress also fires while paused, so a paused restore still
      // gets its deferred gapless tail once the buffer allows it.
      _maybeAppendGaplessTail();
      _progress.tick();
    });
    _player.durationStream.listen((d) {
      _duration = d;
      notifyListeners();
    });
    _player.currentIndexStream.listen(_onNativeIndexChanged);
  }

  void _observeLocalPlayerState(bool playing, ProcessingState state) {
    final completion = _localPlaybackGuard.observePlayerState(
      playing: playing &&
          _remote == null &&
          !isCastActive &&
          !_settingNativePlaylist,
      ready: state == ProcessingState.ready,
      completed: state == ProcessingState.completed,
    );
    if (completion != null) {
      unawaited(_onTrackCompleted().whenComplete(
        () => _localPlaybackGuard.finishCompletion(completion),
      ));
    }
  }

  void _onNativeIndexChanged(int? nativeIndex) {
    if (_localPlaybackGuard.isSuspended ||
        _remote != null ||
        _settingNativePlaylist ||
        !_gapless.isEnabled ||
        nativeIndex == null ||
        nativeIndex < 0 ||
        nativeIndex >= _nativePlaylistOrderPositions.length) {
      return;
    }

    final previousNativeIndex = _activeNativeIndex;
    _activeNativeIndex = nativeIndex;
    if (previousNativeIndex == null || previousNativeIndex == nativeIndex) {
      return;
    }

    final nextOrderPosition = _nativePlaylistOrderPositions[nativeIndex];
    if (nextOrderPosition == _orderPos ||
        nextOrderPosition < 0 ||
        nextOrderPosition >= _playOrder.length) {
      return;
    }

    // The native engine has already crossed the sample boundary. Update the
    // public queue metadata immediately, then prepare one fresh URL ahead.
    _orderPos = nextOrderPosition;
    _position = Duration.zero;
    final track = _localCurrentTrack;
    _loadedLocalTrackId = track?.id;
    _duration =
        track != null && track.durationSeconds > 0 ? track.duration : null;
    _errorMessage = null;
    notifyListeners();
    unawaited(_refreshGaplessTail());
  }

  void _recoverOrPauseFromEngineDrop({String? errorMessage}) {
    if (_remote != null ||
        isCastActive ||
        _localPlaybackGuard.isSuspended ||
        _loadInFlight ||
        _settingNativePlaylist ||
        !_player.playing) {
      return;
    }
    final track = _localCurrentTrack;
    if (track == null) return;

    if (_isCorruptedMediaMessage(errorMessage)) {
      _errorRecoveryTrackId = null;
      _errorRecoveryAt = null;
      unawaited(_skipUnplayableLocal(
        track,
        autoplay: true,
        reason: UnplayableTrackReason.corrupted,
      ));
      return;
    }

    if (_errorRecoveryTrackId != track.id) {
      _errorRecoveryTrackId = track.id;
      _errorRecoveryAt = DateTime.now();
      final resumeAt = _player.processingState == ProcessingState.idle
          ? _player.position
          : _position;
      unawaited(_loadCurrent(
        autoplay: true,
        initialPosition: resumeAt > Duration.zero ? resumeAt : null,
      ));
      return;
    }

    _errorRecoveryTrackId = null;
    _errorRecoveryAt = null;
    _isPlaying = false;
    _isLoading = false;
    _errorMessage = errorMessage == null || errorMessage.isEmpty
        ? 'Could not play "${track.title}".'
        : 'Could not play "${track.title}": $errorMessage';
    unawaited(_player.pause());
    notifyListeners();
  }
}
