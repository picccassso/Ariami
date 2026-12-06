part of 'playback_manager.dart';

extension _PlaybackManagerConnectImpl on PlaybackManager {
  void _clearConnectMirrorFields() {
    _connectSupportsVolume = false;
    _connectRemote = null;
    _connectRemoteSongs = const [];
    _connectRemoteQueue = null;
    _sendConnectCommand = null;
  }

  void _setConnectRemoteMirrorImpl(
    AriamiRemotePlayback? remote, {
    void Function(String command, [Map<String, dynamic>? arguments])?
        sendCommand,
    bool? supportsVolume,
  }) {
    if (remote == null) {
      _connectSuppressedAt = null;
      _connectSuppressionTimer?.cancel();
      _connectSuppressionTimer = null;
    } else if (_connectSuppressedAt case final suppressedAt?) {
      final elapsed = DateTime.now().difference(suppressedAt);
      if (elapsed < PlaybackManager._connectSuppression) {
        _connectSuppressionTimer?.cancel();
        _connectSuppressionTimer = Timer(
          PlaybackManager._connectSuppression - elapsed,
          () {
            _connectSuppressionTimer = null;
            _connectSuppressedAt = null;
            setConnectRemoteMirror(
              remote,
              sendCommand: sendCommand,
              supportsVolume: supportsVolume,
            );
          },
        );
        return;
      }
      _connectSuppressedAt = null;
    }

    final previousOutputId = volumeOutputId;
    final nextSupportsVolume = remote != null &&
        (supportsVolume ??
            (_connectRemote?.deviceId == remote.deviceId &&
                _connectSupportsVolume));
    final capabilityChanged = _connectSupportsVolume != nextSupportsVolume;
    _connectSupportsVolume = nextSupportsVolume;
    _sendConnectCommand = sendCommand ?? _sendConnectCommand;
    final previous = _connectRemote;
    final presentationChanged = _connectPresentationChanged(previous, remote);
    if (remote != null && previous?.deviceId != remote.deviceId) {
      _invalidateLocalPlayback(suspend: true);
    }
    _connectRemote = remote;
    if (previousOutputId != volumeOutputId) _cancelConnectVolume();

    if (remote == null) {
      _clearConnectMirrorFields();
    } else {
      final queueChanged =
          !identical(previous?.snapshot.queue, remote.snapshot.queue);
      final incoming = queueChanged
          ? remote.snapshot.queue
              .map(_songFromConnectJson)
              .whereType<Song>()
              .toList(growable: false)
          : _connectRemoteSongs;
      final sameSongs =
          !queueChanged || _sameSongSequence(_connectRemoteSongs, incoming);
      final songs = sameSongs ? _connectRemoteSongs : incoming;
      final currentIndex = songs.isEmpty
          ? 0
          : remote.snapshot.currentIndex.clamp(0, songs.length - 1);
      _connectRemoteSongs = songs;
      if (!sameSongs ||
          _connectRemoteQueue == null ||
          _connectRemoteQueue!.currentIndex != currentIndex) {
        _connectRemoteQueue = PlaybackQueue(
          songs: List<Song>.from(songs),
          currentIndex: currentIndex,
        );
      }
    }

    _syncConnectTicker();
    positionNotifier.value = position;
    _publishConnectMirrorToNotification();
    if (presentationChanged || capabilityChanged) _notifyStateChanged();
  }

  bool _connectPresentationChanged(
    AriamiRemotePlayback? prev,
    AriamiRemotePlayback? next,
  ) {
    if (prev == null || next == null) return prev != next;
    final a = prev.snapshot;
    final b = next.snapshot;
    return prev.deviceId != next.deviceId ||
        prev.deviceName != next.deviceName ||
        prev.deviceType != next.deviceType ||
        !identical(a.queue, b.queue) ||
        !identical(a.backingOrder, b.backingOrder) ||
        a.currentIndex != b.currentIndex ||
        a.durationMs != b.durationMs ||
        a.isPlaying != b.isPlaying ||
        a.shuffle != b.shuffle ||
        a.repeatMode != b.repeatMode ||
        a.volume != b.volume ||
        a.castDeviceName != b.castDeviceName ||
        a.sourceId != b.sourceId;
  }

  void _publishConnectMirrorToNotification() {
    final handler = audioHandler;
    if (handler == null) return;
    final remote = _connectRemote;
    if (remote == null) {
      _connectMirrorSongId = null;
      _connectMirrorArtwork = null;
      _backgroundMirrorIdleTimer?.cancel();
      _backgroundMirrorIdleTimer = null;
      _connectMirrorSuspendedForBackground = false;
      handler.exitConnectMirror();
      return;
    }
    if (_connectMirrorSuspendedForBackground) return;
    if (!_isAppInForeground && _backgroundMirrorIdleTimer == null) {
      _scheduleBackgroundMirrorRelease();
    }
    final song = currentSong;
    if (song == null) return;
    if (song.id != _connectMirrorSongId) {
      _connectMirrorSongId = song.id;
      _connectMirrorArtwork = null;
      unawaited(_resolveConnectMirrorArtwork(song));
    }
    handler.updateConnectMirror(
      song: song,
      artworkUri: _connectMirrorArtwork,
      position: Duration(milliseconds: remote.positionMs),
      duration: duration ?? song.duration,
      isPlaying: remote.snapshot.isPlaying,
    );
  }

  Future<void> _resolveConnectMirrorArtwork(Song song) async {
    final cacheKey = song.albumId ?? 'song_${song.id}';
    var path = await _cacheManager.getArtworkPathWithFallback(
      cacheKey,
      song.albumId != null ? '${song.albumId}_thumb' : null,
    );
    if (path == null) {
      if (_connectionService.apiClient?.baseUrl case final baseUrl?) {
        path = await _cacheManager.cacheArtwork(
          cacheKey,
          song.albumId != null
              ? '$baseUrl/artwork/${song.albumId}'
              : '$baseUrl/song-artwork/${song.id}',
          priority: MediaRequestPriority.nearby,
        );
      }
    }
    if (path == null || _connectMirrorSongId != song.id) return;
    _connectMirrorArtwork = Uri.file(path);
    _publishConnectMirrorToNotification();
  }

  bool _sameSongSequence(List<Song> a, List<Song> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
  }

  void _suppressConnectMirror() {
    _invalidateLocalPlayback();
    _connectSuppressionTimer?.cancel();
    _connectSuppressionTimer = null;
    _connectSuppressedAt = DateTime.now();
    if (_connectRemote == null) return;
    _cancelConnectVolume();
    _clearConnectMirrorFields();
    _syncConnectTicker();
    _publishConnectMirrorToNotification();
  }

  void _syncConnectTicker() {
    final ticking =
        _isAppInForeground && (_connectRemote?.snapshot.isPlaying ?? false);
    if (ticking && !(_connectTicker?.isActive ?? false)) {
      _connectTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        _publishConnectMirrorToNotification();
        positionNotifier.value = position;
      });
    } else if (!ticking) {
      _connectTicker?.cancel();
      _connectTicker = null;
    }
  }

  void _sendConnect(String command, [Map<String, dynamic>? arguments]) =>
      _sendConnectCommand?.call(command, arguments);

  void _mirrorUpdatedConnectSnapshot(
    AriamiRemotePlayback remote, {
    required List<Map<String, dynamic>> queue,
    required int currentIndex,
    int? positionMs,
  }) {
    final s = remote.snapshot;
    setConnectRemoteMirror(
      remote.copyWithSnapshot(
        AriamiPlaybackSnapshot(
          queue: queue,
          currentIndex: currentIndex,
          positionMs: positionMs ?? remote.positionMs,
          durationMs: s.durationMs,
          isPlaying: s.isPlaying,
          shuffle: s.shuffle,
          repeatMode: s.repeatMode,
          volume: s.volume,
          sourceId: s.sourceId,
        ),
      ),
    );
  }

  void _sendConnectPlayContext(
    List<Song> songs, {
    int currentIndex = 0,
    required bool shuffle,
    List<int>? backingOrder,
    bool forceRepeatAll = false,
    String? sourceId,
  }) {
    final remote = _connectRemote;
    if (remote == null || songs.isEmpty) return;
    final start = currentIndex.clamp(0, songs.length - 1);
    _sendConnectSnapshot(
      remote,
      AriamiPlaybackSnapshot(
        queue: [for (final s in songs) s.toJson()],
        backingOrder: backingOrder,
        currentIndex: start,
        positionMs: 0,
        durationMs: songs[start].duration.inMilliseconds,
        isPlaying: true,
        shuffle: shuffle,
        repeatMode: forceRepeatAll
            ? 'all'
            : repeatModeAfterExplicitTrackChange(remote.snapshot.repeatMode),
        volume: remote.snapshot.volume,
        sourceId: sourceId,
      ),
    );
  }

  void _sendConnectSnapshot(
    AriamiRemotePlayback remote,
    AriamiPlaybackSnapshot snapshot,
  ) {
    _sendConnect(AriamiConnectCommand.playContext, {
      'snapshot': snapshot.toJson(includeBackingOrder: true),
    });
    _connectPlayNextTail = null;
    setConnectRemoteMirror(remote.copyWithSnapshot(snapshot));
  }

  Future<void> Function() _captureConnectQueueForUndo() {
    final remote = _connectRemote!;
    final previous = remote.snapshot;
    final positionMs = remote.positionMs;
    return () async {
      final current = _connectRemote;
      if (current == null || current.deviceId != remote.deviceId) return;
      _sendConnectSnapshot(
        current,
        AriamiPlaybackSnapshot(
          queue: previous.queue,
          backingOrder: previous.backingOrder,
          currentIndex: previous.currentIndex,
          positionMs: positionMs,
          durationMs: previous.durationMs,
          isPlaying: previous.isPlaying,
          shuffle: previous.shuffle,
          repeatMode: previous.repeatMode,
          volume: current.snapshot.volume,
          sourceId: previous.sourceId,
        ),
      );
    };
  }

  void _playNowOnConnectKeepingQueue(AriamiRemotePlayback remote, Song song) {
    final prev = remote.snapshot;
    final index = prev.currentIndex;
    final order = [
      for (final pos in prev.backingOrder) pos >= index ? pos + 1 : pos,
    ];
    order.insert(order.indexOf(index + 1), index);
    _sendConnectSnapshot(
      remote,
      AriamiPlaybackSnapshot(
        queue: [
          ...prev.queue.take(index),
          song.toJson(),
          ...prev.queue.skip(index),
        ],
        backingOrder: order,
        currentIndex: index,
        positionMs: 0,
        durationMs: song.duration.inMilliseconds,
        isPlaying: true,
        shuffle: prev.shuffle,
        repeatMode: prev.repeatMode,
        volume: prev.volume,
        sourceId: prev.sourceId,
      ),
    );
  }

  QueueItemRemoval? _removeConnectQueueItem(
    AriamiRemotePlayback remote,
    int index,
  ) {
    final s = remote.snapshot;
    if (index < 0 ||
        index >= s.queue.length ||
        index >= _connectRemoteSongs.length) {
      return null;
    }
    final song = _connectRemoteSongs[index];
    _sendConnect(AriamiConnectCommand.removeQueueIndex, {
      'index': index,
      'id': song.id,
    });

    final wasCurrent = index == s.currentIndex;
    final queue = List<Map<String, dynamic>>.from(s.queue)..removeAt(index);
    var currentIndex = s.currentIndex;
    if (index < currentIndex) currentIndex--;
    if (currentIndex >= queue.length) currentIndex = queue.length - 1;
    _mirrorUpdatedConnectSnapshot(
      remote,
      queue: queue,
      currentIndex: currentIndex,
      positionMs: wasCurrent ? 0 : remote.positionMs,
    );
    return QueueItemRemoval(
      song: song,
      index: index,
      wasCurrent: wasCurrent,
      wasPlaying: s.isPlaying,
      wasOneShot: false,
      wasRemote: true,
    );
  }

  void _undoConnectQueueRemoval(QueueItemRemoval removal) {
    final remote = _connectRemote;
    if (remote == null) return;
    final track = removal.song.toJson();
    _sendConnect(AriamiConnectCommand.insertQueueTrack, {
      'index': removal.index,
      'track': track,
    });

    final s = remote.snapshot;
    final queue = List<Map<String, dynamic>>.from(s.queue);
    final clamped = removal.index.clamp(0, queue.length);
    queue.insert(clamped, track);
    final currentIndex = removal.wasCurrent
        ? clamped
        : (clamped <= s.currentIndex ? s.currentIndex + 1 : s.currentIndex);
    _mirrorUpdatedConnectSnapshot(
      remote,
      queue: queue,
      currentIndex: currentIndex,
      positionMs: removal.wasCurrent ? 0 : remote.positionMs,
    );
  }

  int _appendConnectQueue(AriamiRemotePlayback remote, List<Song> songs) {
    if (songs.isEmpty) return -1;
    final queue = List<Map<String, dynamic>>.from(remote.snapshot.queue);
    final firstIndex = queue.length;
    for (final song in songs) {
      final track = song.toJson();
      _sendConnect(AriamiConnectCommand.insertQueueTrack, {
        'index': queue.length,
        'track': track,
      });
      queue.add(track);
    }
    _mirrorUpdatedConnectSnapshot(
      remote,
      queue: queue,
      currentIndex: remote.snapshot.currentIndex,
    );
    return firstIndex;
  }

  int _playNextConnectQueue(AriamiRemotePlayback remote, Song song) {
    final queue = List<Map<String, dynamic>>.from(remote.snapshot.queue);
    final tail = _connectPlayNextTail;
    final index = playNextPosition(
      current: remote.snapshot.currentIndex,
      length: queue.length,
      stack: StackPlayNextService().isEnabled,
      tailHint: tail?.$1,
      isTail: tail == null ? null : (i) => queue[i]['id'] == tail.$2,
    );
    _connectPlayNextTail = (index, song.id);
    final track = song.toJson();
    _sendConnect(AriamiConnectCommand.insertQueueTrack, {
      'index': index,
      'track': track,
    });
    queue.insert(index, track);
    _mirrorUpdatedConnectSnapshot(
      remote,
      queue: queue,
      currentIndex: remote.snapshot.currentIndex,
    );
    return index;
  }

  void _clearConnectQueue(AriamiRemotePlayback remote) {
    final queue = remote.snapshot.queue;
    final currentIndex = remote.snapshot.currentIndex;
    if (queue.isEmpty || currentIndex < 0 || currentIndex >= queue.length) {
      return;
    }
    _sendConnect(AriamiConnectCommand.clearQueue);
    _mirrorUpdatedConnectSnapshot(
      remote,
      queue: [queue[currentIndex]],
      currentIndex: 0,
    );
  }

  void _applyConnectOptimistic({
    bool? isPlaying,
    int? positionMs,
    double? volume,
  }) {
    final remote = _connectRemote;
    if (remote == null) return;
    _connectRemote = remote.copyWithSnapshot(
      remote.snapshot.copyWith(
        positionMs: positionMs ?? remote.positionMs,
        isPlaying: isPlaying,
        volume: volume,
      ),
    );
    _syncConnectTicker();
    positionNotifier.value = position;
    _publishConnectMirrorToNotification();
    _notifyStateChanged();
  }

  Future<void> _handleConnectCommandImpl(
    String command,
    Map<String, dynamic> arguments,
  ) async {
    if (command != AriamiConnectCommand.pause &&
        command != AriamiConnectCommand.seek &&
        command != AriamiConnectCommand.setVolume) {
      _invalidateLocalPlayback();
    }
    if (_connectRemote != null) setConnectRemoteMirror(null);

    switch (command) {
      case AriamiConnectCommand.play:
        if (!_localIsPlaying) await _togglePlayPauseImpl();
      case AriamiConnectCommand.pause:
        if (_localIsPlaying) {
          await _togglePlayPauseImpl();
        } else {
          _invalidateLocalPlayback(suspend: true);
          await _audioPlayer.pauseLocal();
        }
      case AriamiConnectCommand.toggle:
        await _togglePlayPauseImpl();
      case AriamiConnectCommand.next:
        await _skipNextImpl(completedNaturally: false);
      case AriamiConnectCommand.previous:
        await _skipPreviousImpl();
      case AriamiConnectCommand.seek:
        await _seekImpl(
          Duration(
            milliseconds: (arguments['positionMs'] as num?)?.toInt() ?? 0,
          ),
        );
      case AriamiConnectCommand.toggleShuffle:
        _toggleShuffleImpl();
      case AriamiConnectCommand.cycleRepeat:
        _toggleRepeatImpl();
      case AriamiConnectCommand.playQueueIndex:
        await _skipToQueueItemImpl((arguments['index'] as num?)?.toInt() ?? -1);
      case AriamiConnectCommand.removeQueueIndex:
        await _removeQueueItemForConnect(
          (arguments['index'] as num?)?.toInt() ?? -1,
          arguments['id'] as String?,
        );
      case AriamiConnectCommand.insertQueueTrack:
        if (arguments['track'] case final Map rawTrack) {
          if (_songFromConnectJson(Map<String, dynamic>.from(rawTrack))
              case final song?) {
            _insertQueueItemImpl(
              (arguments['index'] as num?)?.toInt() ?? _queue.length,
              song,
            );
          }
        }
      case AriamiConnectCommand.clearQueue:
        await _clearUpcomingImpl();
      case AriamiConnectCommand.playContext:
        if (arguments['snapshot'] case final Map raw) {
          final snap =
              AriamiPlaybackSnapshot.fromJson(Map<String, dynamic>.from(raw));
          await applyConnectSnapshot(
            snap.copyWith(
              repeatMode: repeatModeAfterExplicitTrackChange(snap.repeatMode),
            ),
          );
        }
    }
  }

  Future<void> _pauseLocalImpl() async {
    _invalidateLocalPlayback(suspend: true);
    if (_castService.isConnected || _castService.hasActiveSession) {
      try {
        await _castService.disconnect(stopCasting: false);
      } catch (e) {
        debugPrint('[PlaybackManager] Error disconnecting cast on handoff: $e');
      }
    }
    try {
      await _audioPlayer.pauseLocal();
    } catch (e) {
      debugPrint('[PlaybackManager] Error pausing local audio on handoff: $e');
    }
  }

  void _adoptConnectQueueState(
    List<Song> songs,
    AriamiPlaybackSnapshot snapshot,
  ) {
    _queue = PlaybackQueue(
      songs: songs,
      currentIndex: snapshot.currentIndex.clamp(0, songs.length - 1),
    );
    _oneShotQueuedSongs.clear();
    _shuffleService.reset();
    _sourceId = snapshot.sourceId;
    _isShuffleEnabled = snapshot.shuffle;
    if (snapshot.shuffle) {
      _shuffleService.restoreShuffled(
        originalQueue: [for (final i in snapshot.backingOrder) songs[i]],
        shuffledQueue: songs,
      );
    }
    _repeatMode = PlaybackManager._repeatModeFromConnect(snapshot.repeatMode);
  }

  GoogleCastDevice? _findCastDeviceByName(String normalizedName) {
    for (final d in _castService.devices) {
      if (d.friendlyName.trim().toLowerCase() == normalizedName) return d;
    }
    return null;
  }

  Future<void> _applyConnectSnapshotImpl(
    AriamiPlaybackSnapshot snapshot,
  ) async {
    _invalidateLocalPlayback(suspend: !snapshot.isPlaying);
    if (snapshot.queue.isEmpty) {
      await _clearQueueImpl();
      _sourceId = null;
      _isShuffleEnabled = snapshot.shuffle;
      _repeatMode = PlaybackManager._repeatModeFromConnect(snapshot.repeatMode);
      _notifyStateChanged();
      return;
    }

    final songs = snapshot.queue
        .map(_songFromConnectJson)
        .whereType<Song>()
        .toList(growable: false);
    if (songs.isEmpty) return;

    await _audioPlayer.pauseLocal();
    _invalidatePendingRestoreImpl('ariami-connect');
    _adoptConnectQueueState(songs, snapshot);
    _restoredPosition = Duration(milliseconds: snapshot.positionMs);
    _pendingUiPosition = _restoredPosition;

    if (snapshot.castDeviceName == null &&
        _castService.attachedToExistingPlayback) {
      await _castService.disconnect(stopCasting: false);
    }

    var preservedExistingCast = false;
    if (snapshot.castDeviceName case final castName?) {
      final targetName = castName.trim().toLowerCase();
      if (_castService.isConnected) {
        final sameReceiver =
            _castService.connectedDeviceName?.trim().toLowerCase() ==
                targetName;
        if (!sameReceiver || !_castService.attachedToExistingPlayback) {
          throw StateError(
            "Stop this phone's current Cast session before handing off.",
          );
        }
        preservedExistingCast = true;
      } else {
        var device = _findCastDeviceByName(targetName);
        if (device == null) {
          final wasDiscovering = _castService.isDiscoveryActive;
          if (!wasDiscovering) await _castService.startDiscovery();
          final deadline = DateTime.now().add(const Duration(seconds: 5));
          while (DateTime.now().isBefore(deadline) && device == null) {
            await Future.delayed(const Duration(milliseconds: 100));
            device = _findCastDeviceByName(targetName);
          }
          if (!wasDiscovering) unawaited(_castService.stopDiscovery());
        }
        if (device == null) {
          throw StateError('Could not find $castName for Cast handoff.');
        }
        await _castService.attachToExistingPlayback(device);
        preservedExistingCast = true;
      }
    }

    if (_castService.isConnected && !preservedExistingCast) {
      _castService.setDeviceVolume(snapshot.volume);
    }
    if (!preservedExistingCast) {
      await _playCurrentSongImpl(autoPlay: snapshot.isPlaying);
    }
    await _saveStateImpl();
    _notifyStateChanged();
  }

  Song? _songFromConnectJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    if (id == null || id.isEmpty) return null;
    final durationSeconds = (json['duration'] as num?)?.toInt() ??
        (((json['durationMs'] as num?)?.toInt() ?? 0) ~/ 1000);
    return Song(
      id: id,
      title: json['title'] as String? ?? 'Unknown Title',
      artist: json['artist'] as String? ?? 'Unknown Artist',
      album: json['album'] as String?,
      albumId: json['albumId'] as String?,
      albumArtist: json['albumArtist'] as String?,
      trackNumber: (json['trackNumber'] as num?)?.toInt(),
      discNumber: (json['discNumber'] as num?)?.toInt(),
      year: (json['year'] as num?)?.toInt(),
      genre: json['genre'] as String?,
      duration: Duration(seconds: durationSeconds),
      filePath: json['filePath'] as String? ?? '',
      fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      modifiedTime: DateTime.tryParse(json['modifiedTime'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      hasLyrics: json['hasLyrics'] as bool? ?? false,
      isInstrumental: json['isInstrumental'] as bool? ?? false,
    );
  }
}
