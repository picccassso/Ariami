import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../../models/websocket_models.dart';
import '../../services/api/connection_service.dart';
import '../../services/download/download_manager.dart';
import '../../services/offline/offline_copy_service.dart';
import '../../services/offline/offline_playback_service.dart';
import '../../services/playback_manager.dart';
import '../../services/playlist_service.dart';
import '../../utils/download_state_watcher.dart';
import '../../widgets/common/queue_action_confirmation.dart';
import '../main/library/library_controller.dart';
import '../offline_copy_flow.dart';
import 'playlist_detail/playlist_detail_body.dart';
import 'playlist_detail/playlist_song_resolver.dart';
import 'utils/playlist_helpers.dart';
import 'widgets/widgets.dart';

class PlaylistDetailScreen extends StatefulWidget {
  final String playlistId;
  const PlaylistDetailScreen({super.key, required this.playlistId});

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  final _playlists = PlaylistService();
  final _connection = ConnectionService();
  final _offline = OfflinePlaybackService();
  final _offlineCopy = OfflineCopyService();
  final _downloads = DownloadManager();
  final _library = LibraryController();
  final _resolver = PlaylistSongResolver();
  late final DownloadStateWatcher _downloadWatcher;
  StreamSubscription<WsMessage>? _wsSub;

  PlaylistModel? _playlist;
  List<SongModel> _songs = [];
  bool _isLoading = true, _isSongsLoading = false, _isReorderMode = false, _pendingSyncRefresh = false;
  String? _errorMessage;
  Set<String> _downloadedIds = {};
  final AlbumInfoMap _albumInfoMap = {};

  String get _sourceId =>
      PlaybackManager.playlistSource(_playlists.getServerPlaylistId(widget.playlistId) ?? widget.playlistId);
  bool get _isOfflineCopy => _offlineCopy.isRetainedPlaylist(widget.playlistId);
  bool get _useOfflineTracks => _offline.isOffline || _isOfflineCopy;
  List<SongModel> get _matchedSongs => _resolver.matchedSongs(_songs, _downloadedIds);
  bool get _isFullyDownloaded =>
      _matchedSongs.isNotEmpty && _matchedSongs.every((s) => _downloadedIds.contains(s.id));

  @override
  void initState() {
    super.initState();
    _downloadWatcher = DownloadStateWatcher(onChanged: _applyDownloadedIds)..start();
    _applyDownloadedIds(DownloadStateWatcher.completedSongIds(_downloads.queue));
    unawaited(_loadPlaylist().then((_) => _showOfflineCopyNoticeIfNeeded()));
    _playlists.addListener(_onPlaylistsChanged);
    _wsSub = _connection.webSocketMessages.listen(_onSyncMessage);
  }

  @override
  void dispose() {
    _downloadWatcher.dispose();
    _playlists.removeListener(_onPlaylistsChanged);
    _wsSub?.cancel();
    super.dispose();
  }

  void _onPlaylistsChanged() => unawaited(_refreshPlaylistData());

  void _applyDownloadedIds(Set<String> ids) {
    if (!mounted) return;
    if (_downloadedIds.length == ids.length && _downloadedIds.containsAll(ids)) return;
    setState(() => _downloadedIds = ids);
  }

  void _onSyncMessage(WsMessage msg) {
    if (msg.type != WsMessageType.syncTokenAdvanced && msg.type != WsMessageType.libraryUpdated) return;
    if (!mounted || _playlist == null || _isLoading || _isSongsLoading) {
      _pendingSyncRefresh = true;
      return;
    }
    unawaited(_reloadFromSync());
  }

  Future<List<SongModel>> _resolveSongs(List<String> songIds) async {
    final songs = await _resolver.resolveSongs(
      playlist: _playlist,
      songIds: songIds,
      albumInfoMap: _albumInfoMap,
      isOffline: _offline.isOffline,
    );
    if (!_offline.isOffline && _connection.apiClient != null) {
      unawaited(_resolver.loadAlbumInfo(_albumInfoMap).then((_) {
        if (mounted) setState(() {});
      }));
    }
    return songs;
  }

  Future<void> _reloadFromSync() async {
    final p = _playlist;
    if (p == null) return;
    final songs = await _resolveSongs(p.songIds);
    if (!mounted) return;
    setState(() => _songs = songs);
    _pendingSyncRefresh = false;
  }

  Future<void> _refreshPlaylistData() async {
    final p = _playlists.getPlaylist(widget.playlistId);
    if (p == null) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final cur = {for (final s in _songs) s.id};
    final next = p.songIds.toSet();
    final songs = (cur.length != next.length || !cur.containsAll(next))
        ? await _resolveSongs(p.songIds)
        : _resolver.buildFromStoredMetadata(
            p.songIds,
            p,
            _albumInfoMap,
            preferred: {for (final s in _songs) s.id: s},
          );
    if (!mounted) return;
    setState(() {
      _playlist = p;
      _songs = songs;
    });
  }

  void _setLoadError(String message) {
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _errorMessage = message;
    });
  }

  Future<void> _loadPlaylist() async {
    var p = _playlists.getPlaylist(widget.playlistId);
    if (p == null) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
      try {
        await _playlists.loadPlaylists();
        p = _playlists.getPlaylist(widget.playlistId);
      } catch (e) {
        return _setLoadError('Failed to load playlist: $e');
      }
      if (p == null) return _setLoadError('Playlist not found');
    }

    final initial = _resolver.buildFromStoredMetadata(p.songIds, p, _albumInfoMap);
    final needsMeta = _resolver.needsLibraryMetadata(initial);
    if (!mounted) return;
    setState(() {
      _playlist = p;
      _songs = initial;
      _isLoading = false;
      _isSongsLoading = needsMeta;
    });

    final songs = await _resolveSongs(p.songIds);
    if (!mounted) return;
    setState(() {
      _songs = songs;
      _isSongsLoading = false;
    });
    if (_pendingSyncRefresh) await _reloadFromSync();
  }

  Future<void> _showOfflineCopyNoticeIfNeeded() async {
    if (!_isOfflineCopy || !await _offlineCopy.claimNotice('playlist', widget.playlistId) || !mounted) return;
    final remove = await showOfflineCopyNotice(context, itemType: 'playlist', removeLabel: 'Remove downloads');
    if (!remove || !mounted) return;
    await _downloads.deleteSongDownloads(_playlist?.songIds ?? const []);
    await _offlineCopy.forgetPlaylist(widget.playlistId);
    await _library.refreshOfflineCopyState();
    if (mounted) Navigator.of(context).pop();
  }

  void _downloadPlaylist() {
    final baseUrl = _connection.apiClient?.baseUrl;
    if (baseUrl == null) return;
    for (final s in _matchedSongs.where((s) => !_downloadedIds.contains(s.id))) {
      final albumId = s.albumId ?? _playlist?.songAlbumIds[s.id];
      final info = albumId != null ? _albumInfoMap[albumId] : null;
      _downloads.downloadSong(
        songId: s.id,
        title: s.title,
        artist: s.artist,
        genre: s.genre,
        albumId: albumId,
        albumName: info?.name,
        albumArtist: info?.artist,
        albumArt: albumId != null ? '$baseUrl/artwork/$albumId' : '',
        duration: s.duration,
        trackNumber: s.trackNumber,
        totalBytes: 0,
      );
    }
  }

  Future<void> _removeDownloads({required bool confirm}) async {
    if (confirm) {
      final ok = await confirmRemoveDownloads(context, name: _playlist?.name ?? 'this playlist', itemType: 'playlist');
      if (!ok || !mounted) return;
    }
    await _downloads.deleteSongDownloads([for (final s in _songs) s.id]);
    if (!confirm && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Playlist download cancelled and removed'), duration: Duration(seconds: 2)),
      );
    }
  }

  Future<void> _play({bool shuffle = false, SongModel? tapped, int? index}) {
    final songs = _useOfflineTracks ? [for (final s in _songs) if (_downloadedIds.contains(s.id)) s] : _songs;
    int? tappedIndex;
    if (tapped != null) {
      final found = _useOfflineTracks ? songs.indexWhere((s) => s.id == tapped.id) : index;
      tappedIndex = (found == null || found < 0) ? 0 : found;
    }
    return playPlaylistSongs(
      playlistId: widget.playlistId,
      sourceId: _sourceId,
      songs: songs,
      albumInfoMap: _albumInfoMap,
      shuffle: shuffle,
      tappedIndex: tappedIndex,
    );
  }

  Future<void> _editPlaylist() async {
    final p = _playlist;
    if (p == null) return;
    final res = await showEditPlaylistDialog(context, p);
    if (res != null && mounted) {
      await _playlists.updatePlaylist(
        id: p.id,
        name: res.name,
        description: res.description,
        customImagePath: res.newImagePath,
        clearCustomImage: res.clearCustomImage,
      );
    }
  }

  Future<void> _deletePlaylist() async {
    final p = _playlist;
    if (p == null) return;
    final imported = _playlists.isImportedFromServer(p.id);
    final action = await showDeletePlaylistDialog(context, p, isImported: imported);
    if (action == DeletePlaylistAction.cancel || !mounted) return;

    _playlists.removeListener(_onPlaylistsChanged);
    await (imported
        ? _playlists.deleteImportedPlaylist(p.id, restoreServerVersion: action == DeletePlaylistAction.restore)
        : _playlists.deletePlaylist(p.id));
    if (mounted) Navigator.of(context).pop();
  }

  void _showMoreActions() {
    final p = _playlist;
    if (p == null) return;
    final pinned = _library.state.isPlaylistPinned(p.id);
    showPlaylistMoreActionsSheet(
      context: context,
      playlist: p,
      songCount: _songs.length,
      items: [
        sheetActionTile(
          context,
          pinned ? Icons.push_pin : Icons.push_pin_outlined,
          pinned ? 'Unpin Playlist' : 'Pin Playlist',
          () => unawaited(_library.togglePinPlaylist(p.id).then((_) {
            if (mounted) setState(() {});
          })),
        ),
        sheetActionTile(context, Icons.edit_outlined, 'Edit Playlist', () => unawaited(_editPlaylist())),
        sheetActionTile(
          context,
          Icons.delete_outline_rounded,
          'Delete Playlist',
          () => unawaited(_deletePlaylist()),
          color: Colors.red,
        ),
      ],
    );
  }

  Future<void> _removeSong(SongModel song) async {
    final before = _playlists.getPlaylist(widget.playlistId)?.songIds;
    await _playlists.removeSongFromPlaylist(playlistId: widget.playlistId, songId: song.id);
    if (before == null || !mounted) return;
    showUndoToast(
      context,
      'Removed "${song.title}"',
      onUndo: () => unawaited(_playlists.restorePlaylistSongs(widget.playlistId, before)),
    );
  }

  @override
  Widget build(BuildContext context) => PlaylistDetailBody(
        isLoading: _isLoading,
        errorMessage: _errorMessage,
        onRetry: _loadPlaylist,
        playlist: _playlist,
        songs: _songs,
        isReorderMode: _isReorderMode,
        isSongsLoading: _isSongsLoading,
        banner: _isOfflineCopy ? const OfflineCopyBanner(itemType: 'playlist') : null,
        downloadedSongIds: _downloadedIds,
        isSongAvailable: (s) => !_useOfflineTracks || _downloadedIds.contains(s.id),
        albumInfoMap: _albumInfoMap,
        connectionService: _connection,
        actionButtons: PlaylistActionButtons(
          sourceId: _sourceId,
          isPlaylistFullyDownloaded: _isFullyDownloaded,
          hasSongs: _songs.isNotEmpty,
          canReorder: _songs.length > 1,
          isReorderMode: _isReorderMode,
          songIds: [for (final s in _songs) s.id],
          onDownloadPlaylist: _songs.isEmpty
              ? null
              : (_isFullyDownloaded ? () => _removeDownloads(confirm: true) : _downloadPlaylist),
          onCancelDownload: () => _removeDownloads(confirm: false),
          onPlay: _play,
          onShuffle: () => _play(shuffle: true),
          onToggleReorder: () => setState(() => _isReorderMode = !_isReorderMode),
          onAddSongs: () => openAddSongsScreen(
            context: context,
            playlistId: widget.playlistId,
            playlistName: _playlist?.name ?? 'Playlist',
            existingSongIds: _playlist?.songIds.toSet() ?? const {},
            loadSongs: _connection.libraryReadFacade.getSongs,
          ),
          onMoreActions: _showMoreActions,
        ),
        onReorderItem: (oldIdx, newIdx) => unawaited(_playlists.reorderSongs(
          playlistId: widget.playlistId,
          oldIndex: oldIdx,
          newIndex: legacyReorderIndex(oldIdx, newIdx),
        )),
        onPlayTrack: (song, index) => _play(tapped: song, index: index),
        onRemoveSong: _removeSong,
      );
}
