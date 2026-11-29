import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../models/song.dart';
import '../../utils/constants.dart';
import '../common/adaptive_marquee_text.dart';

class PlayerInfo extends StatelessWidget {
  final Song song;
  final bool isFavorite;
  final VoidCallback onToggleFavorite;

  /// Opens the artist's page; when null the artist name is plain text.
  final VoidCallback? onArtistTap;

  /// Opens the album's page; when null the song title is plain text.
  final VoidCallback? onAlbumTap;

  final bool compact;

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
    final title = AdaptiveMarqueeText(
      key: ValueKey('title-${song.id}-${song.title}'),
      text: song.title,
      style: AppTheme.display(titleSize, color: context.colors.textPrimary),
      height: titleSize,
    );

    final artist = AdaptiveMarqueeText(
      key: ValueKey('artist-${song.id}-${song.artist}'),
      text: song.artist,
      style: TextStyle(
        fontSize: compact ? 14.5 : 16,
        fontWeight: FontWeight.w500,
        color: context.colors.textSecondary,
      ),
      height: compact ? 20 : 24,
      velocity: 25.0,
    );

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 20.0 : 24.0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: onAlbumTap,
                  behavior: HitTestBehavior.opaque,
                  child: title,
                ),
                SizedBox(height: compact ? 2 : 4),
                GestureDetector(
                  onTap: onArtistTap,
                  behavior: HitTestBehavior.opaque,
                  child: artist,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          IconButton(
            icon: Icon(
              LucideIcons.heart,
              color: isFavorite ? Colors.red : null,
            ),
            onPressed: onToggleFavorite,
            tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
            iconSize: compact ? 24 : 32,
            visualDensity: compact ? VisualDensity.compact : null,
          ),
        ],
      ),
    );
  }
}
