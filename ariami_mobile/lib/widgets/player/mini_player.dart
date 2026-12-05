import 'package:flutter/material.dart';

import '../../models/song.dart';
import '../../services/playback_manager.dart';
import '../../utils/constants.dart';
import '../common/cached_artwork.dart';
import 'player_output_button.dart';
import 'progress_fill.dart';

class MiniPlayer extends StatefulWidget {
  final Song? currentSong;
  final bool isPlaying, isVisible, hasNext, hasPrevious;
  final VoidCallback onTap, onPlayPause, onSkipNext, onSkipPrevious;
  final PlaybackManager playbackManager;

  const MiniPlayer({
    super.key,
    required this.currentSong,
    required this.isPlaying,
    required this.isVisible,
    required this.onTap,
    required this.onPlayPause,
    required this.onSkipNext,
    required this.onSkipPrevious,
    required this.hasNext,
    required this.hasPrevious,
    required this.playbackManager,
  });

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> {
  static const _edgeGuard = 24.0;
  static const _swipeThreshold = 60.0;

  bool _isSkipTransitioning = false, _swipeArmed = false;
  double _skipOffsetX = 0.0, _swipeDelta = 0.0;

  void _resetSwipe() {
    _swipeArmed = false;
    _swipeDelta = 0.0;
  }

  void _onSwipeEnd(DragEndDetails _) {
    if (_swipeArmed && _swipeDelta.abs() >= _swipeThreshold) {
      if (_swipeDelta < 0 && widget.hasNext) {
        _animateSkip(toNext: true);
      } else if (_swipeDelta > 0 && widget.hasPrevious) {
        _animateSkip(toNext: false);
      }
    }
    _resetSwipe();
  }

  Future<void> _animateSkip({required bool toNext}) async {
    if (_isSkipTransitioning) return;
    setState(() {
      _isSkipTransitioning = true;
      _skipOffsetX = toNext ? -0.08 : 0.08;
    });
    (toNext ? widget.onSkipNext : widget.onSkipPrevious)();

    await Future.delayed(const Duration(milliseconds: 340));
    if (!mounted || !_isSkipTransitioning) return;
    setState(() {
      _skipOffsetX = 0.0;
      _isSkipTransitioning = false;
    });
  }

  @override
  void didUpdateWidget(covariant MiniPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentSong?.id != widget.currentSong?.id && _isSkipTransitioning) {
      setState(() {
        _skipOffsetX = 0.0;
        _isSkipTransitioning = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.currentSong;
    if (!widget.isVisible || song == null) return const SizedBox.shrink();

    return CoverProgressBand(
      height: 64,
      onTap: widget.onTap,
      builder: (context, colors) => AnimatedSlide(
        offset: Offset(_skipOffsetX, 0),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        child: AnimatedOpacity(
          opacity: _isSkipTransitioning ? 0.94 : 1.0,
          duration: const Duration(milliseconds: 180),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (d) {
                    final x = d.globalPosition.dx;
                    _swipeArmed = x >= _edgeGuard && x <= MediaQuery.sizeOf(context).width - _edgeGuard;
                    _swipeDelta = 0.0;
                  },
                  onHorizontalDragUpdate: (d) { if (_swipeArmed) _swipeDelta += d.delta.dx; },
                  onHorizontalDragEnd: _onSwipeEnd,
                  onHorizontalDragCancel: _resetSwipe,
                  child: Row(children: [
                    PlayerSongArtwork(
                      song: song,
                      size: 44,
                      radius: AppTheme.coverRadius,
                      sizeHint: ArtworkSizeHint.thumbnail,
                      fallbackIcon: Icons.music_note,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SongMarqueePair(
                        title: song.title,
                        artist: song.artist,
                        titleKey: ValueKey('title-${song.id}-${song.title}'),
                        artistKey: ValueKey('artist-${song.id}-${song.artist}'),
                        titleStyle: AppTheme.heading(16, color: colors.textPrimary),
                        artistStyle: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.textSecondary),
                        titleHeight: 20,
                        artistHeight: 16,
                        titleVelocity: 20,
                        center: true,
                      ),
                    ),
                  ]),
                ),
              ),
              PlayerOutputButton(
                playbackManager: widget.playbackManager,
                showDeviceName: false,
                connectedColor: colors.textPrimary,
                disconnectedColor: colors.textSecondary,
                iconSize: 22,
              ),
              playerIconBtn(
                widget.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                widget.onPlayPause,
                size: 28,
                color: colors.textPrimary,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
