import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../services/playback_manager.dart';
import '../../utils/constants.dart';
import 'player_output_button.dart';
import 'player_secondary_controls.dart';

class PlayerTopBar extends StatelessWidget {
  final VoidCallback onMinimize;
  final VoidCallback? onOpenQueue;

  const PlayerTopBar({
    super.key,
    required this.onMinimize,
    this.onOpenQueue,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(LucideIcons.chevronLeft),
            onPressed: onMinimize,
            tooltip: 'Back',
            iconSize: 32,
          ),
          Expanded(
            child: Text(
              'Now Playing',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ),
          const SizedBox(width: 48, height: 48),
        ],
      ),
    );
  }
}

class PlayerCompactTopBar extends StatelessWidget {
  final PlaybackManager playbackManager;
  final VoidCallback onMinimize;
  final VoidCallback? onOpenQueue;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback? onPlayNext;
  final VoidCallback? onAddToQueue;
  final bool isLyricsVisible;
  final bool hasLyrics;
  final VoidCallback? onToggleLyrics;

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

  bool get _hasSongActions =>
      onAddToPlaylist != null || onPlayNext != null || onAddToQueue != null;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(LucideIcons.chevronLeft),
            onPressed: onMinimize,
            tooltip: 'Back',
            iconSize: 24,
            visualDensity: VisualDensity.compact,
          ),
          Expanded(
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.textPrimary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: colors.textPrimary.withValues(alpha: 0.12),
                  ),
                ),
                child: PlayerOutputButton(
                  playbackManager: playbackManager,
                  fallbackLabel: 'Ariami Connect',
                  iconSize: 16,
                  compact: true,
                ),
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.lyrics_outlined,
              color: !hasLyrics
                  ? colorScheme.onSurface.withValues(alpha: 0.25)
                  : (isLyricsVisible
                      ? colorScheme.primary
                      : colorScheme.onSurface.withValues(alpha: 0.78)),
            ),
            onPressed: hasLyrics ? onToggleLyrics : null,
            tooltip: hasLyrics
                ? (isLyricsVisible ? 'Hide lyrics' : 'Show lyrics')
                : 'No lyrics available',
            iconSize: 20,
            visualDensity: VisualDensity.compact,
          ),
          if (_hasSongActions)
            IconButton(
              icon: const Icon(LucideIcons.listPlus),
              onPressed: () => showPlayerSongOptionsSheet(
                context,
                onAddToPlaylist: onAddToPlaylist,
                onPlayNext: onPlayNext,
                onAddToQueue: onAddToQueue,
              ),
              tooltip: 'Song options',
              iconSize: 20,
              visualDensity: VisualDensity.compact,
            ),
          IconButton(
            icon: const Icon(LucideIcons.listMusic),
            onPressed: onOpenQueue,
            tooltip: 'View queue',
            iconSize: 20,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}
