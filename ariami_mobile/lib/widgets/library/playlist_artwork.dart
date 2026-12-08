import 'dart:io';

import 'package:flutter/material.dart';

import '../../services/api/connection_service.dart';
import '../../utils/image_decode.dart';
import '../common/cached_artwork.dart';
import 'wrapped_playlist_cover.dart';

class PlaylistArtwork extends StatelessWidget {
  const PlaylistArtwork({
    super.key,
    required this.playlistName,
    required this.customImagePath,
    this.customImageExists,
    required this.albumIds,
    required this.isLikedSongs,
    required this.iconSize,
    this.decodeWidth,
  });

  final String playlistName;
  final String? customImagePath;
  final bool? customImageExists;
  final List<String> albumIds;
  final bool isLikedSongs;
  final double iconSize;
  final double? decodeWidth;

  static const _likedGradient = [Color(0xFF444444), Color(0xFF111111)];
  static const _gradients = [
    [Color(0xFF222222), Color(0xFF000000)],
    [Color(0xFF333333), Color(0xFF111111)],
    [Color(0xFF444444), Color(0xFF222222)],
    [Color(0xFF555555), Color(0xFF333333)],
    [Color(0xFF151515), Color(0xFF050505)],
  ];

  @override
  Widget build(BuildContext context) {
    final path = customImagePath;
    if (path == null || customImageExists == false) return _buildCollage();
    if (customImageExists == null) {
      return _AsyncFileCheck(
        path: path,
        whenExists: () => _buildFileImage(context, path),
        fallback: _buildCollage,
      );
    }
    return _buildFileImage(context, path);
  }

  Widget _buildFileImage(BuildContext context, String path) {
    Widget image(BuildContext ctx, double width) => Image(
          image: resizedForDisplay(ctx, FileImage(File(path)), width),
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _buildCollage(),
        );
    return decodeWidth != null
        ? image(context, decodeWidth!)
        : LayoutBuilder(builder: (ctx, c) => image(ctx, c.maxWidth));
  }

  Widget _buildCollage() {
    final wrapped = WrappedPlaylistCover.forPlaylistName(playlistName);
    if (wrapped != null) return wrapped;
    if (albumIds.isEmpty) return _buildFallbackArt();
    if (albumIds.length == 1) return _buildTileImage(albumIds[0]);
    Widget tile(int i) =>
        Expanded(child: AspectRatio(aspectRatio: 1, child: _buildTileImage(albumIds[i])));
    if (albumIds.length < 4) return Row(children: [tile(0), tile(1)]);
    return Column(
      children: [
        Expanded(child: Row(children: [tile(0), tile(1)])),
        Expanded(child: Row(children: [tile(2), tile(3)])),
      ],
    );
  }

  Widget _buildTileImage(String artworkId) {
    final conn = ConnectionService();
    final apiBase = conn.apiClient?.baseUrl;
    final hasServer =
        apiBase != null || (conn.serverInfo?.baseUrl.isNotEmpty ?? false);

    String? urlFor(String segment, String id) {
      if (!hasServer) return null;
      final enc = Uri.encodeComponent(id);
      return apiBase != null ? '$apiBase/$segment/$enc' : '/api/$segment/$enc';
    }

    CachedArtwork tile(String id, String? u, Widget fb) => CachedArtwork(
          albumId: id,
          artworkUrl: u,
          fit: BoxFit.cover,
          fallback: fb,
          sizeHint: ArtworkSizeHint.thumbnail,
        );

    if (artworkId.startsWith('a:')) {
      final split = artworkId.indexOf('|s:');
      final albumId =
          split == -1 ? artworkId.substring(2) : artworkId.substring(2, split);
      final songId = split == -1 ? null : artworkId.substring(split + 3);
      final fbUrl =
          songId != null && songId.isNotEmpty ? urlFor('song-artwork', songId) : null;
      final fb = fbUrl != null
          ? tile('song_$songId', fbUrl, _buildFallbackArt())
          : _buildFallbackArt();
      return tile(albumId, urlFor('artwork', albumId), fb);
    }
    if (artworkId.startsWith('s:')) {
      final songId = artworkId.substring(2);
      return tile('song_$songId', urlFor('song-artwork', songId), _buildFallbackArt());
    }
    if (artworkId.startsWith('song_')) {
      return tile(artworkId, urlFor('song-artwork', artworkId.substring(5)), _buildFallbackArt());
    }
    return tile(artworkId, urlFor('artwork', artworkId), _buildFallbackArt());
  }

  Widget _buildFallbackArt() => Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isLikedSongs
                ? _likedGradient
                : _gradients[playlistName.hashCode % _gradients.length],
          ),
        ),
        child: Icon(
          isLikedSongs ? Icons.favorite_rounded : Icons.queue_music_rounded,
          size: iconSize,
          color: Colors.white,
        ),
      );
}

class _AsyncFileCheck extends StatefulWidget {
  const _AsyncFileCheck({
    required this.path,
    required this.whenExists,
    required this.fallback,
  });
  final String path;
  final Widget Function() whenExists, fallback;

  @override
  State<_AsyncFileCheck> createState() => _AsyncFileCheckState();
}

class _AsyncFileCheckState extends State<_AsyncFileCheck> {
  bool _exists = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(_AsyncFileCheck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) _check();
  }

  Future<void> _check() async {
    final path = widget.path;
    final exists = await File(path).exists();
    if (mounted && widget.path == path && exists != _exists) {
      setState(() => _exists = exists);
    }
  }

  @override
  Widget build(BuildContext context) => _exists ? widget.whenExists() : widget.fallback();
}
