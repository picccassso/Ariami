import 'dart:math' as math;

import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';

import '../../models/repeat_mode.dart' as playback_repeat;
import '../../models/song.dart';
import '../../services/color_extraction_service.dart';
import '../../services/playback_manager.dart';
import '../../utils/constants.dart';
import '../common/cached_artwork.dart';
import 'player_output_button.dart';
import 'player_seek_bar.dart';
import 'progress_fill.dart';

enum _InspectorTab { nowPlaying, upNext }

const _kShellRadius = BorderRadius.all(Radius.circular(18));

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
  final bool isOpen;
  final VoidCallback onOpenFullPlayer, onCollapse;

  @override
  State<TabletNowPlayingPane> createState() => _TabletNowPlayingPaneState();
}

class _TabletNowPlayingPaneState extends State<TabletNowPlayingPane> {
  static const _dismissDragFraction = 0.3;
  static const _dismissFlingVelocity = 500.0;

  _InspectorTab _activeTab = _InspectorTab.nowPlaying;
  double _dismissDragDx = 0.0;
  bool _isDismissingDrag = false;

  @override
  void didUpdateWidget(covariant TabletNowPlayingPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isOpen && widget.isOpen) {
      _dismissDragDx = 0.0;
      _isDismissingDrag = false;
    }
  }

  void _resetDrag() {
    if (!_isDismissingDrag) return;
    setState(() { _dismissDragDx = 0.0; _isDismissingDrag = false; });
  }

  void _onDismissDragEnd(DragEndDetails details) {
    if (!_isDismissingDrag) return;
    if (_dismissDragDx > widget.width * _dismissDragFraction ||
        (details.primaryVelocity ?? 0) > _dismissFlingVelocity) {
      widget.onCollapse();
    } else {
      _resetDrag();
    }
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.playbackManager.currentSong;
    if (song == null) return const SizedBox.shrink();

    final coverColors = ColorExtractionService();
    final appColors = context.colors;

    return GestureDetector(
      onHorizontalDragStart: (_) => _isDismissingDrag = true,
      onHorizontalDragUpdate: (d) {
        if (!_isDismissingDrag) return;
        final next = (_dismissDragDx + d.delta.dx).clamp(0.0, widget.width);
        if (next != _dismissDragDx) setState(() => _dismissDragDx = next);
      },
      onHorizontalDragEnd: _onDismissDragEnd,
      onHorizontalDragCancel: _resetDrag,
      child: ListenableBuilder(
        listenable: coverColors,
        builder: (context, _) {
          final cover = coverColors.currentColors;
          final sleeve = PlayerColors.fromSeed(cover.primary, ambient: cover.ambientColors);
          final topTint = Color.lerp(appColors.base, sleeve.band, 0.35)!;

          return AnimatedSlide(
            offset: Offset(_dismissDragDx / widget.width, 0),
            duration: _isDismissingDrag ? Duration.zero : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: SizedBox(
              width: widget.width,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: _kShellRadius,
                  border: Border.all(color: appColors.border, width: 0.75),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 24, offset: const Offset(-4, 6))],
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
                      border: Border(left: BorderSide(color: appColors.border, width: 0.5)),
                    ),
                    child: SafeArea(
                      left: false,
                      child: LayoutBuilder(builder: (ctx, c) => _buildContent(ctx, song, compact: c.maxHeight < 600.0)),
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

  Widget _buildContent(BuildContext context, Song song, {required bool compact}) {
    final colors = context.colors;
    final queueLen = widget.playbackManager.queue.length;
    Widget queue(bool full) => TabletQueueList(
          playbackManager: widget.playbackManager,
          padding: EdgeInsets.fromLTRB(10, full ? 8 : 2, 10, 12),
          currentBackground: colors.surfaceHigh.withValues(alpha: 0.85),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _buildHeader(context, compact, queueLen),
      Divider(height: 0.5, thickness: 0.5, color: colors.border),
      Expanded(
        child: compact
            ? (_activeTab == _InspectorTab.upNext ? queue(true) : _buildNowPlaying(context, song, expandArtwork: true))
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _buildNowPlaying(context, song, expandArtwork: false),
                if (queueLen > 1) ...[
                  Divider(height: 0.5, thickness: 0.5, color: colors.border),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                    child: Text('Up Next',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(color: colors.textSecondary, fontWeight: FontWeight.w600)),
                  ),
                  Expanded(child: queue(false)),
                ],
              ]),
      ),
    ]);
  }

  Widget _buildHeader(BuildContext context, bool compact, int queueCount) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      child: Row(children: [
        Expanded(
          child: compact
              ? Row(children: [
                  TabletTabPill(
                    label: 'Playing',
                    selected: _activeTab == _InspectorTab.nowPlaying,
                    onTap: () => setState(() => _activeTab = _InspectorTab.nowPlaying),
                  ),
                  const SizedBox(width: 6),
                  TabletTabPill(
                    label: queueCount > 1 ? 'Up Next ($queueCount)' : 'Up Next',
                    selected: _activeTab == _InspectorTab.upNext,
                    onTap: () => setState(() => _activeTab = _InspectorTab.upNext),
                  ),
                ])
              : Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text('Now Playing', style: AppTheme.heading(14, color: colors.textSecondary)),
                ),
        ),
        playerIconBtn(Icons.open_in_full_rounded, widget.onOpenFullPlayer,
            key: const ValueKey('tablet-pane-expand-full-player'), size: 18, color: colors.textSecondary, tooltip: 'Open full player', compact: true),
        playerIconBtn(Icons.chevron_right_rounded, widget.onCollapse,
            key: const ValueKey('tablet-pane-collapse'), size: 22, color: colors.textSecondary, tooltip: 'Hide player pane', compact: true),
      ]),
    );
  }

  Widget _buildNowPlaying(BuildContext context, Song song, {required bool expandArtwork}) {
    final maxWidth = widget.width - 48.0;
    final pm = widget.playbackManager;
    final colors = context.colors;

    return Padding(
      padding: EdgeInsets.fromLTRB(18, expandArtwork ? 14 : 16, 18, expandArtwork ? 14 : 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (expandArtwork)
          Expanded(
            child: LayoutBuilder(
              builder: (_, c) => Center(child: _buildArtwork(song, math.min(maxWidth, c.maxHeight).clamp(72.0, maxWidth))),
            ),
          )
        else
          Center(child: _buildArtwork(song, math.min(maxWidth, 212.0))),
        const SizedBox(height: 14),
        InkWell(
          onTap: widget.onOpenFullPlayer,
          borderRadius: BorderRadius.circular(8),
          child: SongMarqueePair(
            title: song.title,
            artist: song.artist,
            titleKey: ValueKey('tablet-pane-title-${song.id}'),
            artistKey: ValueKey('tablet-pane-artist-${song.id}'),
            titleStyle: AppTheme.heading(17, color: colors.textPrimary),
            artistStyle: Theme.of(context).textTheme.bodySmall?.copyWith(color: colors.textSecondary, fontSize: 13),
            titleHeight: 22,
            artistHeight: 18,
            spacing: 2,
            titleVelocity: 20,
          ),
        ),
        const SizedBox(height: 10),
        ValueListenableBuilder<Duration>(
          valueListenable: pm.positionNotifier,
          builder: (_, pos, __) => PlayerSeekBar(position: pos, duration: pm.duration ?? Duration.zero, onSeek: pm.seek, compact: true),
        ),
        const SizedBox(height: 6),
        _buildTransportControls(context),
        SizedBox(height: expandArtwork ? 6 : 4),
        PlayerOutputVolumeSlider(playbackManager: pm, compact: true),
        Center(child: PlayerOutputButton(playbackManager: pm, fallbackLabel: 'Ariami Connect', iconSize: 18)),
      ]),
    );
  }

  Widget _buildArtwork(Song song, double size) {
    final radius = AppTheme.coverRadius + 4;
    final br = BorderRadius.circular(radius);
    return Material(
      color: Colors.transparent,
      borderRadius: br,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onOpenFullPlayer,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: br,
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 18, offset: const Offset(0, 8))],
          ),
          child: PlayerSongArtwork(song: song, radius: radius, fallbackIconSize: 44),
        ),
      ),
    );
  }

  Widget _buildTransportControls(BuildContext context) {
    final colors = context.colors;
    final pm = widget.playbackManager;
    final primary = Theme.of(context).colorScheme.primary;
    final repeatMode = pm.repeatMode;
    final disabled = colors.textSecondary.withValues(alpha: 0.45);

    return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
      playerIconBtn(Icons.shuffle_rounded, pm.toggleShuffle,
          key: const ValueKey('tablet-pane-shuffle'), size: 20, color: pm.isShuffleEnabled ? primary : colors.textPrimary,
          tooltip: pm.isShuffleEnabled ? 'Shuffle on' : 'Shuffle off', compact: true),
      playerIconBtn(Icons.skip_previous_rounded, pm.hasPrevious ? pm.skipPrevious : null,
          key: const ValueKey('tablet-pane-prev'), size: 28, color: colors.textPrimary, disabledColor: disabled),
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
            child: Icon(pm.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, color: colors.base, size: 28),
          ),
        ),
      ),
      playerIconBtn(Icons.skip_next_rounded, pm.hasNext ? pm.skipNext : null,
          key: const ValueKey('tablet-pane-next'), size: 28, color: colors.textPrimary, disabledColor: disabled),
      playerIconBtn(
        repeatMode == playback_repeat.RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
        pm.toggleRepeat,
        key: const ValueKey('tablet-pane-repeat'),
        size: 20,
        color: repeatMode != playback_repeat.RepeatMode.none ? primary : colors.textPrimary,
        tooltip: 'Repeat: ${repeatMode.displayName}',
        compact: true,
      ),
    ]);
  }
}

class TabletTabPill extends StatelessWidget {
  const TabletTabPill({super.key, required this.label, required this.selected, required this.onTap, this.selectedColor, this.compact = true});
  final String label;
  final bool selected, compact;
  final VoidCallback onTap;
  final Color? selectedColor;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(compact ? 8 : 7);
    return Material(
      color: selected ? (selectedColor ?? colors.surfaceHigh) : Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 11, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: compact ? 12 : 12.5,
              fontWeight: selected ? (compact ? FontWeight.w700 : FontWeight.w600) : FontWeight.w500,
              color: selected ? colors.textPrimary : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class TabletQueueList extends StatelessWidget {
  const TabletQueueList({
    super.key,
    required this.playbackManager,
    required this.padding,
    required this.currentBackground,
    this.showDuration = false,
  });

  final PlaybackManager playbackManager;
  final EdgeInsets padding;
  final Color currentBackground;
  final bool showDuration;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final queue = playbackManager.queue;
    final songs = queue.songs;
    final primary = Theme.of(context).colorScheme.primary;

    if (songs.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text('Queue is empty', style: TextStyle(color: colors.textSecondary, fontSize: 13)),
        ),
      );
    }

    return ListView.builder(
      padding: padding,
      itemCount: songs.length,
      itemBuilder: (context, index) {
        final item = songs[index];
        final isCurrent = index == queue.currentIndex;
        return Material(
          color: isCurrent ? currentBackground : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => playbackManager.skipToQueueItem(index),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: showDuration ? 7 : 6),
              child: Row(children: [
                PlayerSongArtwork(song: item, size: showDuration ? 36 : 34, radius: 5, sizeHint: ArtworkSizeHint.thumbnail, fallbackIconSize: 16),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: showDuration ? 13 : 12.5,
                          fontWeight: isCurrent ? (showDuration ? FontWeight.w600 : FontWeight.w700) : FontWeight.w500,
                          color: isCurrent ? primary : colors.textPrimary,
                        )),
                    Text(item.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: showDuration ? 11.5 : 11, color: colors.textSecondary)),
                  ]),
                ),
                if (showDuration) ...[
                  const SizedBox(width: 8),
                  Text(formatDurationMinSec(item.duration),
                      style: TextStyle(fontSize: 11, color: colors.textSecondary, fontFeatures: AppTheme.tabular)),
                ] else if (isCurrent)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(playbackManager.isPlaying ? Icons.equalizer_rounded : Icons.pause_rounded, size: 16, color: primary),
                  ),
              ]),
            ),
          ),
        );
      },
    );
  }
}
