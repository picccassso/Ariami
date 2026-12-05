part of 'playback_manager.dart';

const _streamStartStallTimeout = Duration(seconds: 8);
const _minStreamStartGrace = Duration(seconds: 1);

extension _PlaybackManagerStreamingImpl on PlaybackManager {
  Future<void> _playCurrentSongImpl({
    bool autoPlay = true,
    bool restartStatsTracking = true,
    bool isResume = false,
    bool forceOfflineSource = false,
  }) async {
    if (autoPlay && _localPlaybackGuard.isSuspended) return;
    _pausedBySilence = false;

    final queuedSong = _queue.currentSong;
    if (queuedSong == null) return;

    final playGen = ++_playCurrentSongGeneration;
    final authGen = _localPlaybackGuard.generation;
    final queueIndex = _queue.currentIndex;
    bool isCurrent() =>
        playGen == _playCurrentSongGeneration &&
        _localPlaybackGuard.isCurrent(authGen) &&
        _connectRemote == null &&
        _queue.currentIndex == queueIndex &&
        _queue.currentSong?.id == queuedSong.id;
    _localPlaybackGuard.disarmCompletion();

    if (identical(queuedSong, _resumeSong)) {
      _resumeSong = null;
      _restoredPosition = _resumeSongPosition;
      _pendingUiPosition = _resumeSongPosition;
    }

    final song = await _resolveAlbumMetadata(queuedSong);
    if (!isCurrent()) return;
    _replaceQueuedSongMetadata(queuedSong, song);

    if (_castService.isConnected) {
      try {
        final casted = await _castService.syncFromPlayback(
          song: song,
          position: _restoredPosition ?? Duration.zero,
          isPlaying: autoPlay,
          force: true,
        );
        if (!isCurrent()) return;
        if (casted) {
          await _audioPlayer.pauseLocal();
          if (!isCurrent()) return;
          _enterCastNotificationMode(song, autoPlay);
          _restoredPosition = null;
          _pendingUiPosition = null;
          if (restartStatsTracking) {
            _statsService.onSongStarted(song, isResume: isResume);
          }
          ColorExtractionService().extractColorsForSong(song);
          _notifyStateChanged();
          return;
        }
      } catch (e) {
        if (!isCurrent()) return;
        debugPrint('[PlaybackManager] Cast sync failed, falling back: $e');
      }
    }

    try {
      final source = forceOfflineSource
          ? await _offlineService.getOfflineFallbackSource(song.id)
          : await _offlineService.getPlaybackSource(song.id);
      if (!isCurrent()) return;

      if (source == PlaybackSource.unavailable) {
        final nextIndex = await _findNextAvailableSongIndexImpl();
        if (!isCurrent()) return;
        if (nextIndex != null) {
          _queue.jumpToIndex(nextIndex);
          await _playCurrentSongImpl();
        } else {
          await _audioPlayer.stop();
          _notifyStateChanged();
        }
        return;
      }

      DateTime? offlineFallbackDeadline;
      StreamingQuality? quality;
      if (source == PlaybackSource.stream) {
        if (_connectionService.apiClient == null) {
          throw Exception('Not connected to server');
        }
        quality = _qualityService.getCurrentStreamingQuality();
        if (await _offlineService.getOfflineFallbackSource(song.id) !=
            PlaybackSource.unavailable) {
          offlineFallbackDeadline = DateTime.now().add(_streamStartStallTimeout);
        }
        if (!isCurrent()) return;
      }

      final ({String url, Uri? artworkUri}) media;
      try {
        final resolved = await _resolveTrackMedia(
          song,
          source,
          quality: quality,
          deadline: offlineFallbackDeadline,
        );
        if (!isCurrent()) return;
        if (resolved == null) {
          throw Exception(
            source == PlaybackSource.local
                ? 'Local file path not found for downloaded song'
                : 'Cached file path not found',
          );
        }
        media = resolved;
      } catch (e) {
        if (!isCurrent()) return;
        if (source == PlaybackSource.stream && offlineFallbackDeadline == null) {
          if (e is ApiException && e.isCode(ApiErrorCodes.songNotFound)) {
            await _skipUnplayableSong(
              song,
              autoPlay: autoPlay,
              restartStatsTracking: restartStatsTracking,
            );
            return;
          }
          rethrow;
        }
        if (source == PlaybackSource.stream) {
          await _fallBackToOfflineCopy(
            autoPlay: autoPlay,
            restartStatsTracking: restartStatsTracking,
            isResume: isResume,
          );
          return;
        }
        rethrow;
      }

      if (source == PlaybackSource.stream) {
        if (_qualityService.allowsSpeculativeMediaDownloads) {
          _cacheFullArtworkInBackground(song, media.artworkUri);
          _cacheSongInBackgroundImpl(song);
        }
        _warmNextStreamInBackgroundImpl(quality!);
      }

      final deferGapless = source == PlaybackSource.stream &&
          !_qualityService.allowsSpeculativeMediaDownloads;
      final upcoming = deferGapless
          ? null
          : await _resolveNextGaplessItem(song).timeout(
              _streamStartStallTimeout,
              onTimeout: () => null,
            );
      _deferredGaplessSongId =
          deferGapless && _gaplessPlayback.isEnabled ? song.id : null;

      try {
        if (!isCurrent()) return;
        final usePlay = autoPlay && _restoredPosition == null;
        await _capByDeadline(
          usePlay
              ? _audioPlayer.playSong(
                  song,
                  media.url,
                  artworkUri: media.artworkUri,
                  upcoming: upcoming,
                )
              : _audioPlayer.loadSong(
                  song,
                  media.url,
                  artworkUri: media.artworkUri,
                  upcoming: upcoming,
                ),
          offlineFallbackDeadline,
        );
        if (_restoredPosition != null) {
          if (!isCurrent()) return;
          await Future.delayed(const Duration(milliseconds: 500));
          if (!isCurrent()) return;
          await _audioPlayer.seekLocal(_restoredPosition!);
          if (!isCurrent()) return;
          _notifyStateChanged();
          if (autoPlay) {
            await _audioPlayer.resumeLocal();
            if (!isCurrent()) return;
          }
          _restoredPosition = null;
        }
      } on TimeoutException {
        if (!isCurrent()) return;
        if (offlineFallbackDeadline == null) rethrow;
        await _fallBackToOfflineCopy(
          autoPlay: autoPlay,
          restartStatsTracking: restartStatsTracking,
          isResume: isResume,
        );
        return;
      }

      if (!isCurrent()) return;
      _unplayableSkipStreak = 0;
      if (restartStatsTracking) {
        _statsService.onSongStarted(song, isResume: isResume);
      }
      ColorExtractionService().extractColorsForSong(song);
    } catch (e) {
      if (!isCurrent()) return;
      debugPrint('[PlaybackManager] Error in _playCurrentSong: $e');
      if (!(e is ApiException && e.isCode('MUSIC_UNAVAILABLE')) &&
          await _isSongGoneFromLibrary(song.id)) {
        if (!isCurrent()) return;
        await _skipUnplayableSong(
          song,
          autoPlay: autoPlay,
          restartStatsTracking: restartStatsTracking,
        );
        return;
      }
      rethrow;
    }
  }

  Future<({String url, Uri? artworkUri})?> _resolveTrackMedia(
    Song song,
    PlaybackSource source, {
    StreamingQuality? quality,
    DateTime? deadline,
  }) async {
    switch (source) {
      case PlaybackSource.local:
        final path = _offlineService.getLocalFilePath(song.id);
        return path == null
            ? null
            : (url: 'file://$path', artworkUri: await _cachedArtworkUri(song));
      case PlaybackSource.cached:
        final path = await _offlineService.getCachedFilePath(song.id);
        return path == null
            ? null
            : (url: 'file://$path', artworkUri: await _cachedArtworkUri(song));
      case PlaybackSource.stream:
        if (_connectionService.apiClient == null) return null;
        final url = await _capByDeadline(
          _getStreamUrlWithRetryImpl(
            song,
            quality ?? _qualityService.getCurrentStreamingQuality(),
          ),
          deadline,
        );
        return (url: url, artworkUri: _serverArtworkUri(song, url));
      case PlaybackSource.unavailable:
        return null;
    }
  }

  Future<Uri?> _cachedArtworkUri(Song song) async {
    final path = await _cacheManager.getArtworkPathWithFallback(
      song.albumId ?? 'song_${song.id}',
      song.albumId != null ? '${song.albumId}_thumb' : null,
    );
    return path != null ? Uri.file(path) : null;
  }

  Uri _serverArtworkUri(Song song, String audioUrl) {
    final baseUrl = _connectionService.apiClient!.baseUrl;
    var uri = Uri.parse(
      song.albumId != null
          ? '$baseUrl/artwork/${song.albumId}'
          : '$baseUrl/song-artwork/${song.id}',
    );
    if (_connectionService.isAuthenticated) {
      final token = Uri.tryParse(audioUrl)?.queryParameters['streamToken'];
      if (token != null && token.isNotEmpty) {
        uri = uri.replace(queryParameters: {'streamToken': token});
      }
    }
    return uri;
  }

  Future<bool> _isSongGoneFromLibrary(String songId) async {
    if (_offlineService.isOffline) return false;
    try {
      return await _libraryRepository.hasCompletedBootstrap() &&
          await _libraryRepository.getSongById(songId) == null;
    } catch (_) {
      return false;
    }
  }

  Future<void> _skipUnplayableSong(
    Song song, {
    required bool autoPlay,
    required bool restartStatsTracking,
  }) async {
    if (_localPlaybackGuard.isSuspended || _connectRemote != null) return;
    _unplayableSongController.add(song);
    _unplayableSkipStreak++;

    final int? nextIndex = _unplayableSkipStreak >= _queue.length
        ? null
        : _queue.hasNext
            ? _queue.currentIndex + 1
            : (_repeatMode == RepeatMode.all && _queue.length > 1 ? 0 : null);

    if (nextIndex == null) {
      _unplayableSkipStreak = 0;
      await _audioPlayer.stop();
      _notifyStateChanged();
      await _saveStateImpl();
      return;
    }

    _queue.jumpToIndex(nextIndex);
    _restoredPosition = null;
    _pendingUiPosition = null;
    _notifyStateChanged();
    await _playCurrentSongImpl(
      autoPlay: autoPlay,
      restartStatsTracking: restartStatsTracking,
    );
    _notifyStateChanged();
    await _saveStateImpl();
  }

  Future<T> _capByDeadline<T>(Future<T> future, DateTime? deadline) {
    if (deadline == null) return future;
    var remaining = deadline.difference(DateTime.now());
    if (remaining < _minStreamStartGrace) remaining = _minStreamStartGrace;
    return future.timeout(remaining);
  }

  Future<void> _fallBackToOfflineCopy({
    required bool autoPlay,
    required bool restartStatsTracking,
    required bool isResume,
  }) async {
    unawaited(_connectionService.verifyConnectionNow());
    await _playCurrentSongImpl(
      autoPlay: autoPlay,
      restartStatsTracking: restartStatsTracking,
      isResume: isResume,
      forceOfflineSource: true,
    );
  }

  Future<Song> _resolveAlbumMetadata(Song song) async {
    if (song.albumId == null || song.albumId!.trim().isEmpty) return song;
    if ((song.album?.trim().isNotEmpty ?? false) &&
        (song.albumArtist?.trim().isNotEmpty ?? false)) {
      return song;
    }
    final album = await AlbumMetadataResolver().resolve(song.albumId);
    if (album == null) return song;
    return song.copyWith(
      album: song.album?.trim().isNotEmpty == true ? song.album : album.title,
      albumArtist: song.albumArtist?.trim().isNotEmpty == true
          ? song.albumArtist
          : album.artist,
    );
  }

  void _replaceQueuedSongMetadata(Song expected, Song replacement) {
    if (identical(expected, replacement) ||
        _queue.currentSong?.id != expected.id ||
        _queue.currentIndex < 0 ||
        _queue.currentIndex >= _queue.length) {
      return;
    }
    final songs = List<Song>.from(_queue.songs);
    songs[_queue.currentIndex] = replacement;
    _queue = PlaybackQueue(songs: songs, currentIndex: _queue.currentIndex);
  }

  Future<int?> _resolveNextIndexForGapless() async {
    if (_queue.hasNext) return _findNextAvailableSongIndexImpl();
    if (_repeatMode == RepeatMode.all && _queue.length > 1) {
      return _findNextAvailableSongIndexFromImpl(0);
    }
    return null;
  }

  Future<GaplessPlaybackItem?> _resolveNextGaplessItem(
    Song expectedCurrent,
  ) async {
    if (!_gaplessPlayback.isEnabled ||
        _castService.isConnected ||
        _repeatMode == RepeatMode.one ||
        _queue.currentSong?.id != expectedCurrent.id) {
      return null;
    }
    final nextIndex = await _resolveNextIndexForGapless();
    if (nextIndex == null ||
        _queue.currentSong?.id != expectedCurrent.id ||
        nextIndex < 0 ||
        nextIndex >= _queue.length ||
        identical(_queue.songs[nextIndex], _resumeSong)) {
      return null;
    }
    try {
      final nextSong = await _resolveAlbumMetadata(_queue.songs[nextIndex]);
      final source = await _offlineService.getPlaybackSource(nextSong.id);
      final media = await _resolveTrackMedia(nextSong, source);
      if (media == null) return null;
      return GaplessPlaybackItem(
        song: nextSong,
        streamUrl: media.url,
        artworkUri: media.artworkUri,
      );
    } catch (e) {
      debugPrint('[PlaybackManager] Gapless prep failed: $e');
      return null;
    }
  }

  Future<void> _refreshGaplessQueueImpl() async {
    final generation = ++_gaplessRefreshGeneration;
    final current = _queue.currentSong;
    if (current == null ||
        _castService.isConnected ||
        _connectRemote != null ||
        _localPlaybackGuard.isSuspended) {
      return;
    }
    if (!_qualityService.allowsSpeculativeMediaDownloads &&
        !hasSpeculativeGaplessHeadroom(
          position: _audioPlayer.position,
          bufferedPosition: _audioPlayer.bufferedPosition,
          duration: _audioPlayer.duration,
        )) {
      _deferredGaplessSongId = current.id;
      return;
    }
    _deferredGaplessSongId = null;

    final upcoming = await _resolveNextGaplessItem(current);
    if (generation != _gaplessRefreshGeneration ||
        _queue.currentSong?.id != current.id) {
      return;
    }
    await _audioPlayer.setUpcomingGaplessItem(current, upcoming);
  }

  Future<void> _handleGaplessTransitionImpl(
    GaplessPlaybackTransition transition,
  ) async {
    final generation = _localPlaybackGuard.generation;
    if (_localPlaybackGuard.isSuspended ||
        _connectRemote != null ||
        _isHandlingGaplessTransition ||
        !_gaplessPlayback.isEnabled ||
        _castService.isConnected ||
        _queue.currentSong?.id != transition.previousSong.id) {
      return;
    }

    final nextIndex = await _resolveNextIndexForGapless();
    if (!_localPlaybackGuard.isCurrent(generation)) return;
    if (nextIndex == null ||
        nextIndex < 0 ||
        nextIndex >= _queue.length ||
        _queue.songs[nextIndex].id != transition.currentSong.id) {
      if (_queue.currentSong?.id == transition.previousSong.id) {
        await _skipNextImpl(completedNaturally: true);
      }
      return;
    }

    _isHandlingGaplessTransition = true;
    try {
      final prevIdx = _queue.currentIndex;
      final prevSong = _queue.currentSong;
      final nextSong = await _resolveAlbumMetadata(transition.currentSong);
      if (!_localPlaybackGuard.isCurrent(generation)) return;

      final stopStats = _statsService.onSongStopped(completedNaturally: true);
      _queue.jumpToIndex(nextIndex);
      _replaceQueuedSongMetadata(_queue.currentSong!, nextSong);
      _consumeOneShotQueueItem(prevIdx, prevSong);
      _restoredPosition = null;
      _pendingUiPosition = null;
      _notifyStateChanged();

      await stopStats;
      if (!_localPlaybackGuard.isCurrent(generation)) return;
      _statsService.onSongStarted(nextSong);
      ColorExtractionService().extractColorsForSong(nextSong);
      await _saveStateImpl();
      await _refreshGaplessQueueImpl();
    } catch (e) {
      debugPrint('[PlaybackManager] Gapless transition failed: $e');
    } finally {
      _isHandlingGaplessTransition = false;
    }
  }

  void _cacheSongInBackgroundImpl(Song song) async {
    final apiClient = _connectionService.apiClient;
    if (apiClient == null || !_qualityService.allowsSpeculativeMediaDownloads) {
      return;
    }
    final q = _qualityService.getDownloadQuality();
    final String url;
    if (_connectionService.isAuthenticated) {
      try {
        final ticket = await apiClient.getStreamTicket(
          song.id,
          quality: q != StreamingQuality.high ? q.toApiParam() : null,
        );
        url = apiClient.getDownloadUrlWithToken(
          song.id,
          ticket.streamToken,
          quality: q,
        );
      } catch (_) {
        return;
      }
    } else {
      url = _qualityService
          .getDownloadUrlWithQuality(apiClient.getDownloadUrl(song.id));
    }
    unawaited(_cacheManager.cacheSong(song.id, url).catchError((_) => false));
  }

  void _cacheFullArtworkInBackground(Song song, Uri? artworkUri) {
    if (artworkUri == null) return;
    unawaited(
      _cacheManager
          .cacheArtwork(
            song.albumId ?? 'song_${song.id}',
            artworkUri.toString(),
            priority: MediaRequestPriority.nearby,
          )
          .catchError((_) => null),
    );
  }

  Future<String> _getStreamUrlWithRetryImpl(
    Song song,
    StreamingQuality quality,
  ) async {
    final apiClient = _connectionService.apiClient!;
    if (!_connectionService.isAuthenticated) {
      return apiClient.getStreamUrlWithQuality(song.id, quality);
    }
    final qualityParam =
        quality != StreamingQuality.high ? quality.toApiParam() : null;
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

  void _warmNextStreamInBackgroundImpl(StreamingQuality quality) {
    final nextSong = _queue.nextSong;
    final apiClient = _connectionService.apiClient;
    if (nextSong == null ||
        apiClient == null ||
        !_connectionService.isAuthenticated) {
      return;
    }
    final qualityParam =
        quality != StreamingQuality.high ? quality.toApiParam() : null;
    final key = '${nextSong.id}:${qualityParam ?? 'high'}';
    if (_lastWarmupKey == key) return;
    _lastWarmupKey = key;

    unawaited(() async {
      try {
        if (await _offlineService.getPlaybackSource(nextSong.id) !=
            PlaybackSource.stream) {
          return;
        }
        await apiClient.warmStreams([nextSong.id], quality: qualityParam);
      } catch (_) {}
    }());
  }
}
