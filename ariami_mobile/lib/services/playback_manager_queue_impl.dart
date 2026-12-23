part of 'playback_manager.dart';

extension _PlaybackManagerQueueImpl on PlaybackManager {
  Future<void> _startNewLocalQueue(
    List<Song> songs, {
    int startIndex = 0,
    bool shuffled = false,
    bool forceRepeatAll = false,
    required String reason,
  }) async {
    _castFailureSkipStreak = 0;
    _castPlaybackWatchdog.reset();
    if (songs.isEmpty) return;

    _invalidatePendingRestoreImpl(reason);
    _restoredPosition = null;
    _pendingUiPosition = null;

    final queueSongs =
        shuffled ? _shuffleService.enableShuffle(songs, null) : songs;
    if (!shuffled) _shuffleService.reset();
    _isShuffleEnabled = shuffled;

    if (forceRepeatAll) {
      _repeatMode = RepeatMode.all;
    } else {
      _useRepeatAllForNewSongSelection();
    }

    _queue = PlaybackQueue();
    _oneShotQueuedSongs.clear();
    for (final song in queueSongs) {
      _queue.addSong(song);
    }
    if (!shuffled && startIndex > 0 && startIndex < queueSongs.length) {
      _queue.jumpToIndex(startIndex);
    }

    await _playCurrentSongImpl();
    _notifyStateChanged();
    _scheduleSaveState();
  }

  void _finishQueueEdit() {
    _syncShuffleQueueAfterEdit();
    _lastWarmupKey = null;
    _warmNextStreamInBackgroundImpl(
      _qualityService.getCurrentStreamingQuality(),
    );
    unawaited(_refreshGaplessQueueImpl());
    _notifyStateChanged();
    _scheduleSaveState();
  }

  int _addAllToQueueImpl(List<Song> songs) {
    final firstIndex = _queue.length;
    for (final song in songs) {
      final queued = song.copyWith();
      _queue.addSong(queued);
      _oneShotQueuedSongs.add(queued);
    }
    _finishQueueEdit();
    return firstIndex;
  }

  int _playNextImpl(Song song) {
    final queued = song.copyWith();
    final songs = _queue.songs;
    final index = playNextPosition(
      current: _queue.currentIndex,
      length: songs.length,
      stack: StackPlayNextService().isEnabled,
      isTail: (i) => identical(songs[i], _playNextTail),
    );
    _queue.insertSong(index, queued);
    _playNextTail = queued;
    _oneShotQueuedSongs.add(queued);
    _finishQueueEdit();
    return index;
  }

  Future<void> _togglePlayPauseImpl() async {
    _invalidateLocalPlayback(suspend: _localIsPlaying);
    final generation = _localPlaybackGuard.generation;
    _pausedBySilence = false;
    try {
      if (_castService.isConnected) {
        if (isPlaying) {
          await _statsService.onSongStopped();
          await _castService.pause();
        } else {
          if (currentSong == null) return;
          _statsService.onSongStarted(currentSong!, isResume: true);
          await _castService.play();
        }
        audioHandler?.updateCastPlaybackState(
          position: _castService.remotePosition,
          isPlaying: _castService.isRemotePlaying,
          duration: _castService.remoteDuration ?? currentSong?.duration,
          isBuffering: _castService.isRemoteBuffering,
        );
        _notifyStateChanged();
        return;
      }

      if (isPlaying) {
        await _statsService.onSongStopped();
        if (!_localPlaybackGuard.isCurrent(generation)) return;
        await _audioPlayer.pauseLocal();
        await _saveStateImpl();
      } else if (currentSong != null) {
        if (_audioPlayer.loadedLocalSongId != currentSong!.id ||
            _restoredPosition != null) {
          await _playCurrentSongImpl(isResume: true);
        } else {
          _statsService.onSongStarted(currentSong!, isResume: true);
          await _audioPlayer.resumeLocal();
        }
      }
      _notifyStateChanged();
    } catch (e) {
      debugPrint('[PlaybackManager] Error in togglePlayPause: $e');
    }
  }

  Future<void> _transitionToQueueIndex(
    int targetIndex, {
    required int generation,
    bool completedNaturally = false,
    bool consumePreviousOneShot = false,
    bool immediate = false,
    int? previousIndex,
    Song? previousSong,
    Song? expectedSong,
  }) async {
    await _statsService.onSongStopped(completedNaturally: completedNaturally);
    if (!_localPlaybackGuard.isCurrent(generation)) return;
    _queue.jumpToIndex(targetIndex);
    if (consumePreviousOneShot && previousIndex != null) {
      _consumeOneShotQueueItem(previousIndex, previousSong);
    }
    _restoredPosition = null;
    _pendingUiPosition = null;
    _notifyStateChanged();

    if (!immediate) {
      await Future.delayed(const Duration(milliseconds: 150));
    }
    if (!_localPlaybackGuard.isCurrent(generation)) return;
    if (expectedSong != null) {
      if (_queue.currentIndex < 0 ||
          _queue.currentIndex >= _queue.length ||
          !identical(_queue.currentSong, expectedSong)) {
        return;
      }
    } else if (_queue.currentIndex != targetIndex) {
      return;
    }

    await _playCurrentSongImpl();
    _notifyStateChanged();
    _scheduleSaveState();
  }

  Future<void> _skipNextImpl({
    bool completedNaturally = false,
    bool preserveRepeatMode = false,
    bool immediate = false,
  }) async {
    final generation = _localPlaybackGuard.generation;
    if (_localPlaybackGuard.isSuspended || _connectRemote != null) return;
    if (!_isHandlingCastFailure) {
      _castFailureSkipStreak = 0;
      _castPlaybackWatchdog.reset();
    }
    try {
      if (!completedNaturally && !preserveRepeatMode) {
        _useRepeatAllForNewSongSelection();
      }
      final prevIdx = _queue.currentIndex;
      final prevSong = _queue.currentSong;

      if (!_queue.hasNext) {
        if (_repeatMode == RepeatMode.one) {
          await _statsService.onSongStopped(
            completedNaturally: completedNaturally,
          );
          if (!_localPlaybackGuard.isCurrent(generation)) return;
          await _seekImpl(Duration.zero);
          if (!_localPlaybackGuard.isCurrent(generation)) return;
          _statsService.onSongStarted(currentSong!);
          if (_castService.isConnected) {
            await _castService.play();
          } else {
            await _audioPlayer.resumeLocal();
          }
          return;
        }
        if (_repeatMode != RepeatMode.all || _queue.songs.isEmpty) return;
      }

      final nextIndex = _queue.hasNext
          ? await _findNextAvailableSongIndexImpl()
          : await _findNextAvailableSongIndexFromImpl(0);
      if (!_localPlaybackGuard.isCurrent(generation) || nextIndex == null) {
        return;
      }
      await _transitionToQueueIndex(
        nextIndex,
        generation: generation,
        completedNaturally: completedNaturally,
        consumePreviousOneShot: true,
        immediate: immediate,
        previousIndex: prevIdx,
        previousSong: prevSong,
        expectedSong: _queue.songs[nextIndex],
      );
    } catch (e) {
      debugPrint('[PlaybackManager] Error skipping next: $e');
    }
  }

  Future<void> _skipPreviousImpl({bool immediate = false}) async {
    final generation = _localPlaybackGuard.generation;
    if (_localPlaybackGuard.isSuspended || _connectRemote != null) return;
    _castFailureSkipStreak = 0;
    _castPlaybackWatchdog.reset();
    try {
      final wasRepeatOne = _repeatMode == RepeatMode.one;
      if (wasRepeatOne) _useRepeatAllForNewSongSelection();
      if (!wasRepeatOne && position.inSeconds > 3) {
        await _seekImpl(Duration.zero);
        return;
      }

      if (!_queue.hasPrevious) {
        if (_queue.isNotEmpty &&
            (_repeatMode == RepeatMode.one ||
                (_repeatMode == RepeatMode.all && _queue.songs.length == 1))) {
          await _seekImpl(Duration.zero);
          return;
        }
        if (!(_repeatMode == RepeatMode.all && _queue.songs.length > 1)) return;
      }

      final prevIndex = await _findPreviousAvailableSongIndexImpl();
      if (!_localPlaybackGuard.isCurrent(generation) || prevIndex == null) {
        return;
      }
      await _transitionToQueueIndex(
        prevIndex,
        generation: generation,
        immediate: immediate,
      );
    } catch (e) {
      debugPrint('[PlaybackManager] Error skipping previous: $e');
    }
  }

  Future<void> _skipToQueueItemImpl(int index) async {
    final generation = _localPlaybackGuard.generation;
    if (_localPlaybackGuard.isSuspended || _connectRemote != null) return;
    _castFailureSkipStreak = 0;
    _castPlaybackWatchdog.reset();
    try {
      if (index < 0 || index >= _queue.length || index == _queue.currentIndex) {
        return;
      }
      final prevIdx = _queue.currentIndex;
      final prevSong = _queue.currentSong;

      await _statsService.onSongStopped();
      if (!_localPlaybackGuard.isCurrent(generation)) return;

      _queue.jumpToIndex(index);
      _consumeOneShotQueueItem(prevIdx, prevSong);
      _useRepeatAllForNewSongSelection();
      _restoredPosition = null;
      _pendingUiPosition = null;
      await _playCurrentSongImpl();
      _notifyStateChanged();
      await _saveStateImpl();
    } catch (e) {
      debugPrint('[PlaybackManager] Error skipping to queue item: $e');
    }
  }

  Future<void> _reloadCurrentAfterMutation({required bool autoPlay}) async {
    await _playCurrentSongImpl(
      autoPlay: autoPlay,
      restartStatsTracking: autoPlay,
    );
    _notifyStateChanged();
    await _saveStateImpl();
  }

  Future<QueueItemRemoval?> _removeQueueItemImpl(int index) async {
    try {
      if (index < 0 || index >= _queue.length) return null;
      final wasCurrent = index == _queue.currentIndex;
      final removedSong = _queue.songs[index];
      final shouldContinue = isPlaying;
      final removal = QueueItemRemoval(
        song: removedSong,
        index: index,
        wasCurrent: wasCurrent,
        wasPlaying: shouldContinue,
        wasOneShot: _oneShotQueuedSongs.remove(removedSong),
      );

      _queue.removeSong(index);
      if (!wasCurrent) {
        _finishQueueEdit();
        return removal;
      }

      _syncShuffleQueueAfterEdit();
      _restoredPosition = null;
      _pendingUiPosition = null;
      _lastWarmupKey = null;
      _notifyStateChanged();

      await _statsService.onSongStopped();
      if (_queue.isEmpty) {
        if (_castService.isConnected) {
          await _castService.stopForAppTermination(reason: 'queue-empty');
        } else {
          await _audioPlayer.stop();
        }
        await _stateManager.clearCompletePlaybackState(
          userId: _connectionService.userId,
        );
        _notifyStateChanged();
        return removal;
      }

      await _reloadCurrentAfterMutation(autoPlay: shouldContinue);
      return removal;
    } catch (e) {
      debugPrint('[PlaybackManager] Error removing queue item: $e');
      return null;
    }
  }

  Future<void> _removeQueueItemForConnect(int index, String? expectedId) async {
    var target = index;
    final songs = _queue.songs;
    final matches = target >= 0 &&
        target < songs.length &&
        (expectedId == null || songs[target].id == expectedId);
    if (!matches) {
      if (expectedId == null) return;
      target = songs.indexWhere((s) => s.id == expectedId);
      if (target == -1) return;
    }
    await _removeQueueItemImpl(target);
  }

  void _insertQueueItemImpl(int index, Song song) {
    final wasEmpty = _queue.isEmpty;
    final wasPlaying = isPlaying;
    final clamped = index.clamp(0, _queue.length);
    _queue.insertSong(clamped, song);
    if (wasEmpty) {
      _queue.jumpToIndex(0);
      _restoredPosition = null;
      _pendingUiPosition = null;
      if (!_localPlaybackGuard.isSuspended) {
        unawaited(_playCurrentSongImpl(autoPlay: wasPlaying));
      }
    }
    _finishQueueEdit();
  }

  Future<void> _undoRemoveQueueItemImpl(QueueItemRemoval removal) async {
    try {
      final index = removal.index.clamp(0, _queue.length);
      _queue.insertSong(index, removal.song);
      if (removal.wasOneShot) _oneShotQueuedSongs.add(removal.song);
      if (!removal.wasCurrent) {
        _finishQueueEdit();
        return;
      }

      _syncShuffleQueueAfterEdit();
      _lastWarmupKey = null;
      await _statsService.onSongStopped();
      _queue.jumpToIndex(index);
      _restoredPosition = null;
      _pendingUiPosition = null;
      _notifyStateChanged();
      await _reloadCurrentAfterMutation(autoPlay: removal.wasPlaying);
    } catch (e) {
      debugPrint('[PlaybackManager] Error undoing queue removal: $e');
    }
  }

  bool _queueWorthKeeping(List<Song> songs, String? sourceId) {
    if (_connectRemote case final remote?) {
      final s = remote.snapshot;
      return s.currentIndex < s.queue.length - 1 &&
          !_isSameQueueContext(s.sourceId, _connectRemoteSongs, sourceId, songs);
    }
    return _queue.isNotEmpty &&
        (_oneShotQueuedSongs.isNotEmpty ||
            (_queue.hasNext &&
                !_isSameQueueContext(_sourceId, _queue.songs, sourceId, songs)));
  }

  bool _isSameQueueContext(
    String? prevSourceId,
    List<Song> prevSongs,
    String? sourceId,
    List<Song> songs,
  ) {
    if (sourceId != null && sourceId == prevSourceId) return true;
    if (songs.length != prevSongs.length) return false;
    final prevIds = {for (final s in prevSongs) s.id};
    return songs.every((s) => prevIds.contains(s.id));
  }

  bool _keepsQueueForTap(List<Song> songs, String? sourceId) =>
      KeepQueueOnTapService().isEnabled && _queueWorthKeeping(songs, sourceId);

  void _offerQueueReplacementUndo(List<Song> songs, String? sourceId) {
    if (_queueReplacedController.isClosed ||
        !_queueWorthKeeping(songs, sourceId)) {
      return;
    }
    _queueReplacedController.add(
      _connectRemote != null
          ? _captureConnectQueueForUndo()
          : _captureLocalQueueForUndo(),
    );
  }

  Future<void> Function() _captureLocalQueueForUndo() {
    final prevSongs = _queue.songs;
    final currentIndex = _queue.currentIndex;
    final oneShot = HashSet<Song>.identity()..addAll(_oneShotQueuedSongs);
    final wasShuffled = _isShuffleEnabled;
    final originalQueue = _shuffleService.originalQueue.cast<Song>().toList();
    final repeatMode = _repeatMode;
    final prevSourceId = _sourceId;
    final position = _localPosition;
    final wasPlaying = _localIsPlaying;

    return () async {
      if (_connectRemote != null) return;
      try {
        _castFailureSkipStreak = 0;
        _castPlaybackWatchdog.reset();
        _invalidatePendingRestoreImpl('undo-queue-replacement');
        await _statsService.onSongStopped();
        _queue = PlaybackQueue(songs: prevSongs, currentIndex: currentIndex);
        _oneShotQueuedSongs
          ..clear()
          ..addAll(oneShot);
        _shuffleService.reset();
        _isShuffleEnabled = wasShuffled;
        if (wasShuffled) {
          _shuffleService.restoreShuffled(
            originalQueue: originalQueue,
            shuffledQueue: prevSongs,
          );
        }
        _repeatMode = repeatMode;
        _sourceId = prevSourceId;
        _restoredPosition = position;
        _pendingUiPosition = position;
        _notifyStateChanged();
        await _reloadCurrentAfterMutation(autoPlay: wasPlaying);
      } catch (e) {
        debugPrint('[PlaybackManager] Error undoing queue replacement: $e');
      }
    };
  }

  Future<void> _playNowKeepingQueueImpl(
    Song song, {
    Duration? startPosition,
  }) async {
    if (_connectRemote case final remote?) {
      _playNowOnConnectKeepingQueue(remote, song);
      return;
    }
    _suppressConnectMirror();
    _castFailureSkipStreak = 0;
    _castPlaybackWatchdog.reset();
    _invalidatePendingRestoreImpl('playNowKeepingQueue');
    _restoredPosition = null;
    _pendingUiPosition = null;

    final index = _queue.currentIndex;
    _resumeSong = _queue.currentSong;
    _resumeSongPosition = _localPosition;
    _queue.insertSong(index, song.copyWith());
    _queue.jumpToIndex(index);
    _syncShuffleQueueAfterEdit();

    await _playCurrentSongImpl();
    if (startPosition != null && startPosition > Duration.zero) {
      await _seekImpl(startPosition);
    }
    _notifyStateChanged();
    await _saveStateImpl();
  }

  Future<void> _seekImpl(Duration position) async {
    final generation = _localPlaybackGuard.generation;
    try {
      _restoredPosition = position;
      _pendingUiPosition = position;
      _notifyStateChanged();
      if (!_localPlaybackGuard.isCurrent(generation)) return;

      _statsService.markPositionDiscontinuity();
      if (_castService.isConnected) {
        await _castService.seek(position, playAfterSeek: isPlaying);
        if (!_localPlaybackGuard.isCurrent(generation)) return;
        _restoredPosition = null;
        _pendingUiPosition = null;
        _notifyStateChanged();
        return;
      }

      await _audioPlayer.seekLocal(position);
      if (!_localPlaybackGuard.isCurrent(generation)) return;
      if (_audioPlayer.duration != null) {
        _restoredPosition = null;
        _pendingUiPosition = null;
      }
      _notifyStateChanged();
    } catch (e) {
      debugPrint('[PlaybackManager] Error seeking: $e');
    }
  }

  void _toggleShuffleImpl() async {
    _isShuffleEnabled = !_isShuffleEnabled;
    if (_isShuffleEnabled && _queue.isNotEmpty) {
      _queue.setQueue(
        _shuffleService.enableShuffle(_queue.songs, _queue.currentSong),
        currentIndex: 0,
      );
    } else if (!_isShuffleEnabled && _shuffleService.isShuffled) {
      final original = _shuffleService.disableShuffle(_queue.currentSong);
      final current = _queue.currentSong;
      final found = current != null
          ? _shuffleService.indexOfOccurrence(original, current)
          : -1;
      _queue.setQueue(original, currentIndex: found == -1 ? 0 : found);
    }
    _notifyStateChanged();
    unawaited(_refreshGaplessQueueImpl());
    _scheduleSaveState();
  }

  void _reorderQueueFromDisplayOrderImpl(int oldDisplay, int newDisplay) {
    final songs = _queue.songs;
    if (songs.isEmpty) return;
    final c = _queue.currentIndex.clamp(0, songs.length - 1);
    final displayed = songs.sublist(c);
    if (oldDisplay <= 0 ||
        oldDisplay >= displayed.length ||
        newDisplay <= 0 ||
        newDisplay >= displayed.length) {
      return;
    }

    displayed.insert(newDisplay, displayed.removeAt(oldDisplay));
    final current = _queue.currentSong;
    if (current != null && displayed.first.id != current.id) return;

    _queue.setQueue([...songs.sublist(0, c), ...displayed], currentIndex: c);
    _syncShuffleQueueAfterEdit();
    unawaited(_refreshGaplessQueueImpl());
    _notifyStateChanged();
    unawaited(_saveStateImpl());
  }

  void _toggleRepeatImpl() async {
    _repeatMode = _repeatMode.next;
    unawaited(_refreshGaplessQueueImpl());
    _notifyStateChanged();
    _scheduleSaveState();
  }

  Future<void> _clearUpcomingImpl() async {
    final current = _queue.currentSong;
    if (current == null) return;
    _queue.setQueue([current]);
    _syncShuffleQueueAfterEdit();
    _oneShotQueuedSongs.clear();
    _lastWarmupKey = null;
    unawaited(_refreshGaplessQueueImpl());
    _notifyStateChanged();
    _scheduleSaveState();
  }

  Future<void> _clearQueueImpl() async {
    await _statsService.onSongStopped();
    if (_castService.isConnected) {
      await _castService.stopForAppTermination(reason: 'queue-clear');
    } else {
      await _audioPlayer.stop();
    }
    _queue.clear();
    _shuffleService.reset();
    _isShuffleEnabled = false;
    _oneShotQueuedSongs.clear();
    await _stateManager.clearCompletePlaybackState(
      userId: _connectionService.userId,
    );
    _notifyStateChanged();
  }

  void _consumeOneShotQueueItem(int index, Song? song) {
    if (song == null ||
        !_oneShotQueuedSongs.contains(song) ||
        index < 0 ||
        index >= _queue.length ||
        !identical(_queue.songs[index], song)) {
      return;
    }
    _oneShotQueuedSongs.remove(song);
    _queue.removeSong(index);
    _syncShuffleQueueAfterEdit();
  }

  void _syncShuffleQueueAfterEdit() {
    if (_isShuffleEnabled) _shuffleService.synchronizeQueue(_queue.songs);
  }

  Future<int?> _firstOfflineAvailableIndex(Iterable<int> indices) async {
    final songs = _queue.songs;
    for (final i in indices) {
      if (await _offlineService.isSongAvailableOffline(songs[i].id)) return i;
    }
    return null;
  }

  Future<int?> _findNextAvailableSongIndexImpl() async {
    final len = _queue.songs.length;
    final c = _queue.currentIndex;
    if (!_offlineService.isOffline) return c < len - 1 ? c + 1 : null;
    return _firstOfflineAvailableIndex([
      for (var i = c + 1; i < len; i++) i,
      if (_repeatMode == RepeatMode.all)
        for (var i = 0; i < c; i++) i,
    ]);
  }

  Future<int?> _findNextAvailableSongIndexFromImpl(int startIndex) async {
    final len = _queue.songs.length;
    if (!_offlineService.isOffline) return startIndex < len ? startIndex : null;
    return _firstOfflineAvailableIndex([for (var i = startIndex; i < len; i++) i]);
  }

  Future<int?> _findPreviousAvailableSongIndexImpl() async {
    final len = _queue.songs.length;
    final c = _queue.currentIndex;
    if (!_offlineService.isOffline) {
      if (c > 0) return c - 1;
      return (_repeatMode == RepeatMode.all && len > 1) ? len - 1 : null;
    }
    return _firstOfflineAvailableIndex([
      for (var i = c - 1; i >= 0; i--) i,
      if (_repeatMode == RepeatMode.all)
        for (var i = len - 1; i > c; i--) i,
    ]);
  }

  Future<void> _onSongCompletedImpl() async {
    final generation = _localPlaybackGuard.generation;
    if (_localPlaybackGuard.isSuspended || _connectRemote != null) return;

    if (_repeatMode == RepeatMode.one) {
      await _statsService.onSongStopped(completedNaturally: true);
      if (!_localPlaybackGuard.isCurrent(generation)) return;
      await _playCurrentSongImpl();
    } else if (_queue.hasNext) {
      await _skipNextImpl(completedNaturally: true);
    } else if (_repeatMode == RepeatMode.all && _queue.songs.isNotEmpty) {
      final prevIdx = _queue.currentIndex;
      final prevSong = _queue.currentSong;
      await _statsService.onSongStopped(completedNaturally: true);
      if (!_localPlaybackGuard.isCurrent(generation)) return;
      _queue.jumpToIndex(0);
      _consumeOneShotQueueItem(prevIdx, prevSong);
      await _playCurrentSongImpl();
    } else {
      await _statsService.onSongStopped(completedNaturally: true);
      if (!_localPlaybackGuard.isCurrent(generation)) return;
      _audioPlayer.stop();
      _notifyStateChanged();
    }
  }

  // Persistence & rehydration

  void _scheduleSaveState() {
    if (_saveInFlight) {
      _savePending = true;
      return;
    }
    unawaited(_drainSaveState());
  }

  Future<void> _drainSaveState() async {
    _saveInFlight = true;
    try {
      do {
        _savePending = false;
        await _saveStateImpl();
      } while (_savePending);
    } finally {
      _saveInFlight = false;
    }
  }

  Future<void> _saveStateImpl() async {
    if (_queue.isEmpty) return;
    await _stateManager.saveCompletePlaybackState(
      queue: _queue,
      isShuffleEnabled: _isShuffleEnabled,
      repeatMode: _repeatMode,
      position: _localPosition,
      originalQueue: _isShuffleEnabled && _shuffleService.originalQueue.isNotEmpty
          ? _shuffleService.originalQueue.cast<Song>()
          : null,
      sourceId: _sourceId,
      userId: _connectionService.userId,
    );
  }

  Future<void> _restoreStateImpl() async {
    final restoreGen = _restoreGeneration;
    try {
      final saved = await _stateManager.loadCompletePlaybackState(
        userId: _connectionService.userId,
      );
      if (saved == null || restoreGen != _restoreGeneration || _connectRemote != null) {
        return;
      }

      final restoredSongs = await _rehydrateSongsImpl(saved.queue.songs);
      if (restoreGen != _restoreGeneration || _connectRemote != null) return;
      _queue = PlaybackQueue(
        songs: restoredSongs,
        currentIndex: saved.queue.currentIndex,
      );
      _sourceId = saved.sourceId;
      _isShuffleEnabled = saved.isShuffleEnabled;
      if (_isShuffleEnabled && saved.originalQueue != null) {
        final orig = await _rehydrateSongsImpl(saved.originalQueue!);
        if (restoreGen != _restoreGeneration || _connectRemote != null) return;
        _shuffleService.restoreShuffled(
          originalQueue: orig,
          shuffledQueue: _queue.songs,
        );
        _shuffleService.synchronizeQueue(_queue.songs);
      }
      _repeatMode = saved.repeatMode;

      if (_queue.currentSong != null && saved.position > Duration.zero) {
        if (restoreGen != _restoreGeneration || _connectRemote != null) return;
        _restoredPosition = saved.position;
        _pendingUiPosition = saved.position;
      }
      _notifyStateChanged();
    } catch (e) {
      debugPrint('[PlaybackManager] Error restoring state: $e');
    }
  }

  void _invalidatePendingRestoreImpl(String _) => _restoreGeneration++;

  Future<List<Song>> _rehydrateSongsImpl(List<Song> songs) async {
    if (songs.isEmpty) return songs;
    final libraryById = <String, SongModel>{};
    final downloadedById = <String, DownloadTask>{};

    try {
      final uniqueIds = {for (final s in songs) s.id};
      if (uniqueIds.length <= 100) {
        for (final id in uniqueIds) {
          final found = await _libraryRepository.getSongById(id);
          if (found != null) libraryById[id] = found;
        }
      } else {
        for (final s in await _libraryRepository.getSongs()) {
          if (uniqueIds.contains(s.id)) libraryById[s.id] = s;
        }
      }
    } catch (_) {}

    try {
      await _downloadManager.initialize();
      for (final t in _downloadManager.queue) {
        if (t.status == DownloadStatus.completed) downloadedById[t.songId] = t;
      }
    } catch (_) {}

    return [
      for (final song in songs)
        _rehydrateSong(
          song,
          librarySong: libraryById[song.id],
          downloadTask: downloadedById[song.id],
        ),
    ];
  }

  Song _rehydrateSong(
    Song song, {
    SongModel? librarySong,
    DownloadTask? downloadTask,
  }) {
    var repaired = song;
    if (downloadTask != null) {
      repaired = repaired.copyWith(
        title: downloadTask.title,
        artist: downloadTask.artist,
        album: downloadTask.albumName ?? repaired.album,
        albumId: downloadTask.albumId ?? repaired.albumId,
        albumArtist: downloadTask.albumArtist ?? repaired.albumArtist,
        trackNumber: downloadTask.trackNumber ?? repaired.trackNumber,
        duration: downloadTask.duration > 0
            ? Duration(seconds: downloadTask.duration)
            : repaired.duration,
      );
    }
    if (librarySong != null) {
      repaired = repaired.copyWith(
        title: librarySong.title,
        artist: librarySong.artist,
        albumId: librarySong.albumId ?? repaired.albumId,
        trackNumber: librarySong.trackNumber ?? repaired.trackNumber,
        duration: librarySong.duration > 0
            ? Duration(seconds: librarySong.duration)
            : repaired.duration,
      );
    }
    return repaired;
  }

  void _updateCurrentSongDurationImpl(Duration duration) {
    final current = _queue.currentSong;
    if (current == null || current.duration == duration) return;
    final updated = List<Song>.from(_queue.songs);
    updated[_queue.currentIndex] = current.copyWith(duration: duration);
    _queue = PlaybackQueue(songs: updated, currentIndex: _queue.currentIndex);
    unawaited(_saveStateImpl());
  }
}
