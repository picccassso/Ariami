import 'dart:typed_data';

import 'package:ariami_core/services/stats/credited_artist_splitter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/api_models.dart';
import '../models/song.dart';
import '../models/song_stats.dart';
import '../screens/main/library/library_controller.dart';
import '../services/api/connection_service.dart';
import '../services/artist_image_service.dart';
import '../services/offline/offline_playback_service.dart';
import '../services/playback_manager.dart';
import '../services/playlist_service.dart';
import '../services/stats/streaming_stats_service.dart';
import '../utils/constants.dart';
import '../utils/image_content_type.dart';
import '../utils/image_upload.dart';
import '../utils/responsive.dart';
import '../utils/song_from_model.dart';
import '../widgets/collection_play_buttons.dart';
import '../widgets/common/cached_artwork.dart';
import '../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../widgets/common/sleeve_header.dart';
import '../widgets/library/album_grid_item.dart';
import '../widgets/library/playlist_card.dart';
import '../widgets/library/song_list_item.dart';

class ArtistDetailScreen extends StatelessWidget {
  const ArtistDetailScreen({super.key, required this.artistName});
  final String artistName;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          LibraryController(),
          PlaylistService(),
          StreamingStatsService(),
          ArtistImageService(),
        ]),
        builder: (context, _) => _buildContent(context),
      );

  Widget _buildContent(BuildContext context) {
    final library = LibraryController();
    final albums = library.artistAlbums(artistName);
    final playlists = library.playlistsWithArtist(artistName);
    final tracks = library.artistTracks(artistName);
    final appearsOn = library.artistAppearsOn(artistName);

    if (albums.isEmpty && playlists.isEmpty && tracks.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(artistName)),
        body: Center(
          child: Text(
            "This artist isn't in your library.",
            style: TextStyle(fontSize: 16, color: Colors.grey[600]),
          ),
        ),
      );
    }

    final topTracks = _topTracks(tracks, StreamingStatsService().getAllStats());
    final artworkAlbum = [...albums, ...appearsOn]
        .cast<AlbumModel?>()
        .firstWhere((a) => a?.coverArt?.trim().isNotEmpty == true, orElse: () => null);
    final sourceId = PlaybackManager.artistSource(artistName);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: detailHeaderHeight(context),
            title: Builder(
              builder: (ctx) {
                final s = ctx.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
                final opacity = (s != null && s.maxExtent > s.minExtent)
                    ? (1 - ((s.currentExtent - s.minExtent) / (s.maxExtent - s.minExtent)) * 4).clamp(0.0, 1.0)
                    : 1.0;
                return Opacity(opacity: opacity, child: Text(artistName));
              },
            ),
            flexibleSpace: SleeveHeader(
              cover: _ArtistHeaderArtwork(
                artistName: artistName,
                album: artworkAlbum,
                song: tracks.isEmpty ? null : tracks.first,
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SleeveTitle(
                    title: artistName,
                    meta: 'Artist, ${_plural(albums.length, 'album')}, '
                        '${_plural(playlists.length, 'playlist')}, '
                        '${_plural(tracks.length, 'song')}',
                    padding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      CollectionPlayButton(sourceId: sourceId, onPlay: tracks.isEmpty ? null : () => _play(tracks)),
                      const SizedBox(width: 12),
                      CollectionShuffleButton(sourceId: sourceId, onShuffle: tracks.isEmpty ? null : () => _play(tracks, shuffle: true)),
                      const SizedBox(width: 8),
                      _ArtistPhotoMenu(artistName: artistName),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (topTracks.isNotEmpty) ...[
            _sectionTitle(context, 'Top songs'),
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (_, i) => _buildTrackItem(topTracks[i], topTracks, i),
                childCount: topTracks.length,
              ),
            ),
          ],
          _sectionTitle(context, 'Albums'),
          if (albums.isEmpty) _emptyLine('No albums by this artist in your library.') else _albumGrid(context, albums),
          if (appearsOn.isNotEmpty) ...[
            _sectionTitle(context, 'Appears on'),
            _albumGrid(context, appearsOn),
          ],
          _sectionTitle(context, 'Playlists'),
          if (playlists.isEmpty)
            _emptyLine('Not on any playlists yet.')
          else
            _cardGrid(
              playlists,
              (p) => PlaylistCard(
                key: ValueKey('playlist-${p.id}'),
                playlist: p,
                albumIds: p.songAlbumIds.values.toList(),
                onTap: () => Navigator.of(context).pushNamed('/playlist', arguments: p.id),
              ),
            ),
          SliverPadding(padding: EdgeInsets.only(bottom: getMiniPlayerScrollBottomPadding(context))),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Text(title, style: AppTheme.heading(22, color: context.colors.textPrimary)),
        ),
      );

  Widget _emptyLine(String message) => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text(message, style: TextStyle(fontSize: 13, color: Colors.grey[600])),
        ),
      );

  Widget _albumGrid(BuildContext context, List<AlbumModel> albums) => _cardGrid(
        albums,
        (a) => AlbumGridItem(
          key: ValueKey('album-${a.id}'),
          album: a,
          artistLinkEnabled: false,
          onTap: () => Navigator.of(context).pushNamed('/album', arguments: a),
        ),
      );

  Widget _cardGrid<T>(List<T> items, Widget Function(T) buildItem) => SliverPadding(
        padding: const EdgeInsets.all(16),
        sliver: SliverGrid(
          gridDelegate: responsiveCardGridDelegate(),
          delegate: SliverChildBuilderDelegate((_, i) => buildItem(items[i]), childCount: items.length),
        ),
      );

  Widget _buildTrackItem(SongModel track, List<SongModel> tracks, int index) {
    final state = LibraryController().state;
    final isOffline = OfflinePlaybackService().isOfflineModeEnabled;
    final isDownloaded = state.isSongDownloaded(track.id);
    final isCached = state.isSongCached(track.id);
    final isAvailable = !isOffline || isDownloaded || isCached;
    final album = _albumFor(track.albumId);

    return SongListItem(
      key: ValueKey('song-${track.id}'),
      song: track,
      onTap: isAvailable ? () => _play(tracks, tapped: track, index: index) : null,
      isDownloaded: isDownloaded,
      isCached: isCached,
      isAvailable: isAvailable,
      isOfflineCopy: state.isOfflineCopySong(track.id),
      albumName: album?.title,
      albumArtist: album?.artist,
      artistLinkEnabled: false,
    );
  }

  List<SongModel> _availableTracks(List<SongModel> tracks) {
    if (!OfflinePlaybackService().isOfflineModeEnabled) return tracks;
    final state = LibraryController().state;
    return [for (final t in tracks) if (state.isSongDownloaded(t.id) || state.isSongCached(t.id)) t];
  }

  Song _toSong(SongModel model) {
    final album = _albumFor(model.albumId);
    return songFromModel(model, album: album?.title, albumArtist: album?.artist);
  }

  void _play(List<SongModel> tracks, {bool shuffle = false, SongModel? tapped, int? index}) {
    final isOffline = OfflinePlaybackService().isOfflineModeEnabled;
    final queueTracks = isOffline ? _availableTracks(tracks) : tracks;
    if (queueTracks.isEmpty) return;
    final songs = [for (final t in queueTracks) _toSong(t)];
    final sourceId = PlaybackManager.artistSource(artistName);
    if (tapped != null) {
      final start = isOffline
          ? queueTracks.indexWhere((s) => s.id == tapped.id).clamp(0, queueTracks.length - 1)
          : (index ?? 0);
      PlaybackManager().playTappedSong(songs, index: start, sourceId: sourceId);
    } else if (shuffle) {
      PlaybackManager().playShuffled(songs, sourceId: sourceId);
    } else {
      PlaybackManager().playSongs(songs, sourceId: sourceId);
    }
  }

  AlbumModel? _albumFor(String? id) => id == null
      ? null
      : LibraryController().state.albums.cast<AlbumModel?>().firstWhere((a) => a?.id == id, orElse: () => null);

  String _plural(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
}

List<SongModel> _topTracks(List<SongModel> tracks, List<SongStats> stats) {
  final byId = {for (final s in stats) s.songId: s};
  final ranked = [
    for (var i = 0; i < tracks.length; i++)
      (track: tracks[i], plays: byId[tracks[i].id]?.playCount ?? 0, listened: byId[tracks[i].id]?.totalTime ?? Duration.zero, index: i),
  ]..sort((a, b) {
      if (a.plays != b.plays) return b.plays.compareTo(a.plays);
      if (a.listened != b.listened) return b.listened.compareTo(a.listened);
      return a.index.compareTo(b.index);
    });
  return [for (final e in ranked.take(10)) e.track];
}

class _ArtistHeaderArtwork extends StatelessWidget {
  const _ArtistHeaderArtwork({required this.artistName, required this.album, required this.song});
  final String artistName;
  final AlbumModel? album;
  final SongModel? song;

  Widget _cover(String key, String albumId, String? url, Widget fallback) => CachedArtwork(
        key: ValueKey(key),
        albumId: albumId,
        artworkUrl: url,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        fallback: fallback,
        fallbackIcon: Icons.person_rounded,
      );

  @override
  Widget build(BuildContext context) {
    final api = ConnectionService().apiClient;
    final version = ArtistImageService().artistImageVersion(artistName);
    final placeholder = Container(
      color: Colors.grey[800],
      child: const Center(child: Icon(Icons.person_rounded, size: 80, color: Colors.white)),
    );
    final songArt = song == null
        ? placeholder
        : _cover('artist-header-song-${song!.id}', 'song_${song!.id}', api == null ? null : '${api.baseUrl}/song-artwork/${song!.id}', placeholder);
    final albumArt = album == null
        ? songArt
        : _cover('artist-header-album-${album!.id}', album!.id, album!.coverArt, songArt);
    return version == null
        ? albumArt
        : _cover(
            'artist-header-custom-$artistName-$version',
            'artist_${normalizeArtistKey(artistName)}_v$version',
            api?.artistImageUrl(artistName, version: version),
            albumArt,
          );
  }
}

class _ArtistPhotoMenu extends StatelessWidget {
  const _ArtistPhotoMenu({required this.artistName});
  final String artistName;

  @override
  Widget build(BuildContext context) {
    final hasCustom = ArtistImageService().artistImageVersion(artistName) != null;
    PopupMenuItem<String> item(String v, IconData icon, String label) => PopupMenuItem(
          value: v,
          child: Row(children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(label)]),
        );
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded),
      tooltip: 'Artist options',
      onSelected: (v) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (v == 'change') {
          _pickAndUpload(messenger);
        } else {
          _remove(messenger);
        }
      },
      itemBuilder: (_) => [
        item('change', Icons.photo_camera_rounded, 'Change photo'),
        if (hasCustom) item('remove', Icons.delete_outline_rounded, 'Remove photo'),
      ],
    );
  }

  Future<void> _pickAndUpload(ScaffoldMessengerState? messenger) async {
    PlatformFile? file;
    try {
      file = await FilePicker.pickFile(type: FileType.image);
    } catch (_) {
      return _toast(messenger, 'Could not open photo picker.');
    }
    if (file == null) return;

    Uint8List? bytes;
    try {
      bytes = await downscaleIfOversized(await file.readAsBytes());
    } catch (_) {}
    if (bytes == null || bytes.isEmpty) return _toast(messenger, 'Could not read that photo.');
    if (bytes.lengthInBytes > maxImageUploadBytes) return _toast(messenger, 'Photo is too large (max 5 MB).');

    final contentType = detectImageContentType(bytes, file.name);
    if (contentType == null) return _toast(messenger, 'Choose a JPG, PNG or WebP image.');

    try {
      await ArtistImageService().putArtistPhoto(artistName, bytes, contentType);
      _toast(messenger, 'Artist photo updated');
    } catch (_) {
      _toast(messenger, 'Could not update artist photo.');
    }
  }

  Future<void> _remove(ScaffoldMessengerState? messenger) async {
    try {
      await ArtistImageService().deleteArtistPhoto(artistName);
      _toast(messenger, 'Artist photo removed');
    } catch (_) {
      _toast(messenger, 'Could not remove artist photo.');
    }
  }

  void _toast(ScaffoldMessengerState? messenger, String message) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 3)));
  }
}
