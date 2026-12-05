import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../../services/api/connection_service.dart';
import '../../services/playback_manager.dart';
import '../../services/playlist_service.dart';
import '../../widgets/common/queue_action_confirmation.dart';
import 'playlist_detail/playlist_detail_body.dart';
import 'playlist_detail/playlist_song_resolver.dart';
import 'utils/playlist_helpers.dart';
import 'widgets/widgets.dart';

class ServerPlaylistDetailScreen extends StatefulWidget {
  final String playlistId;
  const ServerPlaylistDetailScreen({super.key, required this.playlistId});

  @override
  State<ServerPlaylistDetailScreen> createState() => _ServerPlaylistDetailScreenState();
}

class _ServerPlaylistDetailScreenState extends State<ServerPlaylistDetailScreen> {
  final _playlists = PlaylistService();
  final _connection = ConnectionService();

  ServerPlaylistEffectiveState? _playlist;
  List<SongModel> _librarySongs = [], _songs = [];
  bool _isLoading = true, _isReorderMode = false;
  String? _errorMessage;
  final AlbumInfoMap _albumInfoMap = {};

  String get _sourceId => PlaybackManager.playlistSource(widget.playlistId);

  @override
  void initState() {
    super.initState();
    _playlists.addListener(_onServiceChanged);
    unawaited(_loadPlaylist());
  }

  @override
  void dispose() {
    _playlists.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() => unawaited(_refreshResolved());

  Future<void> _loadPlaylist() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await _playlists.loadServerPlaylistEdits();
      _librarySongs = await _connection.libraryReadFacade.getSongs();
      await loadLibraryAlbumInfo(_connection, _albumInfoMap, clearFirst: true);
      await _refreshResolved();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load playlist: $e';
      });
    }
  }

  Future<void> _refreshResolved() async {
    if (_librarySongs.isEmpty) {
      try {
        _librarySongs = await _connection.libraryReadFacade.getSongs();
      } catch (_) {
        _librarySongs = const [];
      }
    }
    final liveIds = {for (final s in _librarySongs) s.id};
    final resolved = _playlists.resolveServerPlaylist(
      widget.playlistId,
      liveSongIds: liveIds.isEmpty ? null : liveIds,
    );
    if (!mounted) return;
    if (resolved == null) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Playlist not found';
      });
      return;
    }

    final byId = {for (final s in _librarySongs) s.id: s};
    setState(() {
      _playlist = resolved;
      _songs = [
        for (final id in resolved.songIds)
          byId[id] ??
              SongModel(id: id, title: PlaylistSongResolver.missingTitle, artist: 'Unknown Artist', duration: 0),
      ];
      _isLoading = false;
      _errorMessage = null;
    });
  }

  PlaylistModel _asPlaylistModel(ServerPlaylistEffectiveState p) {
    final now = DateTime.now();
    return PlaylistModel(
      id: p.base.id,
      name: p.name,
      description: p.hasEdit ? 'Edited server playlist' : null,
      songIds: p.songIds,
      createdAt: now,
      modifiedAt: now,
    );
  }

  Future<void> _play({bool shuffle = false, int? tappedIndex}) => playPlaylistSongs(
        playlistId: widget.playlistId,
        sourceId: _sourceId,
        songs: _songs,
        albumInfoMap: _albumInfoMap,
        shuffle: shuffle,
        tappedIndex: tappedIndex,
      );

  Future<void> _addSongs() async {
    final p = _playlist;
    if (p == null) return;
    await openAddSongsScreen(
      context: context,
      playlistId: widget.playlistId,
      playlistName: p.name,
      existingSongIds: p.songIds.toSet(),
      loadSongs: () async => _librarySongs.isEmpty
          ? _librarySongs = await _connection.libraryReadFacade.getSongs()
          : _librarySongs,
      onAddSong: (s) => _playlists.addSongToServerPlaylist(playlistId: widget.playlistId, songId: s.id),
      onRemoveSong: (s) => _playlists.removeSongFromServerPlaylist(playlistId: widget.playlistId, songId: s.id),
    );
  }

  Future<void> _mutateWithUndo(Future<void> Function() action, String message) async {
    final before = _playlists.resolveServerPlaylist(widget.playlistId);
    await action();
    final after = _playlists.resolveServerPlaylist(widget.playlistId);
    if (before == null ||
        !mounted ||
        (after?.hasEdit == before.hasEdit && listEquals(after?.songIds, before.songIds))) {
      return;
    }
    showUndoToast(
      context,
      message,
      onUndo: () => unawaited(_playlists.restoreServerPlaylist(before)),
    );
  }

  Future<void> _renamePlaylist() async {
    final p = _playlist;
    if (p == null) return;
    final ctrl = TextEditingController(text: p.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Playlist'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && mounted) {
      await _playlists.renameServerPlaylist(playlistId: widget.playlistId, name: name);
    }
  }

  void _showMoreActions() {
    final p = _playlist;
    if (p == null) return;
    showPlaylistMoreActionsSheet(
      context: context,
      playlist: _asPlaylistModel(p),
      songCount: _songs.length,
      artworkIds: PlaylistCoverArt.artworkIdsForSongs(_songs),
      items: [
        sheetActionTile(context, Icons.edit_outlined, 'Rename Playlist', () => unawaited(_renamePlaylist())),
        if (p.hasEdit)
          sheetActionTile(
            context,
            Icons.restore_rounded,
            'Discard Edits',
            () => unawaited(
              _mutateWithUndo(() => _playlists.resetServerPlaylistEdit(widget.playlistId), 'Edits discarded'),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _playlist;
    return PlaylistDetailBody(
      isLoading: _isLoading,
      errorMessage: _errorMessage,
      onRetry: _loadPlaylist,
      playlist: p != null ? _asPlaylistModel(p) : null,
      songs: _songs,
      isReorderMode: _isReorderMode,
      isSongAvailable: (s) => s.title != PlaylistSongResolver.missingTitle,
      albumInfoMap: _albumInfoMap,
      connectionService: _connection,
      actionButtons: PlaylistActionButtons(
        sourceId: _sourceId,
        isPlaylistFullyDownloaded: false,
        hasSongs: _songs.isNotEmpty,
        canReorder: _songs.length > 1,
        isReorderMode: _isReorderMode,
        onPlay: _play,
        onShuffle: () => _play(shuffle: true),
        onToggleReorder: () => setState(() => _isReorderMode = !_isReorderMode),
        onAddSongs: _addSongs,
        onMoreActions: _showMoreActions,
      ),
      onReorderItem: (oldIdx, newIdx) => unawaited(_playlists.reorderServerPlaylist(
        playlistId: widget.playlistId,
        oldIndex: oldIdx,
        newIndex: legacyReorderIndex(oldIdx, newIdx),
      )),
      onPlayTrack: (_, index) => _play(tappedIndex: index),
      onRemoveSong: (s) => _mutateWithUndo(
        () => _playlists.removeSongFromServerPlaylist(playlistId: widget.playlistId, songId: s.id),
        'Removed "${s.title}"',
      ),
      bottomPadding: 120,
    );
  }
}
