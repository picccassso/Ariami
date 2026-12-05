import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/song.dart';
import '../../utils/constants.dart';
import 'progress_fill.dart';

class PlayerInfo extends StatelessWidget {
  final Song song;
  final bool isFavorite, compact;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onArtistTap, onAlbumTap;

  const PlayerInfo({
    super.key,
    required this.song,
    required this.isFavorite,
    required this.onToggleFavorite,
    this.onArtistTap,
    this.onAlbumTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final titleSize = compact ? 30.0 : 34.0;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 20.0 : 24.0),
      child: Row(
        children: [
          Expanded(
            child: SongMarqueePair(
              title: song.title,
              artist: song.artist,
              titleKey: ValueKey('title-${song.id}-${song.title}'),
              artistKey: ValueKey('artist-${song.id}-${song.artist}'),
              titleStyle: AppTheme.display(titleSize, color: context.colors.textPrimary),
              artistStyle: TextStyle(
                fontSize: compact ? 14.5 : 16,
                fontWeight: FontWeight.w500,
                color: context.colors.textSecondary,
              ),
              titleHeight: titleSize,
              artistHeight: compact ? 20 : 24,
              spacing: compact ? 2 : 4,
              artistVelocity: 25.0,
              onTitleTap: onAlbumTap,
              onArtistTap: onArtistTap,
            ),
          ),
          const SizedBox(width: 12),
          playerIconBtn(
            LucideIcons.heart,
            onToggleFavorite,
            color: isFavorite ? Colors.red : null,
            tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
            size: compact ? 24 : 32,
            compact: compact,
          ),
        ],
      ),
    );
  }
}
