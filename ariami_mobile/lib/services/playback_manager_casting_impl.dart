part of 'playback_manager.dart';

typedef _PlaybackHandoffState = ({
  Song? song,
  Duration position,
  bool wasPlaying,
});

extension _PlaybackManagerCastingImpl on PlaybackManager {
  Future<void> _recoverFromCastFailureImpl() async {
    if (!_castService.isConnected) return;
    if (_isHandlingCastFailure) {
      _castFailureRecoveryPending = true;
      return;
    }

    _isHandlingCastFailure = true;
    _castFailureSkipStreak++;
    final failedSong = _queue.currentSong;
    final canAdvance =
        _queue.hasNext || (_repeatMode == RepeatMode.all && _queue.length > 1);

    try {
      if (failedSong != null &&
          canAdvance &&
          _castFailureSkipStreak < _queue.length) {
        await _skipNextImpl(preserveRepeatMode: true);
        return;
      }
      await _statsService.onSongStopped();
      audioHandler?.exitCastMode();
      await _castService.disconnect();
      await _audioPlayer.stop();
      _notifyStateChanged();
      await _saveStateImpl();
    } catch (e) {
      debugPrint('[PlaybackManager] Error recovering Chromecast playback: $e');
    } finally {
      _isHandlingCastFailure = false;
      if (_castFailureRecoveryPending) {
        _castFailureRecoveryPending = false;
        unawaited(_recoverFromCastFailureImpl());
      }
    }
  }

  Future<void> _startCastingToDeviceImpl(GoogleCastDevice device) async {
    if (_isCastTransitionInProgress ||
        _castService.isConnected ||
        _castService.isConnecting) {
      return;
    }

    _isCastTransitionInProgress = true;
    _notifyStateChanged();

    final remoteSnapshot = _connectRemote?.snapshot;
    var snapshot = (
      song: currentSong,
      position: _pendingUiPosition ?? position,
      wasPlaying: isPlaying,
    );
    final initialSongId = snapshot.song?.id;

    try {
      if (remoteSnapshot != null) {
        _sendConnect(AriamiConnectCommand.pause);
        final songs = List<Song>.from(_connectRemoteSongs);
        if (songs.isNotEmpty) _adoptConnectQueueState(songs, remoteSnapshot);
        _suppressConnectMirror();
        await _audioPlayer.pause();
        _pendingUiPosition = snapshot.position;
        _notifyStateChanged();
      } else if (snapshot.wasPlaying || _audioPlayer.isLoading) {
        await _audioPlayer.pause();
        await Future.delayed(const Duration(milliseconds: 120));
        final frozenSong = currentSong;
        if (initialSongId != null && frozenSong?.id != initialSongId) {
          throw StateError(
            'Playback changed during Chromecast handoff; aborting cast.',
          );
        }
        final frozenPos = _pendingUiPosition ?? _audioPlayer.position;
        snapshot = (
          song: frozenSong ?? snapshot.song,
          position: frozenPos > snapshot.position ? frozenPos : snapshot.position,
          wasPlaying: snapshot.wasPlaying,
        );
        _pendingUiPosition = snapshot.position;
        _notifyStateChanged();
      }

      await _castService.connectToDevice(
        device,
        initialPosition: snapshot.position,
      );

      if (snapshot.song != null) {
        if (currentSong?.id != snapshot.song?.id) {
          throw StateError(
            'Queue song changed during Chromecast handoff; aborting cast.',
          );
        }
        final casted = await _castService.syncFromPlayback(
          song: snapshot.song,
          position: snapshot.position,
          isPlaying: snapshot.wasPlaying,
          force: true,
        );
        if (!casted) {
          throw StateError(
            'Chromecast session connected but the media handoff failed.',
          );
        }
        _enterCastNotificationMode(snapshot.song!, snapshot.wasPlaying);
      }
      _notifyStateChanged();
    } catch (_) {
      await _restoreLocalPlaybackSnapshotImpl(snapshot);
      rethrow;
    } finally {
      _isCastTransitionInProgress = false;
      _notifyStateChanged();
    }
  }

  Future<void> _stopCastingAndResumeLocalImpl() async {
    if (!_castService.isConnected) return;
    _castService.logDebugSnapshot('playback-manager-pre-disconnect');
    final snapshot = (
      song: currentSong,
      position: _castService.remotePosition,
      wasPlaying: _castService.isRemotePlaying,
    );

    audioHandler?.exitCastMode();
    await _castService.beginLocalPlaybackHandoff(
      capturedPosition: snapshot.position,
      wasPlaying: snapshot.wasPlaying,
    );
    if (snapshot.song == null) {
      _castService.disconnectInBackground();
      _notifyStateChanged();
      return;
    }
    await _restoreLocalPlaybackSnapshotImpl(snapshot);
    _castService.disconnectInBackground();
    await _saveStateImpl();
  }

  Future<void> _restoreLocalPlaybackSnapshotImpl(
    _PlaybackHandoffState snapshot,
  ) async {
    if (snapshot.song == null) return;
    _pendingUiPosition = snapshot.position;

    if (_audioPlayer.currentSong?.id != snapshot.song?.id) {
      await _reloadLocalFromSnapshot(snapshot);
      _notifyStateChanged();
      return;
    }

    try {
      await _audioPlayer.seek(snapshot.position);
      if (snapshot.wasPlaying) {
        await _audioPlayer.resume();
        await Future.delayed(const Duration(milliseconds: 900));
        if (_audioPlayer.position <
            snapshot.position + const Duration(milliseconds: 250)) {
          await _reloadLocalFromSnapshot(snapshot);
        }
      }
    } catch (_) {
      await _reloadLocalFromSnapshot(snapshot);
    }
    _notifyStateChanged();
  }

  Future<void> _reloadLocalFromSnapshot(_PlaybackHandoffState snapshot) async {
    _restoredPosition = snapshot.position;
    _pendingUiPosition = snapshot.position;
    await _playCurrentSongImpl(
      autoPlay: snapshot.wasPlaying,
      restartStatsTracking: false,
    );
  }
}
