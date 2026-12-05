import 'dart:async';

import 'package:flutter/material.dart';
import '../models/api_models.dart';
import '../models/download_task.dart';
import '../models/song.dart';
import '../models/websocket_models.dart';
import '../screens/main/library/library_controller.dart';
import '../services/api/connection_service.dart';
import '../services/cache/cache_manager.dart';
import '../services/download/download_manager.dart';
import '../services/offline/offline_copy_service.dart';
import '../services/offline/offline_playback_service.dart';
import '../services/playback_manager.dart';
import '../services/playlist_service.dart';
import '../utils/download_state_watcher.dart';
import '../utils/downloaded_album_metadata.dart';
import '../utils/responsive.dart';
import '../utils/song_from_model.dart';
import '../widgets/album/album_action_buttons.dart';
import '../widgets/album/album_header.dart';
import '../widgets/album/album_info_section.dart';
import '../widgets/album/album_playlist_picker_sheet.dart';
import '../widgets/album/track_list.dart';
import '../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../widgets/common/queue_action_confirmation.dart';
import '../widgets/library/genre_label.dart';
import 'offline_copy_flow.dart';
import 'playlist/widgets/error_state.dart';

class AlbumDetailScreen extends StatefulWidget {
  final AlbumModel album;
  const AlbumDetailScreen({super.key, required this.album});

  @override
  State<AlbumDetailScreen> createState() => _AlbumDetailScreenState();
}

class _AlbumDetailScreenState extends State<AlbumDetailScreen> {
  final _connection = ConnectionService();
  final _playback = PlaybackManager();
  final _offline = OfflinePlaybackService();
  final _downloads = DownloadManager();
  final _library = LibraryController();

  AlbumDetailResponse? _detail;
  bool _isLoading = true;
  String? _error;
  Set<String> _downloadedIds = {};
  Set<String> _cachedIds = {};
  StreamSubscription<WsMessage>? _wsSub;
  late final DownloadStateWatcher _downloadWatcher;

  bool get _isOfflineCopy => OfflineCopyService().isRetainedAlbum(widget.album.id);
  bool get _useOfflineTracks => _offline.isOffline || _isOfflineCopy;
  bool get _isFullyDownloaded =>
      _detail != null && _detail!.songs.every((s) => _downloadedIds.contains(s.id));

  bool _isAvailable(String id) =>
      !_useOfflineTracks || _downloadedIds.contains(id) || _cachedIds.contains(id);

  @override
  void initState() {
    super.initState();
    _downloadWatcher = DownloadStateWatcher(onChanged: _applyDownloadedIds)..start();
    _applyDownloadedIds(DownloadStateWatcher.completedSongIds(_downloads.queue));
    _loadAlbumDetail();
    _wsSub = _connection.webSocketMessages.listen(_handleSync);
  }

  @override
  void dispose() {
    _downloadWatcher.dispose();
    _wsSub?.cancel();
    super.dispose();
  }

  void _applyDownloadedIds(Set<String> ids) {
    if (!mounted) return;
    if (_downloadedIds.length == ids.length && _downloadedIds.containsAll(ids)) return;
    setState(() => _downloadedIds = ids);
  }

  Future<void> _loadCachedSongs() async {
    final songs = _detail?.songs;
    if (songs == null) return;
    final cache = CacheManager();
    final cached = {
      for (final s in songs)
        if (await cache.isSongCached(s.id)) s.id,
    };
    if (mounted) setState(() => _cachedIds = cached);
  }

  Future<void> _loadAlbumDetail() async {
    if (_offline.isOfflineModeEnabled || _isOfflineCopy) {
      _buildFromDownloads();
      unawaited(_showOfflineCopyNoticeIfNeeded());
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final detail = await _connection.libraryReadFacade.getAlbumDetail(widget.album.id);
      if (detail == null) throw StateError('Album not found');
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _isLoading = false;
      });
      await _loadCachedSongs();
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'Failed to load album: $e';
        });
      }
    }
  }

  Future<void> _showOfflineCopyNoticeIfNeeded() async {
    final offlineCopy = OfflineCopyService();
    if (!_isOfflineCopy ||
        !await offlineCopy.claimNotice('album', widget.album.id) ||
        !mounted) {
      return;
    }
    final remove = await showOfflineCopyNotice(
      context,
      itemType: 'album',
      removeLabel: 'Remove download',
    );
    if (!remove || !mounted) return;
    await _downloads.deleteAlbumDownloads(widget.album.id);
    await offlineCopy.forgetAlbum(
      widget.album.id,
      _detail?.songs.map((s) => s.id) ?? const <String>[],
    );
    await _library.refreshOfflineCopyState();
    if (mounted) Navigator.pop(context);
  }

  void _buildFromDownloads() {
    final tasks = _downloads.queue
        .where((t) => t.status == DownloadStatus.completed && t.albumId == widget.album.id)
        .toList();
    final songs = [
      for (final t in tasks)
        SongModel(
          id: t.songId,
          title: t.title,
          artist: t.artist,
          genre: t.genre,
          albumId: t.albumId,
          duration: t.duration,
          trackNumber: t.trackNumber,
        ),
    ]..sort((a, b) => (a.trackNumber ?? 999).compareTo(b.trackNumber ?? 999));

    setState(() {
      _detail = AlbumDetailResponse(
        id: widget.album.id,
        title: tasks.isNotEmpty ? (tasks.first.albumName ?? widget.album.title) : widget.album.title,
        artist: tasks.isEmpty ? widget.album.artist : resolveDownloadedAlbumArtist(tasks),
        songs: songs,
        coverArt: null,
        year: null,
      );
      _isLoading = false;
    });
  }

  void _handleSync(WsMessage message) {
    final isSync = message.type == WsMessageType.syncTokenAdvanced ||
        message.type == WsMessageType.libraryUpdated;
    if (isSync && mounted && !_isLoading && !_offline.isOfflineModeEnabled) {
      unawaited(_loadAlbumDetail());
    }
  }

  Future<void> _retryConnection() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    if (await _connection.tryRestoreConnection()) {
      await _loadAlbumDetail();
    } else if (mounted) {
      setState(() {
        _isLoading = false;
        _error = 'Cannot connect to the server. You are offline.';
      });
    }
  }

  List<Song> _toSongs(Iterable<SongModel> models) {
    final title = _detail?.title ?? widget.album.title;
    final artist = _detail?.artist ?? widget.album.artist;
    return [
      for (final m in models)
        songFromModel(m, album: title, albumId: widget.album.id, albumArtist: artist),
    ];
  }

  List<SongModel> get _playableSongs {
    final songs = _detail?.songs ?? const <SongModel>[];
    return _useOfflineTracks ? songs.where((s) => _isAvailable(s.id)).toList() : songs;
  }

  void _downloadAlbum() {
    if (_detail == null || _connection.apiClient == null) return;
    for (final s in _detail!.songs) {
      if (_downloadedIds.contains(s.id)) continue;
      _downloads.downloadSong(
        songId: s.id,
        title: s.title,
        artist: s.artist,
        genre: s.genre,
        albumId: s.albumId,
        albumName: widget.album.title,
        albumArtist: widget.album.artist,
        albumArt: '',
        duration: s.duration,
        trackNumber: s.trackNumber,
        totalBytes: 0,
      );
    }
  }

  Future<void> _confirmRemoveDownloads() async {
    if (await confirmRemoveDownloads(context, name: widget.album.title, itemType: 'album') &&
        mounted) {
      await _downloads.deleteAlbumDownloads(widget.album.id);
    }
  }

  Future<void> _cancelAlbumDownload() async {
    await _downloads.deleteSongDownloads(_detail?.songs.map((s) => s.id) ?? const <String>[]);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Album download cancelled and removed'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _playAlbum({bool shuffle = false, SongModel? tapped, int? index}) async {
    final playable = _playableSongs;
    if (playable.isEmpty) return;
    final songs = _toSongs(playable);
    final sourceId = PlaybackManager.albumSource(widget.album.id);
    try {
      unawaited(_library.markAlbumPlayed(widget.album.id));
      if (tapped != null) {
        final start = _useOfflineTracks
            ? playable.indexWhere((s) => s.id == tapped.id).clamp(0, playable.length - 1)
            : (index ?? 0);
        await _playback.playTappedSong(songs, index: start, sourceId: sourceId);
      } else if (shuffle) {
        await _playback.playShuffled(songs, sourceId: sourceId);
      } else {
        await _playback.playSongs(songs, sourceId: sourceId);
      }
    } catch (_) {}
  }

  void _addToQueue() {
    final songs = _detail?.songs;
    if (songs == null || songs.isEmpty) return;
    final allSongs = _toSongs(songs);
    try {
      showQueueAdditionToast(
        context,
        message: 'Added to end of queue',
        firstIndex: _playback.addAllToQueue(allSongs),
        count: allSongs.length,
      );
    } catch (_) {}
  }

  Future<void> _addToPlaylist() async {
    final songs = _detail?.songs;
    if (songs == null || songs.isEmpty) return;
    final result = await showAlbumPlaylistPicker(
      context: context,
      album: widget.album,
      songs: songs,
      connectionService: _connection,
    );
    if (!mounted || result == null) return;
    final msg = 'Added to playlist "${result.playlistName}"';
    if (result.addedSongIds.isEmpty) {
      showQueueActionConfirmation(context, message: msg);
      return;
    }
    showUndoToast(
      context,
      msg,
      onUndo: () async {
        final svc = PlaylistService();
        for (final id in result.addedSongIds) {
          await svc.removeSongFromPlaylist(playlistId: result.playlistId, songId: id);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? ErrorState(message: _error!, onRetry: _retryConnection, roomy: true)
                : _buildContent(),
      );

  Widget _buildContent() {
    final detail = _detail;
    if (detail == null) return const Center(child: Text('No album data'));
    final songs = detail.songs;
    final fullyDownloaded = _isFullyDownloaded;

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          expandedHeight: detailHeaderHeight(context),
          pinned: true,
          flexibleSpace: AlbumArtworkHeader(
            coverArt: detail.coverArt ?? widget.album.coverArt,
            albumTitle: detail.title,
            albumId: widget.album.id,
          ),
        ),
        SliverToBoxAdapter(
          child: AlbumInfoSection(
            albumTitle: detail.title,
            albumArtist: detail.artist,
            year: detail.year,
            songCount: songs.length,
            totalDurationSeconds: songs.fold<int>(0, (sum, s) => sum + s.duration),
            genre: genreDetail(_library.state.albumGenres(widget.album.id)),
          ),
        ),
        if (_isOfflineCopy)
          const SliverToBoxAdapter(child: OfflineCopyBanner(itemType: 'album')),
        SliverToBoxAdapter(
          child: AlbumActionButtons(
            albumId: widget.album.id,
            isAlbumFullyDownloaded: fullyDownloaded,
            hasSongs: songs.isNotEmpty,
            isPinned: _library.state.isAlbumPinned(widget.album.id),
            songIds: songs.map((s) => s.id).toList(),
            onDownloadAlbum: songs.isEmpty
                ? null
                : (fullyDownloaded ? _confirmRemoveDownloads : _downloadAlbum),
            onCancelDownload: _cancelAlbumDownload,
            onAddToPlaylist: _addToPlaylist,
            onAddToQueue: _addToQueue,
            onShuffleAll: () => _playAlbum(shuffle: true),
            onPlayAll: _playAlbum,
            onTogglePin: () async {
              await _library.togglePinAlbum(widget.album.id);
              if (mounted) setState(() {});
            },
          ),
        ),
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (_, i) {
              final track = songs[i];
              final available = _isAvailable(track.id);
              return TrackListItem(
                track: track,
                onTap: available ? () => _playAlbum(tapped: track, index: i) : null,
                isCurrentTrack: false,
                isDownloaded: _downloadedIds.contains(track.id),
                isCached: _cachedIds.contains(track.id),
                isAvailable: available,
                albumName: detail.title,
                albumArtist: widget.album.artist,
              );
            },
            childCount: songs.length,
          ),
        ),
        SliverPadding(padding: EdgeInsets.only(bottom: getMiniPlayerScrollBottomPadding(context))),
      ],
    );
  }
}
