import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ariami_core/services/playlists/created_playlist_id.dart';
import 'package:ariami_core/utils/encoding_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/api_models.dart';
import 'api/api_client.dart' show ApiException;
import 'api/connection_service.dart';
import 'library/library_repository.dart';
import 'song_id_remapping_service.dart';

part 'playlist_service_metadata_impl.dart';
part 'playlist_service_server_impl.dart';
part 'playlist_service_image_sync_impl.dart';

class ServerPlaylistEffectiveState {
  final ServerPlaylist base;
  final String name;
  final List<String> songIds;
  final bool hasEdit;

  const ServerPlaylistEffectiveState({
    required this.base,
    required this.name,
    required this.songIds,
    required this.hasEdit,
  });
}

class UnavailableSongCleanupReport {
  final int playlistCount;
  final int songCount;

  const UnavailableSongCleanupReport({
    required this.playlistCount,
    required this.songCount,
  });

  bool get isEmpty => songCount == 0;
}

class PlaylistService extends ChangeNotifier {
  static const _storageKey = 'ariami_playlists';
  static const _hiddenServerPlaylistsKey = 'ariami_hidden_server_playlists';
  static const _importedFromServerKey = 'ariami_imported_from_server';
  static const _pendingImportedEditPushesKey =
      'ariami_pending_imported_edit_pushes';
  static const _syncedPlaylistImageVersionsKey =
      'ariami_playlist_image_versions';
  static const _pendingPlaylistImagePushesKey =
      'ariami_pending_playlist_image_pushes';
  static const _likedSongsCollisionRepairKey =
      'ariami_liked_songs_collision_repair_v1';
  static const String likedSongsId = likedSongsPlaylistId;

  static final PlaylistService _instance = PlaylistService._internal();
  factory PlaylistService() => _instance;
  PlaylistService._internal();

  final Uuid _uuid = const Uuid();
  LibraryRepository _libraryRepository = LibraryRepository();
  List<PlaylistModel> _playlists = [];
  bool _isLoaded = false;

  List<ServerPlaylist> _serverPlaylists = [];
  Map<String, ServerPlaylistEdit> _serverPlaylistEdits = {};
  Future<void>? _serverPlaylistEditsLoad;
  Set<String> _hiddenServerPlaylistIds = {};
  Map<String, String> _importedFromServer = {};
  Set<String> _pendingImportedEditPushes = {};
  bool _isReplayingPendingEditPushes = false;

  List<ServerPlaylistImage> _serverPlaylistImages = [];
  Map<String, int> _syncedPlaylistImageVersions = {};
  Map<String, String> _pendingPlaylistImagePushes = {};
  bool _isReplayingPendingImagePushes = false;
  final Set<String> _recentlyImportedIds = {};

  List<PlaylistModel> get playlists => List.unmodifiable(_playlists);
  List<ServerPlaylist> get serverPlaylists =>
      List.unmodifiable(_serverPlaylists);
  Map<String, ServerPlaylistEdit> get serverPlaylistEdits =>
      Map.unmodifiable(_serverPlaylistEdits);
  List<ServerPlaylist> get visibleServerPlaylists => [
        for (final p in _serverPlaylists)
          if (!_hiddenServerPlaylistIds.contains(p.id))
            _effectiveServerPlaylist(p),
      ];
  List<ServerPlaylist> get hiddenServerPlaylists => [
        for (final p in _serverPlaylists)
          if (_hiddenServerPlaylistIds.contains(p.id)) p,
      ];
  bool get hasVisibleServerPlaylists => visibleServerPlaylists.isNotEmpty;
  bool get hasServerPlaylists => _serverPlaylists.isNotEmpty;
  Set<String> get hiddenServerPlaylistIds =>
      Set.unmodifiable(_hiddenServerPlaylistIds);
  Map<String, String> get importedFromServer =>
      Map.unmodifiable(_importedFromServer);
  Set<String> get pendingImportedEditPushIds =>
      Set.unmodifiable(_pendingImportedEditPushes);
  bool get isLoaded => _isLoaded;

  bool isImportedFromServer(String localId) =>
      _importedFromServer.containsKey(localId);
  bool isRecentlyImported(String localId) =>
      _recentlyImportedIds.contains(localId);
  String? getServerPlaylistId(String localId) => _importedFromServer[localId];

  int? serverPlaylistImageVersion(String serverId) {
    for (final img in _serverPlaylistImages) {
      if (img.playlistId == serverId) return img.updatedAt;
    }
    return null;
  }

  String? customImagePathForServerPlaylist(String serverId) {
    for (final e in _importedFromServer.entries) {
      if (e.value == serverId) return getPlaylist(e.key)?.customImagePath;
    }
    return null;
  }

  bool isImportedServerPlaylistMissing(String localId) {
    final serverId = _importedFromServer[localId];
    return serverId != null && !_serverPlaylists.any((p) => p.id == serverId);
  }

  PlaylistModel? getPlaylist(String id) {
    for (final p in _playlists) {
      if (p.id == id) return p;
    }
    return null;
  }

  ServerPlaylist? getServerPlaylist(String id) {
    for (final p in _serverPlaylists) {
      if (p.id == id) return p;
    }
    return null;
  }

  void _notifyListeners() => notifyListeners();

  // Persistence

  Future<void> loadPlaylists() async {
    if (_isLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_decodePref(prefs, _storageKey) case final List list) {
        _playlists = [
          for (final e in list) PlaylistModel.fromJson(e as Map<String, dynamic>),
        ];
      }
      if (_decodePref(prefs, _hiddenServerPlaylistsKey) case final List list) {
        _hiddenServerPlaylistIds = list.cast<String>().toSet();
      }
      if (_decodePref(prefs, _importedFromServerKey) case final Map map) {
        _importedFromServer = {
          for (final e in map.entries) e.key as String: e.value as String,
        };
      }
      if (_decodePref(prefs, _pendingImportedEditPushesKey) case final List list) {
        _pendingImportedEditPushes = list.cast<String>().toSet();
      }
      if (_decodePref(prefs, _syncedPlaylistImageVersionsKey) case final Map map) {
        _syncedPlaylistImageVersions = {
          for (final e in map.entries) e.key as String: (e.value as num).toInt(),
        };
      }
      if (_decodePref(prefs, _pendingPlaylistImagePushesKey) case final Map map) {
        _pendingPlaylistImagePushes = {
          for (final e in map.entries) e.key as String: e.value as String,
        };
      }
    } catch (e) {
      debugPrint('[PlaylistService] Error loading playlists: $e');
      _playlists = [];
    }
    _isLoaded = true;
    notifyListeners();
  }

  dynamic _decodePref(SharedPreferences prefs, String key) {
    final raw = prefs.getString(key);
    return (raw != null && raw.isNotEmpty) ? json.decode(raw) : null;
  }

  Future<void> _saveJson(String key, Object value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, json.encode(value));
    } catch (e) {
      debugPrint('[PlaylistService] Error saving $key: $e');
    }
  }

  Future<void> _savePlaylists() =>
      _saveJson(_storageKey, [for (final p in _playlists) p.toJson()]);
  Future<void> _saveHiddenServerPlaylists() =>
      _saveJson(_hiddenServerPlaylistsKey, _hiddenServerPlaylistIds.toList());
  Future<void> _saveImportedFromServer() =>
      _saveJson(_importedFromServerKey, _importedFromServer);
  Future<void> _savePendingImportedEditPushes() =>
      _saveJson(_pendingImportedEditPushesKey, _pendingImportedEditPushes.toList());
  Future<void> _saveSyncedPlaylistImageVersions() =>
      _saveJson(_syncedPlaylistImageVersionsKey, _syncedPlaylistImageVersions);
  Future<void> _savePendingPlaylistImagePushes() =>
      _saveJson(_pendingPlaylistImagePushesKey, _pendingPlaylistImagePushes);

  // Local CRUD & Liked Songs

  Future<PlaylistModel> createPlaylist({
    required String name,
    String? description,
  }) async {
    final now = DateTime.now();
    final playlist = PlaylistModel(
      id: newCreatedPlaylistId(),
      name: name,
      description: description,
      songIds: [],
      createdAt: now,
      modifiedAt: now,
    );
    _playlists.insert(0, playlist);
    await _savePlaylists();
    notifyListeners();
    unawaited(_pushCreatedPlaylistEditImpl(playlist.id));
    return playlist;
  }

  Future<void> updatePlaylist({
    required String id,
    String? name,
    String? description,
    String? customImagePath,
    bool clearCustomImage = false,
  }) async {
    final index = _playlists.indexWhere((p) => p.id == id);
    if (index == -1) return;
    final playlist = _playlists[index];
    final renamed = name != null && name != playlist.name;
    _playlists[index] = playlist.copyWith(
      name: name ?? playlist.name,
      description: description,
      customImagePath: customImagePath,
      clearCustomImagePath: clearCustomImage,
      modifiedAt: DateTime.now(),
    );
    await _savePlaylists();
    notifyListeners();
    if (renamed) unawaited(_pushImportedPlaylistEditImpl(id));
    if (customImagePath != null || clearCustomImage) {
      unawaited(_pushPlaylistImageImpl(id));
    }
  }

  Future<void> deletePlaylist(String id) async {
    final serverId = _importedFromServer.remove(id);
    if (serverId != null) await _saveImportedFromServer();
    await _clearImportedEditPushPending(id);
    await _forgetPlaylistImageSync(id, serverId ?? (isCreatedPlaylistId(id) ? id : null));
    _playlists.removeWhere((p) => p.id == id);
    await _savePlaylists();
    notifyListeners();

    if (isCreatedPlaylistId(id)) {
      _serverPlaylistEdits.remove(id);
      final conn = ConnectionService();
      if (conn.apiClient != null && conn.isAuthenticated) {
        try {
          await conn.apiClient!.deletePlaylistEdit(id);
        } catch (_) {}
      }
    }
  }

  Future<void> deleteImportedPlaylist(
    String id, {
    required bool restoreServerVersion,
  }) async {
    final serverId = _importedFromServer.remove(id);
    if (serverId != null && restoreServerVersion) {
      _hiddenServerPlaylistIds.remove(serverId);
      await _saveHiddenServerPlaylists();
    }
    await _clearImportedEditPushPending(id);
    await _forgetPlaylistImageSync(id, serverId);
    await _saveImportedFromServer();
    _playlists.removeWhere((p) => p.id == id);
    await _savePlaylists();
    notifyListeners();
  }

  Future<void> addSongToPlaylist({
    required String playlistId,
    required String songId,
    String? albumId,
    String? title,
    String? artist,
    int? duration,
  }) async {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return;
    final p = _playlists[index];
    if (p.songIds.contains(songId)) return;

    _playlists[index] = p.copyWith(
      songIds: [...p.songIds, songId],
      songAlbumIds: {...p.songAlbumIds, if (albumId != null) songId: albumId},
      songTitles: {...p.songTitles, if (title != null) songId: title},
      songArtists: {...p.songArtists, if (artist != null) songId: artist},
      songDurations: {...p.songDurations, if (duration != null) songId: duration},
      modifiedAt: DateTime.now(),
    );
    await _savePlaylists();
    notifyListeners();
    unawaited(_pushImportedPlaylistEditImpl(playlistId));
  }

  Future<void> removeSongFromPlaylist({
    required String playlistId,
    required String songId,
  }) async {
    final p = getPlaylist(playlistId);
    if (p == null) return;
    await restorePlaylistSongs(
      playlistId,
      p.songIds.where((id) => id != songId).toList(),
    );
  }

  Future<void> reorderSongs({
    required String playlistId,
    required int oldIndex,
    required int newIndex,
  }) async {
    final p = getPlaylist(playlistId);
    if (p == null) return;
    final updated = List<String>.from(p.songIds);
    if (oldIndex < newIndex) newIndex -= 1;
    updated.insert(newIndex, updated.removeAt(oldIndex));
    await restorePlaylistSongs(playlistId, updated);
  }

  Future<void> restorePlaylistSongs(
    String playlistId,
    List<String> songIds, {
    Map<String, String>? songAlbumIds,
    Map<String, String>? songTitles,
    Map<String, String>? songArtists,
  }) async {
    final index = _playlists.indexWhere((p) => p.id == playlistId);
    if (index == -1) return;
    final p = _playlists[index];
    _playlists[index] = p.copyWith(
      songIds: List<String>.from(songIds),
      songAlbumIds: songAlbumIds == null ? null : {...p.songAlbumIds, ...songAlbumIds},
      songTitles: songTitles == null ? null : {...p.songTitles, ...songTitles},
      songArtists: songArtists == null ? null : {...p.songArtists, ...songArtists},
      modifiedAt: DateTime.now(),
    );
    await _savePlaylists();
    notifyListeners();
    unawaited(_pushImportedPlaylistEditImpl(playlistId));
  }

  Future<PlaylistModel> getLikedSongsPlaylist() async {
    if (!_isLoaded) await loadPlaylists();
    if (getPlaylist(likedSongsId) case final existing?) return existing;
    final now = DateTime.now();
    final liked = PlaylistModel(
      id: likedSongsId,
      name: 'Liked Songs',
      description: 'Your favorite tracks',
      songIds: [],
      createdAt: now,
      modifiedAt: now,
    );
    _playlists.insert(0, liked);
    await _savePlaylists();
    notifyListeners();
    return liked;
  }

  bool isLikedSong(String songId) =>
      _isLoaded &&
      (getPlaylist(likedSongsId)?.songIds.contains(songId) ?? false);

  Future<void> toggleLikedSong(
    String songId,
    String? albumId, {
    String? title,
    String? artist,
    int? duration,
  }) async {
    await getLikedSongsPlaylist();
    if (isLikedSong(songId)) {
      await removeSongFromPlaylist(playlistId: likedSongsId, songId: songId);
    } else {
      await addSongToPlaylist(
        playlistId: likedSongsId,
        songId: songId,
        albumId: albumId,
        title: title,
        artist: artist,
        duration: duration,
      );
    }
  }

  Future<void> clearAll() async {
    _playlists.clear();
    await _savePlaylists();
    notifyListeners();
  }

  Future<void> clearAllPlaylistData() async {
    _playlists.clear();
    _serverPlaylists.clear();
    _serverPlaylistEdits.clear();
    _hiddenServerPlaylistIds.clear();
    _importedFromServer.clear();
    _recentlyImportedIds.clear();
    _pendingImportedEditPushes.clear();
    _serverPlaylistImages = [];
    _syncedPlaylistImageVersions.clear();
    _pendingPlaylistImagePushes.clear();
    _isLoaded = true;
    await Future.wait([
      _savePlaylists(),
      _saveHiddenServerPlaylists(),
      _saveImportedFromServer(),
      _savePendingImportedEditPushes(),
      _saveSyncedPlaylistImageVersions(),
      _savePendingPlaylistImagePushes(),
    ]);
    notifyListeners();
  }

  Future<int> importPlaylists(List<PlaylistModel> playlists) async {
    var imported = 0;
    for (final p in playlists) {
      if (getPlaylist(p.id) != null) continue;
      _playlists.add(p);
      imported++;
    }
    if (imported > 0) {
      await _savePlaylists();
      notifyListeners();
    }
    return imported;
  }

  Future<void> replaceAllPlaylists(List<PlaylistModel> playlists) async {
    _playlists = List.from(playlists);
    _isLoaded = true;
    _recentlyImportedIds.clear();
    await Future.wait([
      _savePlaylists(),
      _saveHiddenServerPlaylists(),
      _saveImportedFromServer(),
    ]);
    notifyListeners();
  }

  // Server & metadata entry points

  Future<void> applyServerImportState({
    required Set<String> hiddenServerPlaylistIds,
    required Map<String, String> importedFromServer,
    required bool replace,
  }) async {
    if (replace) {
      _hiddenServerPlaylistIds = Set<String>.from(hiddenServerPlaylistIds);
      _importedFromServer = Map<String, String>.from(importedFromServer);
    } else {
      _hiddenServerPlaylistIds.addAll(hiddenServerPlaylistIds);
      _importedFromServer.addAll(importedFromServer);
    }
    await Future.wait([_saveHiddenServerPlaylists(), _saveImportedFromServer()]);
    await _repairLikedSongsNameCollisions();
    notifyListeners();
  }

  void updateServerPlaylists(List<ServerPlaylist> playlists) {
    if (_serverPlaylistsEqual(_serverPlaylists, playlists)) return;
    _serverPlaylists = playlists;
    _repairLikedSongsNameCollisions().then((_) async {
      await _replayPendingImportedEditPushesImpl();
      await _syncImportedPlaylistsFromServerImpl();
      notifyListeners();
    });
  }

  Future<PlaylistModel> importServerPlaylist(
    ServerPlaylist serverPlaylist, {
    required List<SongModel> allSongs,
  }) =>
      _importServerPlaylistImpl(serverPlaylist, allSongs: allSongs);

  Future<int> importAllServerPlaylists(
    List<ServerPlaylist> serverPlaylists, {
    required List<SongModel> allSongs,
  }) =>
      _importAllServerPlaylistsImpl(serverPlaylists, allSongs: allSongs);

  Future<void> loadServerPlaylistEdits() {
    if (_serverPlaylistEditsLoad case final inFlight?) return inFlight;
    final load = _loadServerPlaylistEditsImpl();
    _serverPlaylistEditsLoad = load;
    return load.whenComplete(() {
      if (identical(_serverPlaylistEditsLoad, load)) {
        _serverPlaylistEditsLoad = null;
      }
    });
  }

  Future<void> syncImportedPlaylistsFromServer({
    Set<String> revertedServerPlaylistIds = const {},
  }) =>
      _syncImportedPlaylistsFromServerImpl(
        revertedServerPlaylistIds: revertedServerPlaylistIds,
      );

  ServerPlaylistEffectiveState? resolveServerPlaylist(
    String id, {
    Set<String>? liveSongIds,
  }) =>
      _resolveServerPlaylistImpl(id, liveSongIds: liveSongIds);

  @visibleForTesting
  void setServerPlaylistEditsForTest(List<ServerPlaylistEdit> edits) {
    _serverPlaylistEdits = {for (final e in edits) e.playlistId: e};
  }

  Future<void> reorderServerPlaylist({
    required String playlistId,
    required int oldIndex,
    required int newIndex,
  }) =>
      _editLiveServerPlaylist(playlistId, (r) {
        if (oldIndex < 0 || oldIndex >= r.songIds.length) return null;
        final updated = List<String>.from(r.songIds);
        final target = newIndex > oldIndex ? newIndex - 1 : newIndex;
        if (target < 0 || target > updated.length) return null;
        updated.insert(target, updated.removeAt(oldIndex));
        return (songIds: updated, name: _serverPlaylistEdits[playlistId]?.name);
      });

  Future<void> addSongToServerPlaylist({
    required String playlistId,
    required String songId,
  }) =>
      _editLiveServerPlaylist(
        playlistId,
        (r) => r.songIds.contains(songId)
            ? null
            : (
                songIds: [...r.songIds, songId],
                name: _serverPlaylistEdits[playlistId]?.name,
              ),
      );

  Future<void> removeSongFromServerPlaylist({
    required String playlistId,
    required String songId,
  }) =>
      _editLiveServerPlaylist(
        playlistId,
        (r) => !r.songIds.contains(songId)
            ? null
            : (
                songIds: r.songIds.where((id) => id != songId).toList(),
                name: _serverPlaylistEdits[playlistId]?.name,
              ),
      );

  Future<void> renameServerPlaylist({
    required String playlistId,
    required String name,
  }) =>
      _editLiveServerPlaylist(playlistId, (r) {
        final trimmed = name.trim();
        final editName = trimmed.isEmpty || trimmed == r.base.name
            ? null
            : EncodingUtils.fixEncoding(trimmed) ?? trimmed;
        return (songIds: r.songIds, name: editName);
      });

  Future<void> resetServerPlaylistEdit(String playlistId) =>
      _resetServerPlaylistEditImpl(playlistId);

  Future<void> restoreServerPlaylist(ServerPlaylistEffectiveState snapshot) =>
      snapshot.hasEdit
          ? _saveServerPlaylistEdit(
              playlistId: snapshot.base.id,
              songIds: snapshot.songIds,
              name: snapshot.name == snapshot.base.name ? null : snapshot.name,
            )
          : (_serverPlaylistEdits.containsKey(snapshot.base.id)
              ? _resetServerPlaylistEditImpl(snapshot.base.id)
              : Future.value());

  Future<int> rehydrateSongMetadataFromLibrary(List<SongModel> librarySongs) =>
      _rehydrateSongMetadataFromLibraryImpl(librarySongs);

  Future<int> remapPlaylistSongIds(List<SongModel> librarySongs) =>
      _remapPlaylistSongIdsImpl(librarySongs);

  Future<UnavailableSongCleanupReport> previewUnavailableSongCleanup({
    required List<SongModel> librarySongs,
    required Set<String> downloadedSongIds,
  }) =>
      _cleanupUnavailableSongsImpl(
        librarySongs: librarySongs,
        downloadedSongIds: downloadedSongIds,
        apply: false,
      );

  Future<UnavailableSongCleanupReport> removeUnavailableSongs({
    required List<SongModel> librarySongs,
    required Set<String> downloadedSongIds,
  }) =>
      _cleanupUnavailableSongsImpl(
        librarySongs: librarySongs,
        downloadedSongIds: downloadedSongIds,
        apply: true,
      );
}
