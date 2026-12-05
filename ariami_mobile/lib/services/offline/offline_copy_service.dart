import 'package:shared_preferences/shared_preferences.dart';
import '../../models/download_task.dart';

class OfflineCopyService {
  static const _retainedSongIdsKey = 'offline_copy_song_ids';
  static const _retainedAlbumIdsKey = 'offline_copy_album_ids';
  static const _retainedPlaylistIdsKey = 'offline_copy_playlist_ids';
  static const _shownNoticeIdsKey = 'offline_copy_shown_notice_ids';

  static final OfflineCopyService _instance = OfflineCopyService._internal();
  factory OfflineCopyService() => _instance;
  OfflineCopyService._internal();

  final Set<String> _retainedSongIds = {};
  final Set<String> _retainedAlbumIds = {};
  final Set<String> _retainedPlaylistIds = {};
  final Set<String> _shownNoticeIds = {};
  bool _isInitialized = false;

  Set<String> get retainedSongIds => Set.unmodifiable(_retainedSongIds);
  Set<String> get retainedAlbumIds => Set.unmodifiable(_retainedAlbumIds);
  Set<String> get retainedPlaylistIds => Set.unmodifiable(_retainedPlaylistIds);

  bool isRetainedSong(String songId) => _retainedSongIds.contains(songId);
  bool isRetainedAlbum(String albumId) => _retainedAlbumIds.contains(albumId);
  bool isRetainedPlaylist(String playlistId) =>
      _retainedPlaylistIds.contains(playlistId);

  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;

    final prefs = await SharedPreferences.getInstance();
    _retainedSongIds.addAll(prefs.getStringList(_retainedSongIdsKey) ?? []);
    _retainedAlbumIds.addAll(prefs.getStringList(_retainedAlbumIdsKey) ?? []);
    _retainedPlaylistIds
        .addAll(prefs.getStringList(_retainedPlaylistIdsKey) ?? []);
    _shownNoticeIds.addAll(prefs.getStringList(_shownNoticeIdsKey) ?? []);
  }

  Future<void> reconcileAlbums({
    required Iterable<DownloadTask> tasks,
    required Set<String> serverSongIds,
    required Set<String> serverAlbumIds,
  }) async {
    await initialize();

    final completed =
        tasks.where((t) => t.status == DownloadStatus.completed).toList();
    final albums = {
      for (final t in completed)
        if (t.albumId != null && !serverAlbumIds.contains(t.albumId))
          t.albumId!,
    };
    final songs = {
      for (final t in completed)
        if (!serverSongIds.contains(t.songId) ||
            (t.albumId != null && albums.contains(t.albumId)))
          t.songId,
    };

    _retainedSongIds
      ..clear()
      ..addAll(songs);
    _retainedAlbumIds
      ..clear()
      ..addAll(albums);
    await _persist();
  }

  Future<void> reconcilePlaylists(Set<String> retainedPlaylistIds) async {
    await initialize();
    _retainedPlaylistIds
      ..clear()
      ..addAll(retainedPlaylistIds);
    await _persist();
  }

  Future<void> forgetAlbum(String albumId, Iterable<String> songIds) async {
    await initialize();
    _retainedAlbumIds.remove(albumId);
    _retainedSongIds.removeAll(songIds);
    await _persist();
  }

  Future<void> forgetPlaylist(String playlistId) async {
    await initialize();
    _retainedPlaylistIds.remove(playlistId);
    await _persist();
  }

  void resetToDefaults() {
    _retainedSongIds.clear();
    _retainedAlbumIds.clear();
    _retainedPlaylistIds.clear();
    _shownNoticeIds.clear();
    _isInitialized = false;
  }

  Future<bool> claimNotice(String itemType, String itemId) async {
    await initialize();
    if (!_shownNoticeIds.add('$itemType:$itemId')) return false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_shownNoticeIdsKey, _shownNoticeIds.toList());
    return true;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setStringList(_retainedSongIdsKey, _retainedSongIds.toList()),
      prefs.setStringList(_retainedAlbumIdsKey, _retainedAlbumIds.toList()),
      prefs.setStringList(
        _retainedPlaylistIdsKey,
        _retainedPlaylistIds.toList(),
      ),
    ]);
  }
}
