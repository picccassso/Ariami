import 'dart:math' as math;

import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';

import '../../models/repeat_mode.dart' as playback_repeat;
import '../../models/song.dart';
import '../../services/color_extraction_service.dart';
import '../../services/playback_manager.dart';
import '../../utils/artwork_url.dart';
import '../../utils/constants.dart';
import '../common/adaptive_marquee_text.dart';
import '../common/cached_artwork.dart';
import 'player_output_button.dart';

enum _InspectorTab { nowPlaying, upNext }

/// Corner radius of the pane's outer shell (border + shadow + clip), drawn by
/// the pane itself so the whole frame moves with a dismiss drag.
const BorderRadius _kShellRadius = BorderRadius.all(Radius.circular(18));

/// Right-hand Now Playing and Up Next inspector pane for tablet split-pane
/// layouts.
///
/// On compact landscape heights (such as an 8-inch Fire HD 8), a segmented
/// header switches cleanly between Now Playing and Up Next so artwork and
/// controls never cramp or overflow. On taller tablets, both appear together.
class TabletNowPlayingPane extends StatefulWidget {
  const TabletNowPlayingPane({
    super.key,
    required this.playbackManager,
    required this.width,
    required this.isOpen,
    required this.onOpenFullPlayer,
    required this.onCollapse,
  });

  final PlaybackManager playbackManager;
  final double width;

  /// Whether the pane is currently slid in. The pane stays mounted while
  /// docked, so this is how it knows to reset a dismiss-drag offset on reopen.
  final bool isOpen;
  final VoidCallback onOpenFullPlayer;
  final VoidCallback onCollapse;

  @override
  State<TabletNowPlayingPane> createState() => _TabletNowPlayingPaneState();
}

class _TabletNowPlayingPaneState extends State<TabletNowPlayingPane> {
  static const double _kDismissDragFraction = 0.3;
  static const double _kDismissFlingVelocity = 500.0;

  _InspectorTab _activeTab = _InspectorTab.nowPlaying;
  double _dismissDragDx = 0.0;
  bool _isDismissingDrag = false;

  @override
  void didUpdateWidget(covariant TabletNowPlayingPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Reopening slides the pane in from off-screen, so resetting the drag
    // offset here is invisible and leaves no stale shift behind.
    if (!oldWidget.isOpen && widget.isOpen) {
      _dismissDragDx = 0.0;
      _isDismissingDrag = false;
    }
  }

  void _onDismissDragStart(DragStartDetails details) {
    _isDismissingDrag = true;
  }

  void _onDismissDragUpdate(DragUpdateDetails details) {
    if (!_isDismissingDrag) return;
    final next = (_dismissDragDx + details.delta.dx).clamp(0.0, widget.width);
    if (next != _dismissDragDx) {
      setState(() => _dismissDragDx = next);
    }
  }

  void _onDismissDragEnd(DragEndDetails details) {
    if (!_isDismissingDrag) return;
    final fling = details.primaryVelocity ?? 0;
    if (_dismissDragDx > widget.width * _kDismissDragFraction ||
        fling > _kDismissFlingVelocity) {
      // Leave the offset in place: the parent's slide-out starts from the
      // current drag position, so the dismiss reads as one continuous motion
      // instead of snapping back first. didUpdateWidget resets it on reopen.
      widget.onCollapse();
    } else {
      setState(() {
        _dismissDragDx = 0.0;
        _isDismissingDrag = false;
      });
    }
  }

  void _onDismissDragCancel() {
    if (!_isDismissingDrag) return;
    setState(() {
      _dismissDragDx = 0.0;
      _isDismissingDrag = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.playbackManager.currentSong;
    if (song == null) {
      return const SizedBox.shrink();
    }

    final coverColors = ColorExtractionService();
    final appColors = context.colors;

    // A rightward drag dismisses the pane into the collapsed edge handle;
    // interactive children (seek bar, queue list) win the gesture arena.
    return GestureDetector(
      onHorizontalDragStart: _onDismissDragStart,
      onHorizontalDragUpdate: _onDismissDragUpdate,
      onHorizontalDragEnd: _onDismissDragEnd,
      onHorizontalDragCancel: _onDismissDragCancel,
      child: ListenableBuilder(
        listenable: coverColors,
        builder: (context, _) {
          final cover = coverColors.currentColors;
          final sleeve = PlayerColors.fromSeed(cover.primary,
              ambient: cover.ambientColors);
          final topTint = Color.lerp(appColors.base, sleeve.band, 0.35)!;

          return AnimatedSlide(
            offset: Offset(_dismissDragDx / widget.width, 0),
            duration: _isDismissingDrag
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: SizedBox(
              width: widget.width,
              // The full shell (radius, border, shadow, clip) lives inside the
              // drag transform so a swipe moves the whole frame, not just the
              // content — otherwise the empty outline stays behind mid-drag.
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: _kShellRadius,
                  border: Border.all(color: appColors.border, width: 0.75),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 24,
                      offset: const Offset(-4, 6),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: _kShellRadius,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [topTint, appColors.base],
                        stops: const [0.0, 0.55],
                      ),
                      border: Border(
                        left: BorderSide(color: appColors.border, width: 0.5),
                      ),
                    ),
                    child: SafeArea(
                      left: false,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final compactHeight = constraints.maxHeight < 600.0;
                          final queue = widget.playbackManager.queue;
                          final hasQueue = queue.length > 1;

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildHeader(
                                context,
                                compactHeight: compactHeight,
                                queueCount: queue.length,
                              ),
                              Divider(
                                height: 0.5,
                                thickness: 0.5,
                                color: appColors.border,
                              ),
                              Expanded(
                                child: compactHeight
                                    ? (_activeTab == _InspectorTab.upNext
                                        ? _buildQueueList(context,
                                            fullHeight: true)
                                        : _buildCompactNowPlaying(
                                            context, song))
                                    : _buildCombinedView(
                                        context,
                                        song,
                                        hasQueue: hasQueue,
                                      ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    required bool compactHeight,
    required int queueCount,
  }) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      child: Row(
        children: [
          if (compactHeight)
            Expanded(
              child: Row(
                children: [
                  _TabPill(
                    label: 'Playing',
                    selected: _activeTab == _InspectorTab.nowPlaying,
                    onTap: () =>
                        setState(() => _activeTab = _InspectorTab.nowPlaying),
                  ),
                  const SizedBox(width: 6),
                  _TabPill(
                    label: queueCount > 1 ? 'Up Next ($queueCount)' : 'Up Next',
                    selected: _activeTab == _InspectorTab.upNext,
                    onTap: () =>
                        setState(() => _activeTab = _InspectorTab.upNext),
                  ),
                ],
              ),
            )
          else
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  'Now Playing',
                  style: AppTheme.heading(14, color: colors.textSecondary),
                ),
              ),
            ),
          IconButton(
            key: const ValueKey('tablet-pane-expand-full-player'),
            icon: const Icon(Icons.open_in_full_rounded, size: 18),
            color: colors.textSecondary,
            tooltip: 'Open full player',
            visualDensity: VisualDensity.compact,
            onPressed: widget.onOpenFullPlayer,
          ),
          IconButton(
            key: const ValueKey('tablet-pane-collapse'),
            icon: const Icon(Icons.chevron_right_rounded, size: 22),
            color: colors.textSecondary,
            tooltip: 'Hide player pane',
            visualDensity: VisualDensity.compact,
            onPressed: widget.onCollapse,
          ),
        ],
      ),
    );
  }

  Widget _buildCompactNowPlaying(BuildContext context, Song song) {
    final maxArtworkWidth = widget.width - 48.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final side = math
                    .min(maxArtworkWidth, constraints.maxHeight)
                    .clamp(72.0, maxArtworkWidth);
                return Center(
                  child: _buildArtwork(context, song, size: side),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          _buildTrackInfo(context, song),
          const SizedBox(height: 10),
          _CompactSeekBar(playbackManager: widget.playbackManager),
          const SizedBox(height: 6),
          _buildTransportControls(context),
          const SizedBox(height: 6),
          Center(
            child: PlayerOutputButton(
              playbackManager: widget.playbackManager,
              fallbackLabel: 'Ariami Connect',
              iconSize: 18,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCombinedView(
    BuildContext context,
    Song song, {
    required bool hasQueue,
  }) {
    final colors = context.colors;
    final artworkSize = math.min(widget.width - 48.0, 212.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: _buildArtwork(context, song, size: artworkSize),
              ),
              const SizedBox(height: 14),
              _buildTrackInfo(context, song),
              const SizedBox(height: 10),
              _CompactSeekBar(playbackManager: widget.playbackManager),
              const SizedBox(height: 6),
              _buildTransportControls(context),
              const SizedBox(height: 4),
              Center(
                child: PlayerOutputButton(
                  playbackManager: widget.playbackManager,
                  fallbackLabel: 'Ariami Connect',
                  iconSize: 18,
                ),
              ),
            ],
          ),
        ),
        if (hasQueue) ...[
          Divider(height: 0.5, thickness: 0.5, color: colors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
            child: Text(
              'Up Next',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
          Expanded(child: _buildQueueList(context, fullHeight: false)),
        ],
      ],
    );
  }

  Widget _buildArtwork(
    BuildContext context,
    Song song, {
    required double size,
  }) {
    final artwork = resolveSongArtwork(songId: song.id, albumId: song.albumId);
    final radius = BorderRadius.circular(AppTheme.coverRadius + 4);

    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onOpenFullPlayer,
        child: SizedBox(
          width: size,
          height: size,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: CachedArtwork(
              albumId: artwork.cacheId,
              artworkUrl: artwork.url,
              fit: BoxFit.cover,
              borderRadius: radius,
              fallback: Container(
                color: context.colors.surfaceHigh,
                child: Icon(
                  Icons.music_note_rounded,
                  color: context.colors.textSecondary,
                  size: 44,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTrackInfo(BuildContext context, Song song) {
    final colors = context.colors;

    return InkWell(
      onTap: widget.onOpenFullPlayer,
      borderRadius: BorderRadius.circular(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AdaptiveMarqueeText(
            key: ValueKey('tablet-pane-title-${song.id}'),
            text: song.title,
            style: AppTheme.heading(17, color: colors.textPrimary),
            height: 22,
            velocity: 20,
          ),
          const SizedBox(height: 2),
          AdaptiveMarqueeText(
            key: ValueKey('tablet-pane-artist-${song.id}'),
            text: song.artist,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textSecondary, fontSize: 13),
            height: 18,
            velocity: 20,
          ),
        ],
      ),
    );
  }

  Widget _buildTransportControls(BuildContext context) {
    final colors = context.colors;
    final pm = widget.playbackManager;
    final primary = Theme.of(context).colorScheme.primary;
    final repeatMode = pm.repeatMode;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          key: const ValueKey('tablet-pane-shuffle'),
          icon: const Icon(Icons.shuffle_rounded),
          color: pm.isShuffleEnabled ? primary : colors.textPrimary,
          onPressed: pm.toggleShuffle,
          tooltip: pm.isShuffleEnabled ? 'Shuffle on' : 'Shuffle off',
          iconSize: 20,
          visualDensity: VisualDensity.compact,
        ),
        IconButton(
          key: const ValueKey('tablet-pane-prev'),
          icon: const Icon(Icons.skip_previous_rounded),
          color: colors.textPrimary,
          disabledColor: colors.textSecondary.withValues(alpha: 0.45),
          onPressed: pm.hasPrevious ? pm.skipPrevious : null,
          iconSize: 28,
        ),
        Material(
          color: colors.textPrimary,
          shape: const CircleBorder(),
          child: InkWell(
            key: const ValueKey('tablet-pane-play-pause'),
            customBorder: const CircleBorder(),
            onTap: pm.togglePlayPause,
            child: SizedBox(
              width: 46,
              height: 46,
              child: Icon(
                pm.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: colors.base,
                size: 28,
              ),
            ),
          ),
        ),
        IconButton(
          key: const ValueKey('tablet-pane-next'),
          icon: const Icon(Icons.skip_next_rounded),
          color: colors.textPrimary,
          disabledColor: colors.textSecondary.withValues(alpha: 0.45),
          onPressed: pm.hasNext ? pm.skipNext : null,
          iconSize: 28,
        ),
        IconButton(
          key: const ValueKey('tablet-pane-repeat'),
          icon: Icon(repeatMode == playback_repeat.RepeatMode.one
              ? Icons.repeat_one_rounded
              : Icons.repeat_rounded),
          color: repeatMode != playback_repeat.RepeatMode.none
              ? primary
              : colors.textPrimary,
          onPressed: pm.toggleRepeat,
          tooltip: 'Repeat: ${repeatMode.displayName}',
          iconSize: 20,
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }

  Widget _buildQueueList(BuildContext context, {required bool fullHeight}) {
    final colors = context.colors;
    final queue = widget.playbackManager.queue;
    final songs = queue.songs;

    if (songs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'Queue is empty',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: colors.textSecondary),
          ),
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(10, fullHeight ? 8 : 2, 10, 12),
      itemCount: songs.length,
      itemBuilder: (context, index) {
        final item = songs[index];
        final isCurrent = index == queue.currentIndex;
        final artwork =
            resolveSongArtwork(songId: item.id, albumId: item.albumId);

        return Material(
          color: isCurrent
              ? colors.surfaceHigh.withValues(alpha: 0.85)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => widget.playbackManager.skipToQueueItem(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 34,
                    height: 34,
                    child: CachedArtwork(
                      albumId: artwork.cacheId,
                      artworkUrl: artwork.url,
                      width: 34,
                      height: 34,
                      fit: BoxFit.cover,
                      sizeHint: ArtworkSizeHint.thumbnail,
                      borderRadius: BorderRadius.circular(5),
                      fallback: Container(
                        color: colors.surfaceHigh,
                        child: Icon(
                          Icons.music_note_rounded,
                          size: 16,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: isCurrent
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isCurrent
                                        ? Theme.of(context).colorScheme.primary
                                        : colors.textPrimary,
                                  ),
                        ),
                        Text(
                          item.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontSize: 11,
                                    color: colors.textSecondary,
                                  ),
                        ),
                      ],
                    ),
                  ),
                  if (isCurrent)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Icon(
                        widget.playbackManager.isPlaying
                            ? Icons.equalizer_rounded
                            : Icons.pause_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: selected ? colors.surfaceHigh : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? colors.textPrimary : colors.textSecondary,
                ),
          ),
        ),
      ),
    );
  }
}

class _CompactSeekBar extends StatefulWidget {
  const _CompactSeekBar({required this.playbackManager});

  final PlaybackManager playbackManager;

  @override
  State<_CompactSeekBar> createState() => _CompactSeekBarState();
}

class _CompactSeekBarState extends State<_CompactSeekBar> {
  double? _dragMs;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;

    return ValueListenableBuilder<Duration>(
      valueListenable: widget.playbackManager.positionNotifier,
      builder: (context, position, _) {
        final duration = widget.playbackManager.duration ?? Duration.zero;
        final maxMs = duration.inMilliseconds.toDouble();
        final currentMs = _dragMs ?? position.inMilliseconds.toDouble();
        final clamped = maxMs > 0 ? currentMs.clamp(0.0, maxMs) : 0.0;

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3.0,
                thumbShape:
                    const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                overlayShape:
                    const RoundSliderOverlayShape(overlayRadius: 12.0),
                activeTrackColor: primary,
                inactiveTrackColor:
                    colors.textSecondary.withValues(alpha: 0.25),
                thumbColor: primary,
                overlayColor: primary.withValues(alpha: 0.18),
              ),
              child: Slider(
                min: 0.0,
                max: maxMs > 0 ? maxMs : 1.0,
                value: clamped,
                onChanged: maxMs > 0
                    ? (value) => setState(() => _dragMs = value)
                    : null,
                onChangeEnd: maxMs > 0
                    ? (value) {
                        widget.playbackManager
                            .seek(Duration(milliseconds: value.round()));
                        setState(() => _dragMs = null);
                      }
                    : null,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    formatDurationMinSec(
                      Duration(milliseconds: clamped.round()),
                    ),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 10.5,
                          color: colors.textSecondary,
                          fontFeatures: AppTheme.tabular,
                        ),
                  ),
                  Text(
                    formatDurationMinSec(duration),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 10.5,
                          color: colors.textSecondary,
                          fontFeatures: AppTheme.tabular,
                        ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
