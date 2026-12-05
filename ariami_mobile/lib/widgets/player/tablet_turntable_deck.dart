import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/repeat_mode.dart' as playback_repeat;
import '../../models/song.dart';
import '../../services/playback_manager.dart';
import '../../utils/constants.dart';
import 'player_lyrics_view.dart';
import 'player_output_button.dart';
import 'player_seek_bar.dart';
import 'progress_fill.dart';
import 'tablet_now_playing_pane.dart';

enum _DeckDrawer { lyrics, queue }

class TabletTurntableDeck extends StatefulWidget {
  const TabletTurntableDeck({
    super.key,
    required this.playbackManager,
    required this.song,
    required this.isFavorite,
    required this.hasLyrics,
    required this.onMinimize,
    required this.onToggleFavorite,
    required this.onAddToPlaylist,
    required this.onSkipPrevious,
    required this.onSkipNext,
    this.onAlbumTap,
    this.onArtistTap,
  });

  final PlaybackManager playbackManager;
  final Song song;
  final bool isFavorite, hasLyrics;
  final VoidCallback onMinimize, onToggleFavorite, onAddToPlaylist, onSkipPrevious, onSkipNext;
  final VoidCallback? onAlbumTap, onArtistTap;

  @override
  State<TabletTurntableDeck> createState() => _TabletTurntableDeckState();
}

class _TabletTurntableDeckState extends State<TabletTurntableDeck> with SingleTickerProviderStateMixin {
  static const _idleDelay = Duration(seconds: 25);
  static const _animDuration = Duration(milliseconds: 420);

  late final AnimationController _discController;
  Timer? _idleTimer;
  bool _isIdle = false;
  _DeckDrawer? _drawer;

  bool get _canAutoIdle => _drawer == null && widget.playbackManager.isPlaying && !widget.playbackManager.isLoading;

  @override
  void initState() {
    super.initState();
    _discController = AnimationController(vsync: this, duration: const Duration(seconds: 16));
    _syncDiscSpin();
    _restartIdleTimer();
  }

  @override
  void didUpdateWidget(covariant TabletTurntableDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncDiscSpin();
    if (_drawer == _DeckDrawer.lyrics && !widget.hasLyrics) _drawer = null;
    if (!_canAutoIdle) {
      _idleTimer?.cancel();
      if (_isIdle && _drawer != null) _isIdle = false;
    } else if (!_isIdle && !(_idleTimer?.isActive ?? false)) {
      _restartIdleTimer();
    }
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _discController.dispose();
    super.dispose();
  }

  void _syncDiscSpin() {
    final spin = widget.playbackManager.isPlaying && !widget.playbackManager.isLoading;
    if (spin && !_discController.isAnimating) {
      _discController.repeat();
    } else if (!spin && _discController.isAnimating) {
      _discController.stop(canceled: false);
    }
  }

  void _restartIdleTimer() {
    _idleTimer?.cancel();
    if (!_canAutoIdle) return;
    _idleTimer = Timer(_idleDelay, () {
      if (mounted && _canAutoIdle) setState(() => _isIdle = true);
    });
  }

  void _toggleDrawer(_DeckDrawer target) {
    setState(() {
      _drawer = _drawer == target ? null : target;
      if (_drawer != null) _isIdle = false;
    });
    _restartIdleTimer();
  }

  @override
  Widget build(BuildContext context) {
    final fg = context.colors.textPrimary;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) { if (!_isIdle) _restartIdleTimer(); },
      child: Stack(fit: StackFit.expand, children: [
        Row(children: [
          Expanded(
            child: Column(children: [
              _buildTopBar(context),
              Expanded(child: _buildStage(context)),
              _buildBottomConsole(context),
            ]),
          ),
          _buildOptionalDrawer(context),
        ]),
        if (_isIdle)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () { setState(() => _isIdle = false); _restartIdleTimer(); },
            ),
          ),
        Positioned(
          left: 0, right: 0, bottom: 0,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _isIdle ? 1 : 0,
              duration: _animDuration,
              child: ValueListenableBuilder<Duration>(
                valueListenable: widget.playbackManager.positionNotifier,
                builder: (_, __, ___) {
                  final pm = widget.playbackManager;
                  final total = pm.duration?.inMilliseconds ?? 0;
                  final frac = total > 0 ? (pm.position.inMilliseconds / total).clamp(0.0, 1.0) : 0.0;
                  return SizedBox(
                    height: 2.5,
                    child: ColoredBox(
                      color: fg.withValues(alpha: 0.1),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: frac,
                        child: ColoredBox(color: fg.withValues(alpha: 0.55)),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final fg = context.colors.textPrimary;
    return AnimatedOpacity(
      opacity: _isIdle ? 0 : 1,
      duration: _animDuration,
      curve: Curves.easeInOut,
      child: IgnorePointer(
        ignoring: _isIdle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(children: [
            playerIconBtn(Icons.arrow_back_ios_new_rounded, widget.onMinimize, size: 20, color: fg, tooltip: 'Back'),
            const Spacer(),
            PlayerOutputPill(playbackManager: widget.playbackManager, iconSize: 18, horizontalPadding: 6),
            const Spacer(),
            playerIconBtn(LucideIcons.heart, widget.onToggleFavorite,
                size: 20, color: widget.isFavorite ? Colors.red : fg, tooltip: widget.isFavorite ? 'Remove from favorites' : 'Add to favorites'),
            playerIconBtn(LucideIcons.listPlus, widget.onAddToPlaylist, size: 20, color: fg, tooltip: 'Add to playlist'),
            playerIconBtn(LucideIcons.maximize2, () {
              _idleTimer?.cancel();
              setState(() { _drawer = null; _isIdle = true; });
            }, size: 18, color: fg, tooltip: 'Clean display mode'),
          ]),
        ),
      ),
    );
  }

  Widget _buildStage(BuildContext context) {
    final colors = context.colors;
    final song = widget.song;
    final album = song.album?.trim();
    final showAlbum = album != null && album.isNotEmpty && album != 'Unknown Album';

    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 680;
      final baseSide = math.min(constraints.maxHeight * 0.78, constraints.maxWidth * 0.36).clamp(160.0, 320.0);
      final sleeveSize = _isIdle ? math.min(baseSide * 1.14, constraints.maxHeight * 0.84) : baseSide;
      final titleSize = (_isIdle ? 54.0 : 46.0) * (compact ? 0.78 : 1.0);

      return Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 24 : 44),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            GestureDetector(
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v < -300 && widget.playbackManager.hasNext) {
                  widget.onSkipNext();
                } else if (v > 300 && widget.playbackManager.hasPrevious) {
                  widget.onSkipPrevious();
                }
              },
              child: AnimatedContainer(
                duration: _animDuration,
                curve: Curves.easeOutCubic,
                width: sleeveSize * 1.22,
                height: sleeveSize,
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
                  Positioned(
                    right: 0,
                    child: RotationTransition(
                      turns: _discController,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          size: Size.square(sleeveSize * 0.94),
                          painter: _VinylDiscPainter(labelColor: Theme.of(context).colorScheme.primary),
                        ),
                      ),
                    ),
                  ),
                  AnimatedContainer(
                    duration: _animDuration,
                    curve: Curves.easeOutCubic,
                    width: sleeveSize,
                    height: sleeveSize,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.48), blurRadius: 36, offset: const Offset(10, 16))],
                    ),
                    child: PlayerSongArtwork(
                      key: ValueKey('deck-art-${song.albumId ?? song.id}'),
                      song: song,
                      size: sleeveSize,
                      radius: 8,
                      fallbackIcon: LucideIcons.music,
                      fallbackIconSize: sleeveSize * 0.3,
                    ),
                  ),
                ]),
              ),
            ),
            SizedBox(width: compact ? 28 : 48),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: compact ? 280 : 420),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  GestureDetector(
                    onTap: _isIdle ? null : widget.onAlbumTap,
                    child: AnimatedDefaultTextStyle(
                      duration: _animDuration,
                      curve: Curves.easeOutCubic,
                      style: AppTheme.display(titleSize, color: colors.textPrimary),
                      child: Text(song.title, key: ValueKey('title-${song.id}-${song.title}'), maxLines: 3, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: _isIdle ? null : widget.onArtistTap,
                    child: Text(
                      song.artist,
                      key: ValueKey('artist-${song.id}-${song.artist}'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: compact ? 16 : 19, fontWeight: FontWeight.w500, color: colors.textSecondary),
                    ),
                  ),
                  if (showAlbum)
                    AnimatedOpacity(
                      opacity: _isIdle ? 0 : 1,
                      duration: _animDuration,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: GestureDetector(
                          onTap: _isIdle ? null : widget.onAlbumTap,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: colors.textPrimary.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: colors.textPrimary.withValues(alpha: 0.12)),
                            ),
                            child: Text(album, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: colors.textSecondary)),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          ]),
        ),
      );
    });
  }

  Widget _buildBottomConsole(BuildContext context) {
    final colors = context.colors;
    final pm = widget.playbackManager;
    final scheme = Theme.of(context).colorScheme;
    final muted = colors.textPrimary.withValues(alpha: 0.78);

    return AnimatedSize(
      duration: _animDuration,
      curve: Curves.easeInOutCubic,
      alignment: Alignment.bottomCenter,
      child: _isIdle
          ? const SizedBox(width: double.infinity, height: 0)
          : Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 14),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ValueListenableBuilder<Duration>(
                  valueListenable: pm.positionNotifier,
                  builder: (_, __, ___) => PlayerSeekBar(position: pm.position, duration: pm.duration ?? Duration.zero, onSeek: pm.seek),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(
                    child: Row(children: [
                      playerIconBtn(Icons.shuffle_rounded, pm.toggleShuffle,
                          size: 22, color: pm.isShuffleEnabled ? scheme.primary : muted, tooltip: pm.isShuffleEnabled ? 'Shuffle on' : 'Shuffle off'),
                      playerIconBtn(
                        pm.repeatMode == playback_repeat.RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                        pm.toggleRepeat,
                        size: 22,
                        color: pm.repeatMode != playback_repeat.RepeatMode.none ? scheme.primary : muted,
                        tooltip: switch (pm.repeatMode) {
                          playback_repeat.RepeatMode.none => 'Repeat off',
                          playback_repeat.RepeatMode.all => 'Repeat all',
                          playback_repeat.RepeatMode.one => 'Repeat one',
                        },
                      ),
                    ]),
                  ),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    playerIconBtn(LucideIcons.skipBack, pm.hasPrevious ? widget.onSkipPrevious : null,
                        size: 28, color: colors.textPrimary, tooltip: 'Previous'),
                    const SizedBox(width: 14),
                    Material(
                      color: scheme.primary,
                      shape: const CircleBorder(),
                      elevation: 6,
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: pm.isLoading ? null : pm.togglePlayPause,
                        child: SizedBox(
                          width: 52,
                          height: 52,
                          child: Center(
                            child: pm.isLoading
                                ? SizedBox(
                                    width: 22, height: 22,
                                    child: CircularProgressIndicator(strokeWidth: 2.5, valueColor: AlwaysStoppedAnimation(scheme.onPrimary)),
                                  )
                                : Icon(pm.isPlaying ? LucideIcons.pause : LucideIcons.play, color: scheme.onPrimary, size: 26),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    playerIconBtn(LucideIcons.skipForward, pm.hasNext ? widget.onSkipNext : null,
                        size: 28, color: colors.textPrimary, tooltip: 'Next'),
                  ]),
                  Expanded(
                    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      playerIconBtn(
                        Icons.lyrics_outlined,
                        widget.hasLyrics ? () => _toggleDrawer(_DeckDrawer.lyrics) : null,
                        size: 21,
                        color: !widget.hasLyrics
                            ? colors.textSecondary.withValues(alpha: 0.35)
                            : (_drawer == _DeckDrawer.lyrics ? scheme.primary : muted),
                        tooltip: widget.hasLyrics ? 'Lyrics' : 'No lyrics available',
                      ),
                      playerIconBtn(LucideIcons.listMusic, () => _toggleDrawer(_DeckDrawer.queue),
                          size: 21, color: _drawer == _DeckDrawer.queue ? scheme.primary : muted, tooltip: 'Up Next'),
                    ]),
                  ),
                ]),
              ]),
            ),
    );
  }

  Widget _buildOptionalDrawer(BuildContext context) {
    final colors = context.colors;
    final tabSelected = colors.textPrimary.withValues(alpha: 0.14);

    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.centerRight,
      child: _drawer == null || _isIdle
          ? const SizedBox.shrink()
          : SizedBox(
              width: 340,
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
                  child: Row(children: [
                    if (widget.hasLyrics) ...[
                      TabletTabPill(label: 'Lyrics', selected: _drawer == _DeckDrawer.lyrics, selectedColor: tabSelected, compact: false,
                          onTap: () => setState(() => _drawer = _DeckDrawer.lyrics)),
                      const SizedBox(width: 6),
                    ],
                    TabletTabPill(label: 'Up Next', selected: _drawer == _DeckDrawer.queue, selectedColor: tabSelected, compact: false,
                        onTap: () => setState(() => _drawer = _DeckDrawer.queue)),
                    const Spacer(),
                    playerIconBtn(Icons.close_rounded, () { setState(() => _drawer = null); _restartIdleTimer(); },
                        size: 20, color: colors.textSecondary, tooltip: 'Close'),
                  ]),
                ),
                Divider(height: 1, color: colors.textPrimary.withValues(alpha: 0.1)),
                Expanded(
                  child: _drawer == _DeckDrawer.lyrics
                      ? PlayerLyricsView(key: ValueKey('deck-lyrics-${widget.song.id}'), song: widget.song)
                      : TabletQueueList(
                          playbackManager: widget.playbackManager,
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
                          currentBackground: colors.textPrimary.withValues(alpha: 0.11),
                          showDuration: true,
                        ),
                ),
              ]),
            ),
    );
  }
}

class _VinylDiscPainter extends CustomPainter {
  const _VinylDiscPainter({required this.labelColor});
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    const black = Color(0xFF101114);

    canvas.drawCircle(c, r, Paint()..color = black);
    final groove = Paint()..color = Colors.white.withValues(alpha: 0.055)..style = PaintingStyle.stroke..strokeWidth = 1.0;
    for (double f = 0.42; f < 0.96; f += 0.06) {
      canvas.drawCircle(c, r * f, groove);
    }
    canvas.drawCircle(c, r * 0.99, Paint()..color = Colors.white.withValues(alpha: 0.12)..style = PaintingStyle.stroke..strokeWidth = 1.2);
    canvas.drawCircle(c, r * 0.24, Paint()..color = labelColor);
    canvas.drawCircle(c, r * 0.04, Paint()..color = black);
  }

  @override
  bool shouldRepaint(covariant _VinylDiscPainter old) => old.labelColor != labelColor;
}
