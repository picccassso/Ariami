import 'package:flutter/material.dart';
import '../../../models/api_models.dart';
import '../../../services/api/connection_service.dart';
import '../../../widgets/common/cached_artwork.dart';
import '../utils/playlist_helpers.dart';

Widget buildSongThumbnail(
  SongModel song,
  String? baseUrl, {
  ArtworkSizeHint sizeHint = ArtworkSizeHint.full,
  bool forceSquare = false,
}) {
  final spec = songArtworkSpec(song, baseUrl);
  final art = CachedArtwork(
    albumId: spec.cacheId,
    artworkUrl: spec.url,
    width: 48,
    height: 48,
    fit: BoxFit.cover,
    borderRadius: BorderRadius.circular(4),
    fallbackIcon: Icons.music_note,
    fallbackIconSize: 24,
    sizeHint: sizeHint,
    fallback: Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: Colors.grey[200],
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Icon(Icons.music_note, color: Colors.grey),
    ),
  );
  return forceSquare ? AspectRatio(aspectRatio: 1.0, child: art) : art;
}

class AlbumArtWithBadge extends StatelessWidget {
  final SongModel song;
  final bool isDownloaded;
  final ConnectionService connectionService;

  const AlbumArtWithBadge({
    super.key,
    required this.song,
    required this.isDownloaded,
    required this.connectionService,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 48,
        height: 48,
        child: Stack(
          children: [
            buildSongThumbnail(song, connectionService.apiClient?.baseUrl, forceSquare: true),
            if (isDownloaded)
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(color: Colors.green[600], shape: BoxShape.circle),
                  child: const Icon(Icons.download_done, size: 10, color: Colors.white),
                ),
              ),
          ],
        ),
      );
}
