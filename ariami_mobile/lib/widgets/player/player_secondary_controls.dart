import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../common/mini_player_aware_bottom_sheet.dart';
import 'progress_fill.dart';

Widget buildPlayerLyricsButton(
  BuildContext context, {
  required bool hasLyrics,
  required bool isLyricsVisible,
  VoidCallback? onToggleLyrics,
  double iconSize = 24,
  double inactiveAlpha = 0.7,
  bool compact = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  return playerIconBtn(
    Icons.lyrics_outlined,
    hasLyrics ? onToggleLyrics : null,
    size: iconSize,
    compact: compact,
    color: !hasLyrics
        ? scheme.onSurface.withValues(alpha: 0.25)
        : (isLyricsVisible ? scheme.primary : scheme.onSurface.withValues(alpha: inactiveAlpha)),
    tooltip: hasLyrics ? (isLyricsVisible ? 'Hide lyrics' : 'Show lyrics') : 'No lyrics available',
  );
}

Widget buildPlayerSongOptionsButton(
  BuildContext context, {
  VoidCallback? onAddToPlaylist,
  VoidCallback? onPlayNext,
  VoidCallback? onAddToQueue,
  double iconSize = 24,
  bool compact = false,
}) =>
    playerIconBtn(
      LucideIcons.listPlus,
      () => showPlayerSongOptionsSheet(
        context,
        onAddToPlaylist: onAddToPlaylist,
        onPlayNext: onPlayNext,
        onAddToQueue: onAddToQueue,
      ),
      size: iconSize,
      compact: compact,
      tooltip: 'Song options',
    );

class PlayerSecondaryControls extends StatelessWidget {
  final Widget? outputButton, outputCaption;
  final VoidCallback? onOpenQueue, onAddToPlaylist, onPlayNext, onAddToQueue, onToggleLyrics;
  final bool isLyricsVisible, hasLyrics;

  const PlayerSecondaryControls({
    super.key,
    this.outputButton,
    this.outputCaption,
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
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              buildPlayerLyricsButton(
                context,
                hasLyrics: hasLyrics,
                isLyricsVisible: isLyricsVisible,
                onToggleLyrics: onToggleLyrics,
              ),
              outputButton ?? const SizedBox(width: 48, height: 48),
              if (hasActions)
                buildPlayerSongOptionsButton(
                  context,
                  onAddToPlaylist: onAddToPlaylist,
                  onPlayNext: onPlayNext,
                  onAddToQueue: onAddToQueue,
                ),
              playerIconBtn(LucideIcons.listMusic, onOpenQueue, size: 24, tooltip: 'View queue'),
            ],
          ),
          if (outputCaption != null) outputCaption!,
        ],
      ),
    );
  }
}

Future<void> showPlayerSongOptionsSheet(
  BuildContext context, {
  VoidCallback? onAddToPlaylist,
  VoidCallback? onPlayNext,
  VoidCallback? onAddToQueue,
}) {
  ListTile tile(IconData icon, String title, VoidCallback onTap) => ListTile(
        leading: Icon(icon),
        title: Text(title),
        onTap: () {
          Navigator.pop(context);
          onTap();
        },
      );
  return showAriamiSheet<void>(
    context: context,
    header: const AriamiSheetHeader(title: 'Song Options'),
    items: [
      if (onAddToPlaylist != null) tile(LucideIcons.listPlus, 'Add to playlist', onAddToPlaylist),
      if (onPlayNext != null) tile(Icons.skip_next_rounded, 'Play next', onPlayNext),
      if (onAddToQueue != null) tile(Icons.queue_music_rounded, 'Add to end of queue', onAddToQueue),
    ],
  );
}
