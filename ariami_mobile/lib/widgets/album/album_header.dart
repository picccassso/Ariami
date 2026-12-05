import 'package:flutter/material.dart';
import '../../services/api/connection_service.dart';
import '../../utils/image_decode.dart';
import '../common/cached_artwork.dart';
import '../common/sleeve_header.dart';

class AlbumArtworkHeader extends StatelessWidget {
  final String? coverArt, albumId;
  final String albumTitle;

  const AlbumArtworkHeader({super.key, this.coverArt, required this.albumTitle, this.albumId});

  @override
  Widget build(BuildContext context) {
    final connection = ConnectionService();
    final url = connection.resolveServerUrl(coverArt);

    return SleeveHeader(
      cover: LayoutBuilder(builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : null;
        final h = constraints.maxHeight.isFinite ? constraints.maxHeight : null;

        if (albumId != null) {
          return CachedArtwork(
            albumId: albumId!,
            artworkUrl: url,
            fit: BoxFit.cover,
            width: w,
            height: h,
            fallback: _fallback(),
          );
        }
        if (url != null && url.isNotEmpty) {
          return Image(
            image: resizedForDisplay(context, NetworkImage(url, headers: connection.authHeaders), w ?? h),
            width: w,
            height: h,
            fit: BoxFit.cover,
            loadingBuilder: (_, child, p) => p == null ? child : const Center(child: CircularProgressIndicator()),
            errorBuilder: (_, __, ___) => _fallback(),
          );
        }
        return _fallback();
      }),
    );
  }

  Widget _fallback() {
    final colors = [Colors.grey[900]!, Colors.grey[800]!, Colors.grey[700]!, Colors.grey[600]!, Colors.grey[850]!];
    return Container(
      color: colors[albumTitle.hashCode % colors.length],
      child: const Center(child: Icon(Icons.album, size: 64, color: Colors.white)),
    );
  }
}
