import 'package:flutter/material.dart';
import '../services/audio/play_buttons_follow_playback_service.dart';
import '../services/playback_manager.dart';

@visibleForTesting
const shuffleOnDotKey = Key('collection-shuffle-on-dot');

bool _mirrorsQueue(PlaybackManager playback, String sourceId) =>
    PlayButtonsFollowPlaybackService().isEnabled && playback.sourceId == sourceId && playback.currentSong != null;

Widget _listening(Widget Function(BuildContext, PlaybackManager) build) {
  final playback = PlaybackManager();
  return ListenableBuilder(
    listenable: Listenable.merge([playback, PlayButtonsFollowPlaybackService()]),
    builder: (context, _) => build(context, playback),
  );
}

class CollectionPlayButton extends StatelessWidget {
  const CollectionPlayButton({super.key, required this.sourceId, required this.onPlay});
  final String sourceId;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) => _listening((context, playback) {
        final scheme = Theme.of(context).colorScheme;
        final mirroring = _mirrorsQueue(playback, sourceId);
        final playing = mirroring && (playback.isPlaying || playback.isLoading);
        return Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary),
          child: IconButton(
            icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
            color: scheme.onPrimary,
            iconSize: 36,
            tooltip: playing ? 'Pause' : (mirroring ? 'Resume' : null),
            onPressed: mirroring ? playback.togglePlayPause : onPlay,
          ),
        );
      });
}

class CollectionShuffleButton extends StatelessWidget {
  const CollectionShuffleButton({super.key, required this.sourceId, required this.onShuffle});
  final String sourceId;
  final VoidCallback? onShuffle;

  @override
  Widget build(BuildContext context) => _listening((context, playback) {
        final scheme = Theme.of(context).colorScheme;
        final mirroring = _mirrorsQueue(playback, sourceId);
        final on = mirroring && playback.isShuffleEnabled;
        const icon = Icon(Icons.shuffle_rounded);
        return IconButton(
          icon: !on
              ? icon
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  icon,
                  const SizedBox(height: 2),
                  Container(
                    key: shuffleOnDotKey,
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                  ),
                ]),
          iconSize: 28,
          color: scheme.primary,
          tooltip: mirroring ? (on ? 'Shuffle off' : 'Shuffle on') : null,
          onPressed: mirroring ? playback.toggleShuffle : onShuffle,
        );
      });
}
