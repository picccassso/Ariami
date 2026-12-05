import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../../screens/playlist/widgets/playlist_cover_art.dart';
import '../../utils/constants.dart';
import 'search_result_album_item.dart';

class SearchResultPlaylistItem extends StatelessWidget {
  final PlaylistModel playlist;
  final VoidCallback onTap;

  const SearchResultPlaylistItem({super.key, required this.playlist, required this.onTap});

  @override
  Widget build(BuildContext context) => buildSearchResultRow(
        context,
        onTap: onTap,
        title: playlist.name,
        subtitle: '${playlist.songCount} song${playlist.songCount != 1 ? 's' : ''}',
        leading: PlaylistCoverArt(
          playlist: playlist,
          size: 60,
          borderRadius: BorderRadius.circular(AppTheme.coverRadius),
        ),
      );
}
