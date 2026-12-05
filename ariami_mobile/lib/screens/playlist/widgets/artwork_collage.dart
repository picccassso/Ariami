import 'package:flutter/material.dart';
import '../../../widgets/common/cached_artwork.dart';
import 'fallback_header.dart';

Widget buildArtworkCollageGrid({
  required List<String> artworkIds,
  required Widget fallback,
  required Widget Function(String id) tileBuilder,
}) {
  if (artworkIds.isEmpty) return fallback;
  if (artworkIds.length == 1) return tileBuilder(artworkIds[0]);
  if (artworkIds.length < 4) {
    return Row(
      children: [
        for (var i = 0; i < 2; i++)
          Expanded(child: AspectRatio(aspectRatio: 1.0, child: tileBuilder(artworkIds[i]))),
      ],
    );
  }
  return LayoutBuilder(
    builder: (_, c) {
      final lw = c.maxWidth * 0.5, th = c.maxHeight * 0.5;
      final rw = c.maxWidth - lw, bh = c.maxHeight - th;
      return Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.hardEdge,
        children: [
          for (var i = 0; i < 4; i++)
            Positioned(
              left: i.isOdd ? lw : 0,
              top: i >= 2 ? th : 0,
              width: i.isOdd ? rw : lw,
              height: i >= 2 ? bh : th,
              child: tileBuilder(artworkIds[i]),
            ),
        ],
      );
    },
  );
}

class ArtworkCollage extends StatelessWidget {
  final List<String> artworkIds;
  final String? baseUrl;

  const ArtworkCollage({super.key, required this.artworkIds, this.baseUrl});

  @override
  Widget build(BuildContext context) => buildArtworkCollageGrid(
        artworkIds: artworkIds,
        fallback: const FallbackHeader(),
        tileBuilder: (id) => CachedArtwork(
          albumId: id,
          artworkUrl: baseUrl == null
              ? null
              : id.startsWith('song_')
                  ? '$baseUrl/song-artwork/${id.substring(5)}'
                  : '$baseUrl/artwork/$id',
          fit: BoxFit.cover,
          fallback: const FallbackHeader(),
        ),
      );
}
