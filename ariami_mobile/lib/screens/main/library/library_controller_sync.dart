part of 'library_controller.dart';

extension _LibraryControllerSync on LibraryController {
  void _onCurationServiceChanged() {
    if (!_offlineService.isOfflineModeEnabled && hasRawCatalog) {
      _applyFilteredOnlineState();
      return;
    }
    _notifyListeners();
  }

  void _setupStreamListeners() {
    _offlineSubscription = _offlineService.offlineModeStream.listen((_) {
      unawaited(_loadLibrary(background: true));
    });
    _connectionSubscription =
        _connectionService.connectionStateStream.listen((isConnected) {
      if (!isConnected) return;
      unawaited(LibraryCurationService().loadFromServer());
      unawaited(_loadLibrary(background: true));
      unawaited(_loadDownloadedSongs());
      unawaited(_loadServerPlaylistEditsIfConnected());
      unawaited(ArtistImageService().loadArtistImages());
    });
    _cacheSubscription = _cacheManager.cacheUpdateStream.listen((event) {
      if (event.affectsSongCache) _scheduleCachedSongsRefresh();
    });
    _downloadSubscription =
        _downloadManager.queueStream.listen(_scheduleDownloadedSongsRefresh);
    _webSocketSubscription =
        _connectionService.webSocketMessages.listen(_handleWebSocketMessage);
  }

  void _handleWebSocketMessage(WsMessage message) {
    switch (message.type) {
      case WsMessageType.pinsChanged:
        unawaited(_loadPinnedItems());
      case WsMessageType.playlistEditsChanged:
        unawaited(_loadServerPlaylistEditsIfConnected());
      case WsMessageType.artistImagesChanged:
        unawaited(ArtistImageService().loadArtistImages());
      case WsMessageType.curationChanged || WsMessageType.hiddenChanged:
        unawaited(LibraryCurationService().loadFromServer());
      case WsMessageType.syncTokenAdvanced:
        final token = _parseLatestToken(message.data?['latestToken']);
        unawaited(_handleSyncTokenAdvanced(token));
      default:
        break;
    }
  }

  Future<void> _loadServerPlaylistEditsIfConnected() async {
    if (!_connectionService.isConnected ||
        !_connectionService.isAuthenticated ||
        _connectionService.apiClient == null) {
      return;
    }
    try {
      await _playlistService.loadServerPlaylistEdits();
    } catch (error) {
      debugPrint('[LibraryController] Failed to load playlist edits: $error');
    }
  }

  Future<void> _handleSyncTokenAdvanced(int latestToken) async {
    if (latestToken > 0 && latestToken <= _lastHandledSyncToken) return;
    if (await _refreshFromSyncToken(latestToken) && latestToken > 0) {
      _lastHandledSyncToken = latestToken;
    }
  }

  int _parseLatestToken(dynamic value) => switch (value) {
        final int v => v,
        final num v => v.toInt(),
        final String v => int.tryParse(v) ?? 0,
        _ => 0,
      };

  Future<bool> _refreshFromSyncToken(int latestToken) async {
    if (_isLibraryLoadInFlight) {
      _pendingBackgroundReload = true;
      return false;
    }
    if (latestToken > 0) {
      for (var i = 0; i < 10; i++) {
        final applied = await _connectionService.libraryReadFacade
            .getActiveLastAppliedToken();
        if (applied != null && applied >= latestToken) break;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
    await _loadLibrary(background: true);
    return true;
  }

  void _scheduleDurationRetry() {
    if (_durationRetryCount >= LibraryController._maxDurationRetries) return;
    _durationRetryTimer?.cancel();
    _durationRetryTimer = Timer(LibraryController._durationRetryDelay, () {
      if (!_durationsPending ||
          _isLibraryLoadInFlight ||
          _durationRetryCount >= LibraryController._maxDurationRetries) {
        return;
      }
      _durationRetryCount++;
      unawaited(_loadLibrary(background: true));
    });
  }

  void _clearDurationRetries() {
    _durationsPending = false;
    _durationRetryCount = 0;
    _durationRetryTimer?.cancel();
    _durationRetryTimer = null;
  }
}
