import 'dart:io';

import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../services/cache/cache_manager.dart';
import '../../utils/image_decode.dart';
import 'cached_artwork.dart';

class SongArtwork extends StatelessWidget {
  final SongModel song;
  final double size;
  final BorderRadius borderRadius;

  const SongArtwork({
    super.key,
    required this.song,
    this.size = 44,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
  });

  @override
  Widget build(BuildContext context) {
    final albumId = song.albumId;
    final cacheId =
        albumId == null || albumId.isEmpty ? 'song_${song.id}' : albumId;
    final cache = CacheManager();
    final path = cache.getArtworkPathSync('${cacheId}_thumb') ??
        cache.getArtworkPathSync(cacheId);

    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox.square(
        dimension: size,
        child: path == null
            ? _fallbackTile()
            : Image(
                image: resizedForDisplay(context, FileImage(File(path)), size),
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                errorBuilder: (_, __, ___) => _fallbackTile(),
              ),
      ),
    );
  }

  Widget _fallbackTile() => ColoredBox(
        color: artworkFallbackColors[
            (song.albumId ?? song.id).hashCode.abs() %
                artworkFallbackColors.length],
        child: Icon(Icons.music_note, size: size * 0.5, color: Colors.white),
      );
}
