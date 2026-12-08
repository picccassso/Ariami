import 'dart:io';
import 'package:flutter/material.dart';
import '../../../models/api_models.dart';
import '../../../utils/image_decode.dart';
import '../../../widgets/common/sleeve_header.dart';
import '../../../widgets/library/wrapped_playlist_cover.dart';
import 'artwork_collage.dart';
import 'fallback_header.dart';
import 'playlist_cover_art.dart';

class PlaylistHeader extends StatelessWidget {
  final PlaylistModel? playlist;
  final List<SongModel> songs;
  final String? baseUrl;

  const PlaylistHeader({super.key, this.playlist, required this.songs, this.baseUrl});

  @override
  Widget build(BuildContext context) {
    final imagePath = playlist?.customImagePath;
    final cover = imagePath != null && File(imagePath).existsSync()
        ? Image(
            image: resizedForDisplay(context, FileImage(File(imagePath)), 280),
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, __, ___) => _artworkFromSongs(),
          )
        : _artworkFromSongs();
    return SleeveHeader(cover: cover);
  }

  Widget _artworkFromSongs() {
    final wrapped = WrappedPlaylistCover.forPlaylistName(playlist?.name);
    if (wrapped != null) return wrapped;
    final ids = PlaylistCoverArt.artworkIdsForSongs(songs);
    return ids.isNotEmpty
        ? ArtworkCollage(artworkIds: ids, baseUrl: baseUrl)
        : FallbackHeader(playlistName: playlist?.name);
  }
}
