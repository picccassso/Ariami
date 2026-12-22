part of 'library_controller.dart';

extension _LibraryControllerLoading on LibraryController {
  Future<LibraryRefreshOutcome> _refreshLibrary() async {
    if (_offlineService.isManualOfflineModeEnabled) {
      final outcome = await reconnectFromManualOffline(
        offline: _offlineService,
        connection: _connectionService,
      );
      await Future.wait([
        _loadLibrary(background: true),
        _loadServerPlaylistEditsIfConnected(),
      ]);
      return switch (outcome) {
        ManualOfflineReconnectOutcome.success => LibraryRefreshOutcome.ok,
        ManualOfflineReconnectOutcome.authFailure =>
          LibraryRefreshOutcome.showSessionExpiredSnack,
        ManualOfflineReconnectOutcome.networkFailure =>
          LibraryRefreshOutcome.showManualReconnectFailedSnack,
      };
    }

    if (_offlineService.isOfflineModeEnabled ||
        !_connectionService.isConnected ||
        _connectionService.apiClient == null) {
      final restored = await _connectionService.tryRestoreConnection();
      if (!restored) {
        await _loadLibrary(background: true);
        if (!_connectionService.hasServerInfo) {
          return LibraryRefreshOutcome.navigateToWelcomeScreen;
        }
        if (_connectionService.didLastRestoreFailForAuth) {
          return LibraryRefreshOutcome.showSessionExpiredSnack;
        }
        return LibraryRefreshOutcome.ok;
      }
    }

    final isOnline =
        !_offlineService.isOfflineModeEnabled && _connectionService.isConnected;
    if (isOnline && _connectionService.apiClient != null) {
      try {
        await _connectionService.librarySyncEngine.syncNow();
      } catch (_) {}
    }

    await Future.wait([
      _loadLibrary(background: true),
      _loadServerPlaylistEditsIfConnected(),
    ]);

    if (isOnline) {
      final health = await _connectionService.librarySyncEngine.getSyncHealth();
      if (health.hasSyncFailure) return LibraryRefreshOutcome.showSyncFailedSnack;
    }
    return LibraryRefreshOutcome.ok;
  }

  Future<void> _enterOfflineDownloadMode(bool hasExistingContent) async {
    _clearDurationRetries();
    if (hasExistingContent) _pendingScrollRestore = true;
    await _loadDownloadedSongs();
    _buildLibraryFromDownloads();
    await _loadDownloadedSongs();
    _updateState(_state.copyWith(
      isLoading: false,
      isRefreshing: false,
      clearError: true,
      clearSyncWarning: true,
      showDownloadedOnly: true,
    ));
  }

  Future<void> _loadLibrary({bool background = false}) async {
    if (_isLibraryLoadInFlight) {
      _pendingBackgroundReload = true;
      return;
    }

    libraryLoadAttemptsForTest++;
    final hasExistingContent = _state.albums.isNotEmpty ||
        _state.songs.isNotEmpty ||
        _state.offlineSongs.isNotEmpty;
    final useFullScreenLoader = !background && !hasExistingContent;

    _isLibraryLoadInFlight = true;
    try {
      if (_offlineService.isOfflineModeEnabled) {
        await _enterOfflineDownloadMode(hasExistingContent);
        return;
      }

      if (_connectionService.apiClient == null) {
        if (await _connectionService.libraryReadFacade
            .hasCompletedBootstrap()) {
          await _loadLibraryFromFacade();
          return;
        }
        _clearDurationRetries();
        _updateState(_state.copyWith(
          isLoading: false,
          isRefreshing: false,
          errorMessage: 'Not connected to server',
        ));
        return;
      }

      _updateState(_state.copyWith(
        isLoading: useFullScreenLoader,
        isRefreshing: !useFullScreenLoader,
        clearError: true,
      ));
      await _loadLibraryFromFacade();
    } catch (e) {
      final msg = e.toString();
      final isNetworkError = msg.contains('Network error') ||
          msg.contains('TimeoutException') ||
          msg.contains('SocketException');
      if (isNetworkError && background && hasExistingContent) {
        _clearDurationRetries();
        _updateState(_state.copyWith(
          isLoading: false,
          isRefreshing: false,
          syncWarningMessage: 'Library sync failed. Showing cached data.',
        ));
      } else if (isNetworkError) {
        await _enterOfflineDownloadMode(hasExistingContent);
      } else {
        _clearDurationRetries();
        _updateState(_state.copyWith(
          isLoading: false,
          isRefreshing: false,
          errorMessage: 'Failed to load library: $e',
        ));
      }
    } finally {
      await _completeLibraryLoad();
    }
  }

  Future<void> _completeLibraryLoad() async {
    _isLibraryLoadInFlight = false;
    if (_pendingBackgroundReload) {
      _pendingBackgroundReload = false;
      unawaited(_loadLibrary(background: true));
      return;
    }
    if (_state.syncWarningMessage == null ||
        _offlineService.isOfflineModeEnabled ||
        _connectionService.apiClient == null) {
      return;
    }
    try {
      final health = await _connectionService.librarySyncEngine.getSyncHealth();
      if (!health.isPartialRead && !health.hasSyncFailure) {
        _updateState(
          _state.copyWith(clearSyncWarning: true, isRefreshing: false),
        );
      }
    } catch (_) {}
  }

  Future<void> _loadLibraryFromFacade() async {
    final library =
        await _connectionService.libraryReadFacade.getLibraryBundle();
    await _applyLibraryBundle(library);
  }

  Future<void> _applyLibraryBundle(LibraryReadBundle library) async {
    final hasExisting = _state.albums.isNotEmpty || _state.songs.isNotEmpty;
    if (library.isPartialRead && _hasLoadedOnlineLibrary && hasExisting) {
      _updateState(_state.copyWith(
        isLoading: false,
        isRefreshing: false,
        syncWarningMessage: _buildSyncWarningMessage(library),
      ));
      return;
    }

    final isAuthoritative = !library.isPartialRead;
    if (!LibraryCurationService().isLoaded &&
        _connectionService.apiClient != null) {
      await LibraryCurationService().loadFromServer();
    }

    _rawOnlineAlbums = library.albums;
    _rawOnlineSongs = library.songs;
    _rawOnlineServerPlaylists = library.serverPlaylists;
    _rawOnlineGenreIndex = library.genreIndex;
    _rawDurationsReady = library.durationsReady;
    _rawSyncWarningMessage = _buildSyncWarningMessage(library);
    _rawCatalogRevision++;

    if (isAuthoritative) {
      final validSongIds = {for (final s in library.songs) s.id};
      final validAlbumIds = {for (final a in library.albums) a.id};
      _playlistService.updateServerPlaylists(
        LibraryCurationService().filter.filterPlaylists(
              library.serverPlaylists,
              idOf: (p) => p.id,
            ),
      );
      await _downloadManager.pruneOrphanedIncompleteDownloads(
        validSongIds,
        isAuthoritativeLibrary: true,
      );
      await _downloadManager.relinkOrphanedCompletedDownloads(
        librarySongs: library.songs,
        libraryAlbums: library.albums,
      );
      final albumIdRemap = await _downloadManager.migrateDownloadAlbumIds(
        librarySongs: library.songs,
        libraryAlbums: library.albums,
      );
      await _remapAlbumPreferenceKeys(albumIdRemap);
      await _downloadManager.refreshDownloadAlbumMetadata(
        libraryAlbums: [
          ..._state.albums.where((a) => !_state.isOfflineCopyAlbum(a.id)),
          ...library.albums,
        ],
        librarySongs: library.songs,
      );
      await _offlineCopyService.reconcileAlbums(
        tasks: _downloadManager.queue,
        serverSongIds: validSongIds,
        serverAlbumIds: validAlbumIds,
      );
      _hasLoadedOnlineLibrary = true;
    }

    _applyFilteredOnlineState(isLoadingComplete: true);

    if (library.durationsReady) {
      _clearDurationRetries();
    } else {
      _durationsPending = true;
      _scheduleDurationRetry();
    }

    if (isAuthoritative) {
      await _playlistService.remapPlaylistSongIds(library.songs);
      await _statsService.remapStaleStatIdsFromLibrary(library.songs);
      await AlbumMetadataRepairMigration().run(library: library);
      await _playlistService.rehydrateSongMetadataFromLibrary(library.songs);
    }
    await _loadDownloadedSongs();
  }

  void _applyFilteredOnlineState({bool isLoadingComplete = false}) {
    final filter = LibraryCurationService().filter;
    final albumArtistById = {for (final a in _rawOnlineAlbums) a.id: a.artist};
    final visibleAlbums = filter.filterAlbums(
      _rawOnlineAlbums,
      idOf: (a) => a.id,
      artistOf: (a) => a.artist,
    );
    final visibleSongs = filter.filterSongs(
      _rawOnlineSongs,
      idOf: (s) => s.id,
      artistOf: (s) => s.artist,
      albumIdOf: (s) => s.albumId,
      albumArtistOf: (s) =>
          s.albumId != null ? albumArtistById[s.albumId!] : null,
    );
    _playlistService.updateServerPlaylists(
      filter.filterPlaylists(_rawOnlineServerPlaylists, idOf: (p) => p.id),
    );

    final retainedGenreIndex = _buildDownloadGenreIndex(
      _downloadManager.queue.where(
        (t) =>
            t.status == DownloadStatus.completed &&
            t.albumId != null &&
            _offlineCopyService.isRetainedAlbum(t.albumId!),
      ),
    );
    final genreIndex = LibraryGenreIndex.merge([
      _filterGenreIndex(
        _rawOnlineGenreIndex,
        {for (final a in visibleAlbums) a.id},
      ),
      retainedGenreIndex,
    ]);
    final selectedGenre = _state.genreFilter;
    final keepGenre =
        selectedGenre != null && genreIndex.genreAlbums.containsKey(selectedGenre);

    _updateState(_state.copyWith(
      albums: [...visibleAlbums, ..._buildRetainedOfflineAlbums()],
      songs: visibleSongs,
      offlineCopySongs: _buildRetainedOfflineSongs(),
      genreIndex: genreIndex,
      genreFilter: keepGenre ? selectedGenre : null,
      clearGenreFilter: !keepGenre,
      offlineCopyAlbumIds: _offlineCopyService.retainedAlbumIds,
      isOfflineMode: false,
      isLoading: isLoadingComplete ? false : _state.isLoading,
      isRefreshing: isLoadingComplete ? false : _state.isRefreshing,
      showDownloadedOnly: false,
      syncWarningMessage: _rawSyncWarningMessage,
      clearSyncWarning: _rawSyncWarningMessage == null && _rawDurationsReady,
    ));
  }

  LibraryGenreIndex _filterGenreIndex(
    LibraryGenreIndex raw,
    Set<String> visibleAlbumIds,
  ) {
    if (raw.genres.isEmpty ||
        visibleAlbumIds.length == _rawOnlineAlbums.length) {
      return raw;
    }
    final albumGenres = {
      for (final id in visibleAlbumIds)
        if (raw.albumGenres[id] case final g? when g.isNotEmpty) id: g,
    };
    final genreAlbums = <String, Set<String>>{};
    for (final e in raw.genreAlbums.entries) {
      final subset = e.value.where(visibleAlbumIds.contains).toSet();
      if (subset.isNotEmpty) genreAlbums[e.key] = subset;
    }
    final genres = genreAlbums.keys.toList()
      ..sort((a, b) {
        final cmp = genreAlbums[b]!.length.compareTo(genreAlbums[a]!.length);
        return cmp != 0 ? cmp : a.compareTo(b);
      });
    return LibraryGenreIndex(
      albumGenres: albumGenres,
      genreAlbums: genreAlbums,
      genres: genres,
    );
  }

  String? _buildSyncWarningMessage(LibraryReadBundle library) {
    if (library.syncHealth?.hasSyncFailure == true) {
      return 'Library sync failed. Showing cached data.';
    }
    if (library.isPartialRead) {
      return 'Library sync is still in progress. Some content may be missing.';
    }
    return null;
  }
}
