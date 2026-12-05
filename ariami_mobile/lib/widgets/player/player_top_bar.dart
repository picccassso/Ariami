import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../services/playback_manager.dart';
import 'player_output_button.dart';
import 'player_secondary_controls.dart';
import 'progress_fill.dart';

class PlayerTopBar extends StatelessWidget {
  final VoidCallback onMinimize;
  final VoidCallback? onOpenQueue;

  const PlayerTopBar({super.key, required this.onMinimize, this.onOpenQueue});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            playerIconBtn(LucideIcons.chevronLeft, onMinimize, size: 32, tooltip: 'Back'),
            Expanded(
              child: Text(
                'Now Playing',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500),
              ),
            ),
            const SizedBox(width: 48, height: 48),
          ],
        ),
      );
}

class PlayerCompactTopBar extends StatelessWidget {
  final PlaybackManager playbackManager;
  final VoidCallback onMinimize;
  final VoidCallback? onOpenQueue, onAddToPlaylist, onPlayNext, onAddToQueue, onToggleLyrics;
  final bool isLyricsVisible, hasLyrics;

  const PlayerCompactTopBar({
    super.key,
    required this.playbackManager,
    required this.onMinimize,
    this.onOpenQueue,
    this.onAddToPlaylist,
    this.onPlayNext,
    this.onAddToQueue,
    this.isLyricsVisible = false,
    this.hasLyrics = false,
    this.onToggleLyrics,
  });

  @override
  Widget build(BuildContext context) {
    final hasActions = onAddToPlaylist != null || onPlayNext != null || onAddToQueue != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Row(
        children: [
          playerIconBtn(LucideIcons.chevronLeft, onMinimize, size: 24, tooltip: 'Back', compact: true),
          Expanded(
            child: Center(
              child: PlayerOutputPill(playbackManager: playbackManager, iconSize: 16, compact: true),
            ),
          ),
          buildPlayerLyricsButton(
            context,
            hasLyrics: hasLyrics,
            isLyricsVisible: isLyricsVisible,
            onToggleLyrics: onToggleLyrics,
            iconSize: 20,
            inactiveAlpha: 0.78,
            compact: true,
          ),
          if (hasActions)
            buildPlayerSongOptionsButton(
              context,
              onAddToPlaylist: onAddToPlaylist,
              onPlayNext: onPlayNext,
              onAddToQueue: onAddToQueue,
              iconSize: 20,
              compact: true,
            ),
          playerIconBtn(LucideIcons.listMusic, onOpenQueue, size: 20, tooltip: 'View queue', compact: true),
        ],
      ),
    );
  }
}
