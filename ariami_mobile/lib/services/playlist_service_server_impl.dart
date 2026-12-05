part of 'playlist_service.dart';

extension _PlaylistServiceServerImpl on PlaylistService {
  ServerPlaylist _effectiveServerPlaylist(ServerPlaylist playlist) {
    final resolved = _resolveServerPlaylistImpl(playlist.id);
    if (resolved == null || !resolved.hasEdit) return playlist;
    return ServerPlaylist(
      id: playlist.id,
      name: resolved.name,
      songIds: resolved.songIds,
      songCount: resolved.songIds.length,
    );
  }

  Future<void> _repairLikedSongsNameCollisions() async {
    final collisions = _serverPlaylists
        .where((p) => p.name.trim().toLowerCase() == 'liked songs');
    if (collisions.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final repairedIds = <String>{};
    try {
      if (_decodePref(prefs, PlaylistService._likedSongsCollisionRepairKey)
          case final List list) {
        repairedIds.addAll(list.cast<String>());
      }
    } catch (_) {}

    var hiddenChanged = false;
    var importedChanged = false;
    var markerChanged = false;
    for (final sp in collisions) {
      final firstRepair = repairedIds.add(sp.id);
      if (firstRepair) markerChanged = true;

      final hasRealCopy = _importedFromServer.entries.any(
        (e) =>
            e.key != PlaylistService.likedSongsId &&
            e.value == sp.id &&
            getPlaylist(e.key) != null,
      );
      final removedInvalidLiked =
          _importedFromServer[PlaylistService.likedSongsId] == sp.id;
      if (removedInvalidLiked) {
        _importedFromServer.remove(PlaylistService.likedSongsId);
        importedChanged = true;
      }
      if ((firstRepair || removedInvalidLiked) &&
          !hasRealCopy &&
          _hiddenServerPlaylistIds.remove(sp.id)) {
        hiddenChanged = true;
      }
    }

    if (hiddenChanged) await _saveHiddenServerPlaylists();
    if (importedChanged) await _saveImportedFromServer();
    if (markerChanged) {
      await _saveJson(
        PlaylistService._likedSongsCollisionRepairKey,
        repairedIds.toList(),
      );
    }
  }

  bool _serverPlaylistsEqual(List<ServerPlaylist> a, List<ServerPlaylist> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].name != b[i].name ||
          a[i].songCount != b[i].songCount ||
          !listEquals(a[i].songIds, b[i].songIds)) {
        return false;
      }
    }
    return true;
  }

  Future<void> _loadServerPlaylistEditsImpl() async {
    final conn = ConnectionService();
    final client = conn.apiClient;
    final userId = conn.userId;
    if (client == null ||
        userId == null ||
        userId.isEmpty ||
        !conn.isAuthenticated) {
      return;
    }

    final payload = await client.getPlaylistEditsAndImages();
    if (!identical(client, conn.apiClient) ||
        userId != conn.userId ||
        !conn.isAuthenticated) {
      return;
    }

    final previousEditIds = _serverPlaylistEdits.keys.toSet();
    _serverPlaylistEdits = {
      for (final e in payload.edits.map(ServerPlaylistEdit.fromJson))
        e.playlistId: e,
    };
    _serverPlaylistImages = payload.images
        .map(ServerPlaylistImage.fromJson)
        .whereType<ServerPlaylistImage>()
        .toList(growable: false);
    _notifyListeners();

    final localLiked = getPlaylist(PlaylistService.likedSongsId);
    if (!_serverPlaylistEdits.containsKey(PlaylistService.likedSongsId) &&
        localLiked != null &&
        localLiked.songIds.isNotEmpty) {
      await _markImportedEditPushPending(PlaylistService.likedSongsId);
    }

    await _replayPendingImportedEditPushesImpl();
    final removedIds =
        previousEditIds.difference(_serverPlaylistEdits.keys.toSet());
    await _syncImportedPlaylistsFromServerImpl(
      revertedServerPlaylistIds: removedIds,
    );
    await _syncCreatedPlaylistsFromEditsImpl(
      removedCreatedPlaylistIds:
          removedIds.where(isAccountOwnedPlaylistId).toSet(),
    );
    await _replayPendingPlaylistImagePushesImpl();
    await _applyServerPlaylistImagesImpl();
  }

  Future<void> _syncCreatedPlaylistsFromEditsImpl({
    Set<String> removedCreatedPlaylistIds = const {},
  }) async {
    var changed = false;
    for (final id in removedCreatedPlaylistIds) {
      if (_pendingImportedEditPushes.contains(id)) continue;
      final before = _playlists.length;
      _playlists.removeWhere((p) => p.id == id);
      if (_playlists.length != before) changed = true;
    }

    for (final MapEntry(key: id, value: edit) in _serverPlaylistEdits.entries) {
      if (!isAccountOwnedPlaylistId(id) ||
          _pendingImportedEditPushes.contains(id)) {
        continue;
      }
      final trimmed = edit.name?.trim();
      final name = id == likedSongsPlaylistId
          ? 'Liked Songs'
          : (trimmed != null && trimmed.isNotEmpty)
              ? trimmed
              : 'Playlist';
      final songIds = List<String>.from(edit.songIds);
      final idx = _playlists.indexWhere((p) => p.id == id);
      if (idx != -1 &&
          _playlists[idx].name == name &&
          listEquals(_playlists[idx].songIds, songIds)) {
        continue;
      }

      final meta = await _buildPlaylistSongMetadata(songIds, allSongs: const []);
      final now = DateTime.now();
      if (idx == -1) {
        _playlists.insert(
          0,
          PlaylistModel(
            id: id,
            name: name,
            songIds: songIds,
            songAlbumIds: meta.songAlbumIds,
            songTitles: meta.songTitles,
            songArtists: meta.songArtists,
            songDurations: meta.songDurations,
            createdAt: now,
            modifiedAt: now,
          ),
        );
      } else {
        _playlists[idx] = _playlists[idx].copyWith(
          name: name,
          songIds: songIds,
          songAlbumIds: meta.songAlbumIds,
          songTitles: meta.songTitles,
          songArtists: meta.songArtists,
          songDurations: meta.songDurations,
          modifiedAt: now,
        );
      }
      changed = true;
    }

    if (changed) {
      await _savePlaylists();
      _notifyListeners();
    }
  }

  ServerPlaylistEffectiveState? _resolveServerPlaylistImpl(
    String id, {
    Set<String>? liveSongIds,
  }) {
    final base = getServerPlaylist(id);
    if (base == null) return null;
    final edit = _serverPlaylistEdits[id];
    if (edit == null) {
      return ServerPlaylistEffectiveState(
        base: base,
        name: base.name,
        songIds: _filterLive(base.songIds, liveSongIds),
        hasEdit: false,
      );
    }
    final effective = _filterLive(edit.songIds, liveSongIds);
    final effectiveSet = effective.toSet();
    final baseSnapshot = edit.baseSnapshot.toSet();
    return ServerPlaylistEffectiveState(
      base: base,
      name: edit.name ?? base.name,
      songIds: [
        ...effective,
        for (final songId in base.songIds)
          if ((liveSongIds == null || liveSongIds.contains(songId)) &&
              !baseSnapshot.contains(songId) &&
              !effectiveSet.contains(songId))
            songId,
      ],
      hasEdit: true,
    );
  }

  Future<void> _editLiveServerPlaylist(
    String playlistId,
    ({List<String> songIds, String? name})? Function(
      ServerPlaylistEffectiveState resolved,
    ) transform,
  ) async {
    final resolved = _resolveServerPlaylistImpl(
      playlistId,
      liveSongIds: await _currentLiveSongIds(),
    );
    if (resolved == null) return;
    final next = transform(resolved);
    if (next == null) return;
    await _saveServerPlaylistEdit(
      playlistId: playlistId,
      songIds: next.songIds,
      name: next.name,
    );
  }

  Future<void> _resetServerPlaylistEditImpl(String playlistId) async {
    final conn = ConnectionService();
    final client = conn.apiClient;
    if (client == null || !conn.isAuthenticated) return;

    final previous = _serverPlaylistEdits.remove(playlistId);
    _notifyListeners();
    try {
      await client.deletePlaylistEdit(playlistId);
    } catch (_) {
      if (previous != null) {
        _serverPlaylistEdits[playlistId] = previous;
        _notifyListeners();
      }
      rethrow;
    }
    await _syncImportedPlaylistsFromServerImpl(
      revertedServerPlaylistIds: {playlistId},
    );
  }

  Future<bool> _saveServerPlaylistEdit({
    required String playlistId,
    required List<String> songIds,
    required String? name,
  }) async {
    final base = getServerPlaylist(playlistId);
    final conn = ConnectionService();
    final client = conn.apiClient;
    if (base == null || client == null || !conn.isAuthenticated) return false;

    final previous = _serverPlaylistEdits[playlistId];
    final edit = ServerPlaylistEdit(
      playlistId: playlistId,
      name: name,
      songIds: List<String>.from(songIds),
      baseSnapshot: List<String>.from(base.songIds),
    );
    _serverPlaylistEdits[playlistId] = edit;
    _notifyListeners();
    await _syncImportedPlaylistsFromServerImpl();

    try {
      await client.putPlaylistEdit(
        playlistId,
        songIds: edit.songIds,
        name: edit.name,
        baseSnapshot: edit.baseSnapshot,
      );
    } catch (_) {
      if (previous == null) {
        _serverPlaylistEdits.remove(playlistId);
      } else {
        _serverPlaylistEdits[playlistId] = previous;
      }
      _notifyListeners();
      rethrow;
    }
    return true;
  }

  Future<bool> _saveCreatedPlaylistEdit({
    required String playlistId,
    required List<String> songIds,
    required String? name,
  }) async {
    final conn = ConnectionService();
    final client = conn.apiClient;
    if (client == null || !conn.isAuthenticated) return false;
    final trimmed = name?.trim();
    final edit = ServerPlaylistEdit(
      playlistId: playlistId,
      name: (trimmed == null || trimmed.isEmpty) ? null : trimmed,
      songIds: List<String>.from(songIds),
      baseSnapshot: const [],
    );
    _serverPlaylistEdits[playlistId] = edit;
    await client.putPlaylistEdit(
      playlistId,
      songIds: edit.songIds,
      name: edit.name,
      baseSnapshot: edit.baseSnapshot,
    );
    return true;
  }

  Future<Set<String>?> _currentLiveSongIds() async {
    try {
      final songs = await _libraryRepository.getSongs();
      return songs.isEmpty ? null : {for (final s in songs) s.id};
    } catch (_) {
      return null;
    }
  }

  List<String> _filterLive(List<String> songIds, Set<String>? liveSongIds) =>
      liveSongIds == null
          ? List<String>.from(songIds)
          : songIds.where(liveSongIds.contains).toList();

  PlaylistModel? _findLocalPlaylistForServerId(String serverId) {
    for (final e in _importedFromServer.entries) {
      if (e.value == serverId) return getPlaylist(e.key);
    }
    return null;
  }

  PlaylistModel _insertImportedCopy(
    ServerPlaylist sp,
    _PlaylistSongMetadata meta,
    DateTime now,
  ) {
    final localId = _uuid.v4();
    final playlist = PlaylistModel(
      id: localId,
      name: sp.name,
      description: null,
      songIds: List.from(sp.songIds),
      songAlbumIds: meta.songAlbumIds,
      songTitles: meta.songTitles,
      songArtists: meta.songArtists,
      songDurations: meta.songDurations,
      createdAt: now,
      modifiedAt: now,
    );
    _playlists.insert(0, playlist);
    _hiddenServerPlaylistIds.add(sp.id);
    _importedFromServer[localId] = sp.id;
    _recentlyImportedIds.add(localId);
    Timer(const Duration(seconds: 5), () {
      _recentlyImportedIds.remove(localId);
      _notifyListeners();
    });
    return playlist;
  }

  Future<void> _persistImportChanges() async {
    await Future.wait([
      _savePlaylists(),
      _saveHiddenServerPlaylists(),
      _saveImportedFromServer(),
    ]);
    _notifyListeners();
    unawaited(_applyServerPlaylistImagesImpl());
  }

  Future<PlaylistModel> _importServerPlaylistImpl(
    ServerPlaylist sp, {
    required List<SongModel> allSongs,
  }) async {
    if (_hiddenServerPlaylistIds.contains(sp.id)) {
      if (_findLocalPlaylistForServerId(sp.id) case final existing?) {
        return existing;
      }
    }
    final meta = await _buildPlaylistSongMetadata(sp.songIds, allSongs: allSongs);
    final playlist = _insertImportedCopy(sp, meta, DateTime.now());
    await _persistImportChanges();
    return playlist;
  }

  Future<int> _importAllServerPlaylistsImpl(
    List<ServerPlaylist> serverPlaylists, {
    required List<SongModel> allSongs,
  }) async {
    var imported = 0;
    final now = DateTime.now();
    final index = await _buildCanonicalSongIndex(allSongs);
    for (final sp in serverPlaylists) {
      if (_hiddenServerPlaylistIds.contains(sp.id) ||
          _findLocalPlaylistForServerId(sp.id) != null) {
        continue;
      }
      _insertImportedCopy(
        sp,
        _buildPlaylistSongMetadataFromIndex(sp.songIds, index),
        now,
      );
      imported++;
    }
    if (imported > 0) await _persistImportChanges();
    return imported;
  }

  Future<void> _syncImportedPlaylistsFromServerImpl({
    Set<String> revertedServerPlaylistIds = const {},
  }) async {
    if (_importedFromServer.isEmpty || _serverPlaylists.isEmpty) return;

    var changed = false;
    for (final e in _importedFromServer.entries.toList()) {
      if (_pendingImportedEditPushes.contains(e.key)) continue;
      final localIdx = _playlists.indexWhere((p) => p.id == e.key);
      if (localIdx == -1) continue;

      final resolved = _resolveServerPlaylistImpl(e.value);
      if (resolved == null ||
          (!resolved.hasEdit && !revertedServerPlaylistIds.contains(e.value))) {
        continue;
      }

      final p = _playlists[localIdx];
      if (p.name == resolved.name && listEquals(p.songIds, resolved.songIds)) {
        continue;
      }

      var updated = p.copyWith(
        name: resolved.name,
        songIds: List<String>.from(resolved.songIds),
        modifiedAt: DateTime.now(),
      );
      final missingIds = resolved.songIds
          .where((id) => !p.songTitles.containsKey(id))
          .toList();
      if (missingIds.isNotEmpty) {
        final meta =
            await _buildPlaylistSongMetadata(missingIds, allSongs: const []);
        updated = updated.copyWith(
          songAlbumIds: {...p.songAlbumIds, ...meta.songAlbumIds},
          songTitles: {...p.songTitles, ...meta.songTitles},
          songArtists: {...p.songArtists, ...meta.songArtists},
          songDurations: {...p.songDurations, ...meta.songDurations},
        );
      }
      _playlists[localIdx] = updated;
      changed = true;
    }

    if (changed) {
      await _savePlaylists();
      _notifyListeners();
    }
  }

  Future<void> _pushImportedPlaylistEditImpl(String localId) async {
    if (isAccountOwnedPlaylistId(localId)) {
      await _pushCreatedPlaylistEditImpl(localId);
      return;
    }
    final serverId = _importedFromServer[localId];
    final playlist = getPlaylist(localId);
    if (serverId == null || playlist == null) return;
    final base = getServerPlaylist(serverId);
    if (base == null) {
      await _markImportedEditPushPending(localId);
      return;
    }
    await _attemptEditPush(
      localId,
      () => _saveServerPlaylistEdit(
        playlistId: serverId,
        songIds: List<String>.from(playlist.songIds),
        name: playlist.name == base.name ? null : playlist.name,
      ),
    );
  }

  Future<void> _pushCreatedPlaylistEditImpl(String localId) async {
    final playlist = getPlaylist(localId);
    if (playlist == null) return;
    await _attemptEditPush(
      localId,
      () => _saveCreatedPlaylistEdit(
        playlistId: localId,
        songIds: List<String>.from(playlist.songIds),
        name: playlist.name,
      ),
    );
  }

  Future<void> _attemptEditPush(
    String localId,
    Future<bool> Function() push,
  ) async {
    try {
      if (await push()) {
        await _clearImportedEditPushPending(localId);
      } else {
        await _markImportedEditPushPending(localId);
      }
    } catch (e) {
      await _markImportedEditPushPending(localId);
      debugPrint('[PlaylistService] Queued playlist edit after push error: $e');
    }
  }

  Future<void> _replayPendingImportedEditPushesImpl() async {
    if (_pendingImportedEditPushes.isEmpty || _isReplayingPendingEditPushes) {
      return;
    }
    final conn = ConnectionService();
    if (conn.apiClient == null || !conn.isAuthenticated) return;

    _isReplayingPendingEditPushes = true;
    try {
      for (final localId in _pendingImportedEditPushes.toList()) {
        final valid = getPlaylist(localId) != null &&
            (isAccountOwnedPlaylistId(localId) ||
                _importedFromServer.containsKey(localId));
        if (!valid) {
          await _clearImportedEditPushPending(localId);
          continue;
        }
        await _pushImportedPlaylistEditImpl(localId);
      }
    } finally {
      _isReplayingPendingEditPushes = false;
    }
  }

  Future<void> _markImportedEditPushPending(String localId) async {
    if (_pendingImportedEditPushes.add(localId)) {
      await _savePendingImportedEditPushes();
    }
  }

  Future<void> _clearImportedEditPushPending(String localId) async {
    if (_pendingImportedEditPushes.remove(localId)) {
      await _savePendingImportedEditPushes();
    }
  }
}
