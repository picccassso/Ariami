part of '../library_manager.dart';

extension _LibraryManagerScanningPart on LibraryManager {
  void _resetDurationsForRescan() {
    _durationsReady = true;
    _durationCache.clear();
  }

  void _startWatchingFolder(String folderPath) {
    if (_watchedFolderPath == folderPath && _folderChangeSubscription != null) {
      return;
    }

    _stopWatchingFolder();
    _folderChangeSubscription = _folderWatcher.changes.listen(
      (changes) {
        _folderChangePipeline = _folderChangePipeline
            .then((_) => _handleBatchedFileChanges(changes))
            .catchError((error, stackTrace) {
          print(
              '[LibraryManager] WARNING: Folder change pipeline error: $error');
          print('[LibraryManager] Folder change stack trace: $stackTrace');
        });
      },
      onError: (error) {
        print('[LibraryManager] ERROR: Folder watcher stream error: $error');
      },
    );
    _folderWatcher.startWatching(folderPath);
    _watchedFolderPath = folderPath;
  }

  void _stopWatchingFolder() {
    _folderChangeSubscription?.cancel();
    _folderChangeSubscription = null;
    _folderWatcher.stopWatching();
    _watchedFolderPath = null;
  }

  Future<void> _handleBatchedFileChanges(List<FileChange> changes) async {
    final currentLibrary = _library;
    if (currentLibrary == null || changes.isEmpty) {
      return;
    }

    if (_isScanning) {
      return;
    }

    try {
      final folderPath = _configuredFolderPath;
      if (folderPath != null) {
        try {
          await _checkStorage(folderPath,
              samplePaths: changes
                  .where((change) => change.type != FileChangeType.removed)
                  .map((change) => change.path)
                  .followedBy(_songPathById.values));
        } catch (_) {
          _musicAvailability = MusicAvailability.unavailable;
          _stopWatchingFolder();
          return;
        }
      }
      if (_isScanning ||
          !identical(_library, currentLibrary) ||
          _musicAvailability.needsAttention) return;
      final update =
          await _changeProcessor.processChanges(changes, currentLibrary);
      if (update.isEmpty) {
        return;
      }

      final updatedLibrary = await _changeProcessor.applyUpdates(
        update,
        currentLibrary,
        sourceChanges: changes,
      );
      if (updatedLibrary.totalSongs == 0 && currentLibrary.totalSongs > 0) {
        _musicAvailability = MusicAvailability.unavailable;
        _stopWatchingFolder();
        return;
      }
      _library = updatedLibrary;
      _rebuildSongIndexes();
      _lastScanTime = DateTime.now();
      _durationsReady = true;
      _durationCache.clear();

      await _writeCatalogBatchForChanges(
        update: update,
        previousLibrary: currentLibrary,
        updatedLibrary: updatedLibrary,
      );

      await _updateMetadataCacheForIncrementalChanges(
        update: update,
        sourceChanges: changes,
      );

      print('[LibraryManager] Applied file-change batch '
          '(added: ${update.addedSongIds.length}, '
          'removed: ${update.removedSongIds.length}, '
          'modified: ${update.modifiedSongIds.length}, '
          'affectedAlbums: ${update.affectedAlbumIds.length}, '
          'latestToken: $_latestCatalogToken)');

      _notifyScanComplete();
      _scheduleBackgroundThumbnailPrecompute(
        albumIds: update.affectedAlbumIds,
        songIds: update.addedSongIds.followedBy(update.modifiedSongIds).where(
              (id) => _songAlbumIdById[id] == null,
            ),
      );
    } catch (e, stackTrace) {
      print('[LibraryManager] ERROR applying file-change batch: $e');
      print('[LibraryManager] File-change stack trace: $stackTrace');
    }
  }

  Future<void> _scanMusicFolderImpl(
    String folderPath, {
    void Function(String stage, String message, double percentage)? onProgress,
    bool isAutomaticRetry = false,
  }) async {
    if (_isScanning) {
      print('[LibraryManager] Scan already in progress');
      return;
    }

    if (!isAutomaticRetry) {
      _scanFailedAttemptCount = 0;
    }
    _monitorMusicFolder(folderPath);
    final generation = ++_scanGeneration;
    _isScanning = true;
    _scanProgress = 0.0;
    _scanStage = 'collecting';
    _scanStatusMessage = 'Scanning media library...';
    if (!_musicAvailability.needsAttention) {
      _musicAvailability = MusicAvailability.checking;
    }
    print(
        '[LibraryManager] Starting library scan (background isolate): $folderPath');

    try {
      Map<String, Map<String, dynamic>>? cacheData;
      if (_metadataCache != null) {
        await _metadataCache!.load();
        cacheData = _metadataCache!.exportForIsolate();
        // Release the main-isolate copy while the scanner isolate runs.
        _metadataCache!.unload();
        print('[LibraryManager] Loaded ${cacheData.length} cached entries');
      }

      try {
        await _checkStorage(folderPath);
      } catch (error) {
        if (generation == _scanGeneration) {
          _unavailableProbePaths
            ..clear()
            ..add(folderPath);
          _musicAvailability = MusicAvailability.unavailable;
          _scanFailedAttemptCount = 0;
          _stopWatchingFolder();
          _rescheduleAvailabilityTimer();
          print('[LibraryManager] Music folder is unavailable: $error');
        }
        return;
      }
      if (generation != _scanGeneration) return;

      // Playlist-suggestion decisions cross into the isolate as plain data:
      // approved folders scan exactly like [PLAYLIST] folders, ignored
      // folders are never suggested again.
      var approvedPlaylistFolders = const <String>[];
      var ignoredSuggestionFolders = const <String>[];
      final decisionStore = _playlistDecisionStore;
      if (decisionStore != null) {
        await decisionStore.ensureLoaded();
        approvedPlaylistFolders =
            decisionStore.importedFolderPaths.toList(growable: false);
        ignoredSuggestionFolders =
            decisionStore.ignoredFolderPaths.toList(growable: false);
      }

      final scannerOverride = _scannerOverrideForTesting;
      final result = scannerOverride != null
          ? await scannerOverride(folderPath)
          : await LibraryScannerIsolate.scan(
              folderPath,
              onProgress: (progress) {
                final message = progress.message ?? 'Scanning media library...';
                _scanStage = progress.stage;
                _scanProgress =
                    (progress.percentage.clamp(0, 100) / 100).toDouble();
                _scanStatusMessage = message;
                print('[LibraryManager] [${progress.stage}] $message '
                    '(${progress.percentage.toStringAsFixed(1)}%)');
                onProgress?.call(progress.stage, message, progress.percentage);
              },
              cacheData: cacheData,
              approvedPlaylistFolderPaths: approvedPlaylistFolders,
              ignoredSuggestionFolderPaths: ignoredSuggestionFolders,
            );

      if (generation != _scanGeneration) return;
      if (result.library != null) {
        _latestScanDiagnostics = result.scanDiagnostics;
        _latestScannedFileCount = result.scannedFileCount;
        final hadMusic = _songPathById.values
                .any((file) => path.isWithin(folderPath, file)) ||
            (cacheData?.keys.any((file) => path.isWithin(folderPath, file)) ??
                false);
        final unreadableDirectories = result.scanDiagnostics.failedFiles
            .where(
                (failure) => failure.reason.startsWith('directory unreadable:'))
            .toList(growable: false);
        final knownSongPaths = <String>{
          ..._songPathById.values,
          ...?cacheData?.keys,
        };
        final unreadableKnownMusic = unreadableDirectories.any((failure) {
          final failedDirectory = path.normalize(failure.path);
          return knownSongPaths.any((songPath) {
            final normalizedSong = path.normalize(songPath);
            return normalizedSong == failedDirectory ||
                path.isWithin(failedDirectory, normalizedSong);
          });
        });
        if (unreadableDirectories.isNotEmpty) {
          for (final failure in unreadableDirectories) {
            print('[LibraryManager] WARNING: ${failure.path}: '
                '${failure.reason}');
          }
        }
        // An empty mount or incomplete traversal must never publish deletions
        // or overwrite known music. An unrelated unreadable subtree is kept
        // in scan diagnostics but does not make the entire library unusable.
        if (unreadableKnownMusic ||
            (result.library!.totalSongs == 0 && hadMusic)) {
          _unavailableProbePaths
            ..clear()
            ..addAll(unreadableDirectories.map((failure) => failure.path));
          _musicAvailability = MusicAvailability.unavailable;
          _scanFailedAttemptCount = 0;
          _stopWatchingFolder();
          _rescheduleAvailabilityTimer();
          print('[LibraryManager] Music storage validation failed; retaining '
              'the saved library until the affected path is readable');
          return;
        }
        try {
          await _checkStorage(folderPath,
              samplePaths: result.library!.albums.values
                  .expand((album) => album.songs)
                  .followedBy(result.library!.standaloneSongs)
                  .map((song) => song.filePath));
        } catch (error) {
          if (generation != _scanGeneration) return;
          _musicAvailability = MusicAvailability.unavailable;
          _scanFailedAttemptCount = 0;
          _stopWatchingFolder();
          _rescheduleAvailabilityTimer();
          print('[LibraryManager] Music file validation failed: $error');
          return;
        }
        if (generation != _scanGeneration) return;
        _unavailableProbePaths.clear();
        _library = result.library;
        _lastScannedFolderPath = folderPath;
        _rebuildSongIndexes();
        _lastScanTime = DateTime.now();
        _resetDurationsForRescan();

        _scanStage = 'finalizing';
        _scanProgress = 0.96;
        _scanStatusMessage = 'Saving library catalog...';
        onProgress?.call('finalizing', _scanStatusMessage, 96.0);

        if (_metadataCache != null && result.updatedCache != null) {
          _metadataCache!.importFromIsolate(result.updatedCache!);
          await _metadataCache!.save();
          _metadataCache!.unload();
          print(
              '[LibraryManager] Cache stats: ${result.cacheHits} hits, ${result.cacheMisses} extractions');
        }

        print('[LibraryManager] Library scan complete!');
        print('[LibraryManager] Albums: ${_library!.totalAlbums}');
        print(
            '[LibraryManager] Standalone songs: ${_library!.standaloneSongs.length}');
        print('[LibraryManager] Folder playlists: ${_library!.totalPlaylists}');
        print('[LibraryManager] Total songs: ${_library!.totalSongs}');
        final autoImported = result.scanDiagnostics.autoImportedPlaylistFolders;
        if (autoImported.isNotEmpty) {
          print('[LibraryManager] Auto-imported playlist folders: '
              '${autoImported.map((s) => s.name).join(', ')}');
        }

        await _writeCatalogSnapshot();

        _musicAvailability = _library!.totalSongs == 0
            ? MusicAvailability.empty
            : MusicAvailability.ready;
        _scanFailedAttemptCount = 0;
        _rescheduleAvailabilityTimer();
        // Reattach even when a returning mount uses the same path.
        _stopWatchingFolder();
        _startWatchingFolder(folderPath);

        _scanStage = 'complete';
        _scanProgress = 1.0;
        _scanStatusMessage = 'Scan complete!';
        onProgress?.call('complete', _scanStatusMessage, 100.0);

        _notifyScanComplete();
        _scheduleBackgroundThumbnailPrecompute();
      } else {
        _musicAvailability = MusicAvailability.scanFailed;
        _scanFailedAttemptCount++;
        _stopWatchingFolder();
        _rescheduleAvailabilityTimer();
        print('[LibraryManager] Scan failed; retaining saved library');
      }
    } catch (e, stackTrace) {
      print('[LibraryManager] ERROR during scan: $e');
      print('[LibraryManager] Stack trace: $stackTrace');
      if (generation == _scanGeneration) {
        _musicAvailability = MusicAvailability.scanFailed;
        _scanFailedAttemptCount++;
        _stopWatchingFolder();
        _rescheduleAvailabilityTimer();
      }
      rethrow;
    } finally {
      _isScanning = false;
    }
  }

  void _clearImpl() {
    stopMusicAvailabilityMonitoring();
    _configuredFolderPath = null;
    _musicAvailability = MusicAvailability.unknown;
    _scanFailedAttemptCount = 0;
    _defaultAvailabilityProbeInterval =
        LibraryManager._initialAvailabilityProbeInterval;
    _scanFailedBackoffDelays = LibraryManager._initialScanFailedBackoffDelays;
    _scannerOverrideForTesting = null;
    _unavailableProbePaths.clear();
    _stopWatchingFolder();
    _library = null;
    _rebuildSongIndexes();
    _lastScanTime = null;
    _lastScannedFolderPath = null;
    _latestScanDiagnostics = const ScanDiagnostics();
    _latestScannedFileCount = 0;
    _artworkCache.clear();
    _thumbnailPrecomputeGeneration++;
    _durationCache.clear();
    _songArtworkCache.clear();
    _lyricsCache.clear();
    _durationsReady = false;
    _catalogDatabase?.close();
    _catalogDatabase = null;
    _catalogWriter = null;
    _latestCatalogToken = 0;
    print('[LibraryManager] Library cleared');
  }

  Future<void> _updateMetadataCacheForIncrementalChanges({
    required LibraryUpdate update,
    required List<FileChange> sourceChanges,
  }) async {
    final metadataCache = _metadataCache;
    if (metadataCache == null || update.isEmpty) {
      return;
    }

    await metadataCache.ensureLoaded();
    var changed = false;

    for (final entry in update.extractedMetadata.entries) {
      await metadataCache.upsert(entry.key, entry.value);
      changed = true;
    }

    final removedPaths = <String>{};
    for (final change in sourceChanges) {
      switch (change.type) {
        case FileChangeType.removed:
          removedPaths.add(change.path);
          break;
        case FileChangeType.renamed:
          if (change.oldPath != null) {
            removedPaths.add(change.oldPath!);
          }
          break;
        case FileChangeType.added:
        case FileChangeType.modified:
          break;
      }
    }

    for (final removedPath in removedPaths) {
      metadataCache.remove(removedPath);
      changed = true;
    }

    if (changed) {
      await metadataCache.save();
    }
    metadataCache.unload();
  }
}
