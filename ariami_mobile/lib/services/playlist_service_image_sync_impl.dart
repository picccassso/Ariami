part of 'playlist_service.dart';

extension _PlaylistServiceImageSyncImpl on PlaylistService {
  static const _permanentImageErrorCodes = {
    'PLAYLIST_IMAGE_TOO_LARGE',
    'INVALID_PLAYLIST_IMAGE',
  };

  String? _imageSyncIdForLocal(String localId) =>
      isCreatedPlaylistId(localId) ? localId : _importedFromServer[localId];

  Future<void> _pushPlaylistImageImpl(String localId) async {
    final playlist = getPlaylist(localId);
    final syncId = _imageSyncIdForLocal(localId);
    if (playlist == null || syncId == null) return;

    final removing = playlist.customImagePath == null;
    _pendingPlaylistImagePushes[localId] = removing ? 'delete' : 'put';
    await _savePendingPlaylistImagePushes();

    final conn = ConnectionService();
    final client = conn.apiClient;
    if (client == null || !conn.isAuthenticated) return;

    try {
      if (removing) {
        await client.deletePlaylistImage(syncId);
        _syncedPlaylistImageVersions.remove(syncId);
      } else {
        final file = File(playlist.customImagePath!);
        if (!await file.exists()) {
          await _clearPlaylistImagePushPending(localId);
          return;
        }
        final bytes = await file.readAsBytes();
        final contentType = _sniffImageContentType(bytes);
        if (contentType == null) {
          await _clearPlaylistImagePushPending(localId);
          return;
        }
        final updatedAt = await client.putPlaylistImage(
          syncId,
          bytes: bytes,
          contentType: contentType,
        );
        if (updatedAt != null) _syncedPlaylistImageVersions[syncId] = updatedAt;
      }
      await _saveSyncedPlaylistImageVersions();
      await _clearPlaylistImagePushPending(localId);
    } catch (error) {
      if (error is ApiException &&
          _permanentImageErrorCodes.contains(error.code)) {
        await _clearPlaylistImagePushPending(localId);
        return;
      }
      debugPrint('[PlaylistService] Queued photo push after failure: $error');
    }
  }

  Future<void> _replayPendingPlaylistImagePushesImpl() async {
    if (_pendingPlaylistImagePushes.isEmpty || _isReplayingPendingImagePushes) {
      return;
    }
    final conn = ConnectionService();
    if (conn.apiClient == null || !conn.isAuthenticated) return;

    _isReplayingPendingImagePushes = true;
    try {
      for (final localId in _pendingPlaylistImagePushes.keys.toList()) {
        if (getPlaylist(localId) == null ||
            _imageSyncIdForLocal(localId) == null) {
          await _clearPlaylistImagePushPending(localId);
          continue;
        }
        await _pushPlaylistImageImpl(localId);
      }
    } finally {
      _isReplayingPendingImagePushes = false;
    }
  }

  Future<void> _applyServerPlaylistImagesImpl() async {
    final conn = ConnectionService();
    final client = conn.apiClient;
    if (client == null || !conn.isAuthenticated) return;

    final imagesBySyncId = {
      for (final img in _serverPlaylistImages) img.playlistId: img,
    };
    final localIdBySyncId = {
      for (final e in _importedFromServer.entries) e.value: e.key,
      for (final p in _playlists)
        if (isCreatedPlaylistId(p.id)) p.id: p.id,
    };

    var playlistsChanged = false;
    var versionsChanged = false;
    for (final MapEntry(key: syncId, value: localId)
        in localIdBySyncId.entries) {
      if (_pendingPlaylistImagePushes.containsKey(localId)) continue;
      final remote = imagesBySyncId[syncId];
      final syncedVersion = _syncedPlaylistImageVersions[syncId];

      if (remote == null) {
        if (syncedVersion == null) continue;
        _syncedPlaylistImageVersions.remove(syncId);
        versionsChanged = true;
        final idx = _playlists.indexWhere((p) => p.id == localId);
        if (idx != -1 && _playlists[idx].customImagePath != null) {
          _deleteImageFile(_playlists[idx].customImagePath);
          _playlists[idx] = _playlists[idx].copyWith(
            clearCustomImagePath: true,
            modifiedAt: DateTime.now(),
          );
          playlistsChanged = true;
        }
        continue;
      }

      var idx = _playlists.indexWhere((p) => p.id == localId);
      if (idx == -1) continue;
      final currentPath = _playlists[idx].customImagePath;
      if (syncedVersion == remote.updatedAt &&
          currentPath != null &&
          File(currentPath).existsSync()) {
        continue;
      }

      try {
        final bytes = await client.getPlaylistImage(syncId);
        if (bytes == null || bytes.isEmpty) continue;
        final filePath = await _writeSyncedImageFile(localId, remote, bytes);
        idx = _playlists.indexWhere((p) => p.id == localId);
        if (idx == -1) continue;
        final prevPath = _playlists[idx].customImagePath;
        if (prevPath != null && prevPath != filePath) _deleteImageFile(prevPath);
        _playlists[idx] = _playlists[idx].copyWith(
          customImagePath: filePath,
          modifiedAt: DateTime.now(),
        );
        _syncedPlaylistImageVersions[syncId] = remote.updatedAt;
        versionsChanged = true;
        playlistsChanged = true;
      } catch (e) {
        debugPrint('[PlaylistService] Failed to sync playlist photo: $e');
      }
    }

    if (versionsChanged) await _saveSyncedPlaylistImageVersions();
    if (playlistsChanged) {
      await _savePlaylists();
      _notifyListeners();
    }
  }

  Future<void> _forgetPlaylistImageSync(String localId, String? syncId) async {
    await _clearPlaylistImagePushPending(localId);
    if (syncId != null && _syncedPlaylistImageVersions.remove(syncId) != null) {
      await _saveSyncedPlaylistImageVersions();
    }
  }

  Future<void> _clearPlaylistImagePushPending(String localId) async {
    if (_pendingPlaylistImagePushes.remove(localId) != null) {
      await _savePendingPlaylistImagePushes();
    }
  }

  Future<String> _writeSyncedImageFile(
    String localId,
    ServerPlaylistImage image,
    Uint8List bytes,
  ) async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/playlist_images');
    if (!await dir.exists()) await dir.create(recursive: true);
    final safeId = localId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final ext = switch (image.contentType) {
      'image/png' => 'png',
      'image/webp' => 'webp',
      _ => 'jpg',
    };
    final file = File('${dir.path}/synced_${safeId}_${image.updatedAt}.$ext');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  void _deleteImageFile(String? path) {
    if (path == null) return;
    try {
      final file = File(path);
      if (file.path.contains('playlist_images') && file.existsSync()) {
        file.deleteSync();
      }
    } catch (_) {}
  }

  String? _sniffImageContentType(Uint8List b) {
    if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (b.length >= 4 &&
        b[0] == 0x89 &&
        b[1] == 0x50 &&
        b[2] == 0x4E &&
        b[3] == 0x47) {
      return 'image/png';
    }
    if (b.length >= 12 &&
        b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      return 'image/webp';
    }
    return null;
  }
}
