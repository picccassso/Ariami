import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../../utils/constants.dart';
import '../common/cached_artwork.dart';

Widget buildSearchResultRow(
  BuildContext context, {
  required Widget leading,
  required String title,
  required String subtitle,
  required VoidCallback onTap,
}) {
  final theme = Theme.of(context);
  return Material(
    color: Colors.transparent,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          leading,
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600, fontSize: 16),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                  fontSize: 14,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
          const Icon(Icons.chevron_right_rounded, color: Colors.grey),
        ]),
      ),
    ),
  );
}

class SearchResultAlbumItem extends StatelessWidget {
  final AlbumModel album;
  final VoidCallback onTap;
  final String? searchQuery;

  const SearchResultAlbumItem({super.key, required this.album, required this.onTap, this.searchQuery});

  @override
  Widget build(BuildContext context) => buildSearchResultRow(
        context,
        onTap: onTap,
        title: album.title,
        subtitle: '${album.artist} • ${album.songCount} song${album.songCount != 1 ? 's' : ''}',
        leading: CachedArtwork(
          albumId: album.id,
          artworkUrl: album.coverArt,
          width: 60,
          height: 60,
          borderRadius: BorderRadius.circular(AppTheme.coverRadius),
          fallbackIconSize: 32,
          sizeHint: ArtworkSizeHint.thumbnail,
        ),
      );
}
