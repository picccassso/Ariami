part of '../library_manager.dart';

extension _LibraryManagerAvailabilityPart on LibraryManager {
  Duration get _currentAvailabilityProbeDelay {
    if (_musicAvailability != MusicAvailability.scanFailed ||
        _scanFailedAttemptCount <= 0) {
      return _defaultAvailabilityProbeInterval;
    }
    final index = (_scanFailedAttemptCount - 1)
        .clamp(0, _scanFailedBackoffDelays.length - 1);
    return _scanFailedBackoffDelays[index];
  }

  void _monitorMusicFolder(String folderPath) {
    _configuredFolderPath = folderPath;
    _monitoringAvailability = true;
    _availabilityTimer ??= _createAvailabilityTimer();
  }

  void _rescheduleAvailabilityTimer() {
    if (!_monitoringAvailability || _configuredFolderPath == null) return;
    _availabilityTimer?.cancel();
    _availabilityTimer = _createAvailabilityTimer();
  }

  Timer _createAvailabilityTimer() {
    return Timer(_currentAvailabilityProbeDelay, () {
      _availabilityTimer = null;
      if (!_monitoringAvailability) return;
      unawaited(_checkMusicAvailabilityImpl(isAutomaticRetry: true));
    });
  }

  Future<void> _probeMusicFolder(String folderPath) async {
    // Listing checks read access too; exists() alone accepts a dead mount point.
    await Directory(folderPath).list(followLinks: false).take(1).drain<void>();
  }

  Future<void> _probeUnavailablePath(String failedPath) async {
    final type = await FileSystemEntity.type(failedPath, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      // Re-run the full operation that failed during traversal. A one-entry
      // root probe can succeed while a NAS directory later fails to list.
      await Directory(failedPath).list(followLinks: false).drain<void>();
      return;
    }
    if (type == FileSystemEntityType.file) {
      final file = await File(failedPath).open();
      try {
        await file.read(1);
      } finally {
        await file.close();
      }
      return;
    }
    throw FileSystemException('Music storage path is unavailable', failedPath);
  }

  Future<void> _checkMusicAvailabilityImpl({
    bool isAutomaticRetry = false,
  }) async {
    final folderPath = _configuredFolderPath;
    if (folderPath == null ||
        !_monitoringAvailability ||
        _isScanning ||
        _availabilityCheckInFlight) {
      if (_monitoringAvailability &&
          _availabilityTimer == null &&
          folderPath != null) {
        _rescheduleAvailabilityTimer();
      }
      return;
    }
    _availabilityCheckInFlight = true;
    try {
      await _checkStorage(folderPath, checkKnownFiles: true);
      for (final failedPath in _unavailableProbePaths) {
        await _probeUnavailablePath(failedPath);
      }
      if (_configuredFolderPath != folderPath || !_monitoringAvailability) {
        return;
      }
      if (_musicAvailability != MusicAvailability.ready) {
        // Only rescan after the exact path which failed is readable again.
        // This reattaches the watcher for mounts that appeared after startup.
        _unavailableProbePaths.clear();
        try {
          await _scanMusicFolderImpl(
            folderPath,
            isAutomaticRetry: isAutomaticRetry,
          );
        } catch (_) {
          // The scan records its own failure state and retains the catalogue.
        }
      }
    } catch (error) {
      if (_configuredFolderPath == folderPath && _monitoringAvailability) {
        _musicAvailability = MusicAvailability.unavailable;
        _scanFailedAttemptCount = 0;
        _stopWatchingFolder();
      }
    } finally {
      _availabilityCheckInFlight = false;
      if (_monitoringAvailability && _configuredFolderPath == folderPath) {
        _rescheduleAvailabilityTimer();
      }
    }
  }

  Future<void> _checkStorage(String folderPath,
      {bool checkKnownFiles = false, Iterable<String>? samplePaths}) async {
    // Retain a pending OS probe after timeout so an unresponsive network mount
    // cannot accumulate a new blocked filesystem operation every 30 seconds.
    if (_storageProbe != null && _storageProbeFolder == folderPath) {
      return _storageProbe!.timeout(const Duration(seconds: 5));
    }
    _storageProbeFolder = folderPath;
    late final Future<void> probe;
    probe = () async {
      await _probeMusicFolder(folderPath);
      if (samplePaths != null ||
          (checkKnownFiles && _musicAvailability == MusicAvailability.ready)) {
        final samples = (samplePaths ?? _songPathById.values).take(3).toList();
        if (samples.isNotEmpty) {
          final failedSamples = <String>[];
          for (final sample in samples) {
            try {
              final file = await File(sample).open();
              try {
                await file.read(1);
                return;
              } finally {
                await file.close();
              }
            } on FileSystemException {
              // One deleted track must not mark the whole library unavailable.
              failedSamples.add(sample);
            }
          }
          _unavailableProbePaths
            ..clear()
            ..addAll(failedSamples);
          throw FileSystemException(
              'Known music files are unavailable', folderPath);
        }
      }
    }()
        .whenComplete(() {
      if (identical(_storageProbe, probe)) _storageProbe = null;
    });
    _storageProbe = probe;
    await probe.timeout(const Duration(seconds: 5));
  }
}
