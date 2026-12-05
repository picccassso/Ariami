import 'package:flutter/material.dart';

import '../../models/repeat_mode.dart' as playback_repeat;
import 'progress_fill.dart';

class PlaybackControls extends StatelessWidget {
  final bool isPlaying, isLoading, isShuffleEnabled, hasNext, hasPrevious;
  final playback_repeat.RepeatMode repeatMode;
  final VoidCallback onPlayPause, onSkipNext, onSkipPrevious, onToggleShuffle, onToggleRepeat;

  const PlaybackControls({
    super.key,
    required this.isPlaying,
    required this.isLoading,
    required this.isShuffleEnabled,
    required this.repeatMode,
    required this.hasNext,
    required this.hasPrevious,
    required this.onPlayPause,
    required this.onSkipNext,
    required this.onSkipPrevious,
    required this.onToggleShuffle,
    required this.onToggleRepeat,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final activeStyle = IconButton.styleFrom(
      backgroundColor: scheme.primary.withValues(alpha: 0.2),
      foregroundColor: scheme.primary,
    );

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        playerIconBtn(
          Icons.shuffle,
          onToggleShuffle,
          size: 28,
          tooltip: isShuffleEnabled ? 'Shuffle: On' : 'Shuffle: Off',
          style: isShuffleEnabled ? activeStyle : null,
        ),
        playerIconBtn(
          Icons.skip_previous,
          hasPrevious ? onSkipPrevious : null,
          size: 36,
          tooltip: 'Previous',
        ),
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary),
          child: isLoading
              ? Center(
                  child: SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      valueColor: AlwaysStoppedAnimation(scheme.onPrimary),
                    ),
                  ),
                )
              : playerIconBtn(
                  isPlaying ? Icons.pause : Icons.play_arrow,
                  onPlayPause,
                  size: 36,
                  color: scheme.onPrimary,
                  tooltip: isPlaying ? 'Pause' : 'Play',
                ),
        ),
        playerIconBtn(Icons.skip_next, hasNext ? onSkipNext : null, size: 36, tooltip: 'Next'),
        playerIconBtn(
          repeatMode == playback_repeat.RepeatMode.one ? Icons.repeat_one : Icons.repeat,
          onToggleRepeat,
          size: 28,
          tooltip: 'Repeat: ${repeatMode.displayName}',
          style: repeatMode != playback_repeat.RepeatMode.none ? activeStyle : null,
        ),
      ],
    );
  }
}
