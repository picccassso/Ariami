import 'dart:io';
import 'package:flutter/material.dart';
import '../../../models/api_models.dart';
import '../../../services/cache/cache_manager.dart';
import '../../../services/playlist_service.dart';
import '../../../utils/image_decode.dart';
import '../../../widgets/library/wrapped_playlist_cover.dart';
import 'artwork_collage.dart';

class PlaylistCoverArt extends StatelessWidget {
  final PlaylistModel playlist;
  final List<String>? artworkIds;
  final double size;
  final BorderRadius borderRadius;

  const PlaylistCoverArt({
    super.key,
    required this.playlist,
    this.artworkIds,
    this.size = 48,
    this.borderRadius = const BorderRadius.all(Radius.circular(4)),
  });

  static List<String> artworkIdsForSongs(List<SongModel> songs) =>
      _collectIds(songs.map((s) => (s.id, s.albumId)));

  static List<String> _collectIds(Iterable<(String, String?)> entries) {
    final ids = <String>{};
    for (final (songId, albumId) in entries) {
      ids.add(albumId == null || albumId.isEmpty ? 'song_$songId' : albumId);
      if (ids.length >= 4) break;
    }
    return ids.toList();
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: borderRadius,
        child: SizedBox(width: size, height: size, child: _cover(context)),
      );

  Widget _cover(BuildContext context) {
    if (playlist.id == PlaylistService.likedSongsId) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.pink[400]!, Colors.red[700]!],
          ),
        ),
        child: const Icon(Icons.favorite, color: Colors.white, size: 24),
      );
    }
    final path = playlist.customImagePath;
    if (path != null && File(path).existsSync()) {
      return Image(
        image: resizedForDisplay(context, FileImage(File(path)), size),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => _collage(context),
      );
    }
    return _collage(context);
  }

  Widget _collage(BuildContext context) {
    final wrapped = WrappedPlaylistCover.forPlaylistName(playlist.name);
    if (wrapped != null) return wrapped;
    return buildArtworkCollageGrid(
        artworkIds: artworkIds != null
            ? artworkIds!.take(4).toList()
            : _collectIds(playlist.songIds.map((id) => (id, playlist.songAlbumIds[id]))),
        fallback: _fallbackTile(),
        tileBuilder: (id) {
          final cache = CacheManager();
          final path = cache.getArtworkPathSync('${id}_thumb') ?? cache.getArtworkPathSync(id);
          if (path == null) return _fallbackTile();
          return Image(
            image: resizedForDisplay(context, FileImage(File(path)), size),
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _fallbackTile(),
          );
        },
      );
  }

  Widget _fallbackTile() {
    const colors = [Colors.purple, Colors.blue, Colors.green, Colors.orange, Colors.pink];
    return Container(
      color: colors[playlist.name.hashCode.abs() % colors.length][400]!,
      child: const Icon(Icons.queue_music, color: Colors.white, size: 24),
    );
  }
}
