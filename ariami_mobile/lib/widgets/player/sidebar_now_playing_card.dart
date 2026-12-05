import 'package:flutter/material.dart';

import '../../models/song.dart';
import '../../utils/constants.dart';
import 'progress_fill.dart';

class SidebarNowPlayingCard extends StatelessWidget {
  final Song? currentSong;
  final bool isPlaying, hasNext, hasPrevious;
  final VoidCallback onTap, onPlayPause, onSkipNext, onSkipPrevious;

  const SidebarNowPlayingCard({
    super.key,
    required this.currentSong,
    required this.isPlaying,
    required this.onTap,
    required this.onPlayPause,
    required this.onSkipNext,
    required this.onSkipPrevious,
    required this.hasNext,
    required this.hasPrevious,
  });

  @override
  Widget build(BuildContext context) {
    final song = currentSong;
    if (song == null) return const SizedBox.shrink();

    return CoverProgressBand(
      onTap: onTap,
      builder: (context, colors) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: PlayerSongArtwork(
                song: song,
                radius: AppTheme.coverRadius,
                fallbackIcon: Icons.music_note,
                fallbackIconSize: 48,
              ),
            ),
            const SizedBox(height: 10),
            SongMarqueePair(
              title: song.title,
              artist: song.artist,
              titleKey: ValueKey('sidebar-title-${song.id}'),
              artistKey: ValueKey('sidebar-artist-${song.id}'),
              titleStyle: AppTheme.heading(16, color: colors.textPrimary),
              artistStyle: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
              titleHeight: 20,
              artistHeight: 16,
              spacing: 2,
              titleVelocity: 20,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                playerIconBtn(
                  Icons.skip_previous_rounded,
                  hasPrevious ? onSkipPrevious : null,
                  size: 24,
                  color: colors.textPrimary,
                  disabledColor: colors.textSecondary,
                  compact: true,
                ),
                playerIconBtn(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  onPlayPause,
                  size: 28,
                  color: colors.textPrimary,
                  compact: true,
                ),
                playerIconBtn(
                  Icons.skip_next_rounded,
                  hasNext ? onSkipNext : null,
                  size: 24,
                  color: colors.textPrimary,
                  disabledColor: colors.textSecondary,
                  compact: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
