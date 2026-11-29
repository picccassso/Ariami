import 'dart:async';
import 'dart:math' as math;

import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/repeat_mode.dart' as playback_repeat;
import '../../models/song.dart';
import '../../services/playback_manager.dart';
import '../../utils/artwork_url.dart';
import '../../utils/constants.dart';
import '../common/cached_artwork.dart';
import 'player_lyrics_view.dart';
import 'player_output_button.dart';
import 'player_seek_bar.dart';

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
  final bool isFavorite;
  final bool hasLyrics;
  final VoidCallback onMinimize;
  final VoidCallback onToggleFavorite;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onSkipPrevious;
  final VoidCallback onSkipNext;
  final VoidCallback? onAlbumTap;
  final VoidCallback? onArtistTap;

  @override
  State<TabletTurntableDeck> createState() => _TabletTurntableDeckState();
}

class _TabletTurntableDeckState extends State<TabletTurntableDeck>
    with SingleTickerProviderStateMixin {
  static const _idleDelay = Duration(seconds: 25);
  static const _animDuration = Duration(milliseconds: 420);

  late final AnimationController _discController;
  Timer? _idleTimer;
  bool _isIdle = false;
  _DeckDrawer? _drawer;

  bool get _canAutoIdle =>
      _drawer == null &&
      widget.playbackManager.isPlaying &&
      !widget.playbackManager.isLoading;

  @override
  void initState() {
    super.initState();
    _discController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    );
    _syncDiscSpin();
    _restartIdleTimer();
  }

  @override
  void didUpdateWidget(covariant TabletTurntableDeck oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncDiscSpin();
    if (_drawer == _DeckDrawer.lyrics && !widget.hasLyrics) {
      _drawer = null;
    }
    if (!_canAutoIdle) {
      _idleTimer?.cancel();
      if (_isIdle && _drawer != null) _isIdle = false;
    } else if (!_isIdle && (_idleTimer == null || !_idleTimer!.isActive)) {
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
    final shouldSpin =
        widget.playbackManager.isPlaying && !widget.playbackManager.isLoading;
    if (shouldSpin) {
      if (!_discController.isAnimating) _discController.repeat();
    } else if (_discController.isAnimating) {
      _discController.stop(canceled: false);
    }
  }

  void _restartIdleTimer() {
    _idleTimer?.cancel();
    if (!_canAutoIdle) return;
    _idleTimer = Timer(_idleDelay, () {
      if (mounted && _canAutoIdle) {
        setState(() => _isIdle = true);
      }
    });
  }

  void _wakeControls() {
    if (_isIdle) setState(() => _isIdle = false);
    _restartIdleTimer();
  }

  void _enterIdle() {
    _idleTimer?.cancel();
    setState(() {
      _drawer = null;
      _isIdle = true;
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
    final colors = context.colors;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (!_isIdle) _restartIdleTimer();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          _buildTopBar(context),
                          Expanded(child: _buildStage(context)),
                        ],
                      ),
                    ),
                    _buildOptionalDrawer(context),
                  ],
                ),
              ),
              _buildBottomConsole(context),
            ],
          ),
          if (_isIdle)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _wakeControls,
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _isIdle ? 1 : 0,
                duration: _animDuration,
                child: _IdleProgressHairline(
                  playbackManager: widget.playbackManager,
                  color: colors.textPrimary.withValues(alpha: 0.55),
                  trackColor: colors.textPrimary.withValues(alpha: 0.1),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final colors = context.colors;
    return AnimatedOpacity(
      opacity: _isIdle ? 0 : 1,
      duration: _animDuration,
      curve: Curves.easeInOut,
      child: IgnorePointer(
        ignoring: _isIdle,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                color: colors.textPrimary,
                onPressed: widget.onMinimize,
                tooltip: 'Back',
              ),
              const Spacer(),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.textPrimary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: colors.textPrimary.withValues(alpha: 0.12),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: PlayerOutputButton(
                    playbackManager: widget.playbackManager,
                    fallbackLabel: 'Ariami Connect',
                    iconSize: 18,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                icon: Icon(
                  LucideIcons.heart,
                  size: 20,
                  color: widget.isFavorite ? Colors.red : colors.textPrimary,
                ),
                onPressed: widget.onToggleFavorite,
                tooltip: widget.isFavorite
                    ? 'Remove from favorites'
                    : 'Add to favorites',
              ),
              IconButton(
                icon: const Icon(LucideIcons.listPlus, size: 20),
                color: colors.textPrimary,
                onPressed: widget.onAddToPlaylist,
                tooltip: 'Add to playlist',
              ),
              IconButton(
                icon: const Icon(LucideIcons.maximize2, size: 18),
                color: colors.textPrimary,
                onPressed: _enterIdle,
                tooltip: 'Clean display mode',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStage(BuildContext context) {
    final colors = context.colors;
    final song = widget.song;
    final album = song.album?.trim();
    final showAlbum =
        album != null && album.isNotEmpty && album != 'Unknown Album';

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 680;
        final baseSide = math
            .min(constraints.maxHeight * 0.78, constraints.maxWidth * 0.36)
            .clamp(160.0, 320.0);
        final sleeveSize =
            _isIdle ? math.min(baseSide * 1.14, constraints.maxHeight * 0.84) : baseSide;
        final discSize = sleeveSize * 0.94;
        final discPeek = sleeveSize * 0.22;
        final titleSize = (_isIdle ? 54.0 : 46.0) * (compact ? 0.78 : 1.0);

        return Center(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: compact ? 24 : 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                GestureDetector(
                  onHorizontalDragEnd: (details) {
                    final v = details.primaryVelocity ?? 0;
                    if (v < -300 && widget.playbackManager.hasNext) {
                      widget.onSkipNext();
                    } else if (v > 300 && widget.playbackManager.hasPrevious) {
                      widget.onSkipPrevious();
                    }
                  },
                  child: AnimatedContainer(
                    duration: _animDuration,
                    curve: Curves.easeOutCubic,
                    width: sleeveSize + discPeek,
                    height: sleeveSize,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.centerLeft,
                      children: [
                        Positioned(
                          right: 0,
                          child: RotationTransition(
                            turns: _discController,
                            child: _VinylDisc(
                              size: discSize,
                              labelColor: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                        ),
                        _AlbumSleeve(song: song, size: sleeveSize),
                      ],
                    ),
                  ),
                ),
                SizedBox(width: compact ? 28 : 48),
                Flexible(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: compact ? 280 : 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GestureDetector(
                          onTap: _isIdle ? null : widget.onAlbumTap,
                          child: AnimatedDefaultTextStyle(
                            duration: _animDuration,
                            curve: Curves.easeOutCubic,
                            style: AppTheme.display(
                              titleSize,
                              color: colors.textPrimary,
                            ),
                            child: Text(
                              song.title,
                              key: ValueKey('title-${song.id}-${song.title}'),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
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
                            style: TextStyle(
                              fontSize: compact ? 16 : 19,
                              fontWeight: FontWeight.w500,
                              color: colors.textSecondary,
                            ),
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
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: colors.textPrimary
                                        .withValues(alpha: 0.06),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: colors.textPrimary
                                          .withValues(alpha: 0.12),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    child: Text(
                                      album,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomConsole(BuildContext context) {
    final colors = context.colors;
    final pm = widget.playbackManager;
    final primary = Theme.of(context).colorScheme.primary;
    final onPrimary = Theme.of(context).colorScheme.onPrimary;

    return AnimatedSize(
      duration: _animDuration,
      curve: Curves.easeInOutCubic,
      alignment: Alignment.bottomCenter,
      child: _isIdle
          ? const SizedBox(width: double.infinity, height: 0)
          : DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.26),
                border: Border(
                  top: BorderSide(
                    color: colors.textPrimary.withValues(alpha: 0.12),
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<Duration>(
                      valueListenable: pm.positionNotifier,
                      builder: (context, _, __) => PlayerSeekBar(
                        position: pm.position,
                        duration: pm.duration ?? Duration.zero,
                        onSeek: pm.seek,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              IconButton(
                                icon: const Icon(Icons.shuffle_rounded, size: 22),
                                onPressed: pm.toggleShuffle,
                                color: pm.isShuffleEnabled
                                    ? primary
                                    : colors.textPrimary.withValues(alpha: 0.78),
                                tooltip: pm.isShuffleEnabled
                                    ? 'Shuffle on'
                                    : 'Shuffle off',
                              ),
                              IconButton(
                                icon: Icon(_repeatIcon(pm.repeatMode), size: 22),
                                onPressed: pm.toggleRepeat,
                                color: pm.repeatMode !=
                                        playback_repeat.RepeatMode.none
                                    ? primary
                                    : colors.textPrimary.withValues(alpha: 0.78),
                                tooltip: _repeatTooltip(pm.repeatMode),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(LucideIcons.skipBack, size: 28),
                              color: colors.textPrimary,
                              onPressed: pm.hasPrevious
                                  ? widget.onSkipPrevious
                                  : null,
                              tooltip: 'Previous',
                            ),
                            const SizedBox(width: 14),
                            SizedBox(
                              width: 52,
                              height: 52,
                              child: Material(
                                color: primary,
                                shape: const CircleBorder(),
                                elevation: 6,
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: pm.isLoading ? null : pm.togglePlayPause,
                                  child: Center(
                                    child: pm.isLoading
                                        ? SizedBox(
                                            width: 22,
                                            height: 22,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.5,
                                              valueColor:
                                                  AlwaysStoppedAnimation<Color>(
                                                onPrimary,
                                              ),
                                            ),
                                          )
                                        : Icon(
                                            pm.isPlaying
                                                ? LucideIcons.pause
                                                : LucideIcons.play,
                                            color: onPrimary,
                                            size: 26,
                                          ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            IconButton(
                              icon:
                                  const Icon(LucideIcons.skipForward, size: 28),
                              color: colors.textPrimary,
                              onPressed: pm.hasNext ? widget.onSkipNext : null,
                              tooltip: 'Next',
                            ),
                          ],
                        ),
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.lyrics_outlined,
                                  size: 21,
                                  color: !widget.hasLyrics
                                      ? colors.textSecondary
                                          .withValues(alpha: 0.35)
                                      : _drawer == _DeckDrawer.lyrics
                                          ? primary
                                          : colors.textPrimary
                                              .withValues(alpha: 0.78),
                                ),
                                onPressed: widget.hasLyrics
                                    ? () => _toggleDrawer(_DeckDrawer.lyrics)
                                    : null,
                                tooltip: widget.hasLyrics
                                    ? 'Lyrics'
                                    : 'No lyrics available',
                              ),
                              IconButton(
                                icon: Icon(
                                  LucideIcons.listMusic,
                                  size: 21,
                                  color: _drawer == _DeckDrawer.queue
                                      ? primary
                                      : colors.textPrimary
                                          .withValues(alpha: 0.78),
                                ),
                                onPressed: () =>
                                    _toggleDrawer(_DeckDrawer.queue),
                                tooltip: 'Up Next',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildOptionalDrawer(BuildContext context) {
    final colors = context.colors;
    final open = _drawer != null && !_isIdle;

    return AnimatedSize(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      alignment: Alignment.centerRight,
      child: !open
          ? const SizedBox.shrink()
          : Container(
              width: 340,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.24),
                border: Border(
                  left: BorderSide(
                    color: colors.textPrimary.withValues(alpha: 0.12),
                  ),
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
                    child: Row(
                      children: [
                        if (widget.hasLyrics)
                          _DrawerTab(
                            label: 'Lyrics',
                            selected: _drawer == _DeckDrawer.lyrics,
                            onTap: () => setState(
                              () => _drawer = _DeckDrawer.lyrics,
                            ),
                          ),
                        if (widget.hasLyrics) const SizedBox(width: 6),
                        _DrawerTab(
                          label: 'Up Next',
                          selected: _drawer == _DeckDrawer.queue,
                          onTap: () => setState(
                            () => _drawer = _DeckDrawer.queue,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, size: 20),
                          color: colors.textSecondary,
                          onPressed: () {
                            setState(() => _drawer = null);
                            _restartIdleTimer();
                          },
                          tooltip: 'Close',
                        ),
                      ],
                    ),
                  ),
                  Divider(
                    height: 1,
                    color: colors.textPrimary.withValues(alpha: 0.1),
                  ),
                  Expanded(
                    child: _drawer == _DeckDrawer.lyrics
                        ? PlayerLyricsView(
                            key: ValueKey('deck-lyrics-${widget.song.id}'),
                            song: widget.song,
                          )
                        : _DeckQueueList(
                            playbackManager: widget.playbackManager,
                          ),
                  ),
                ],
              ),
            ),
    );
  }

  IconData _repeatIcon(playback_repeat.RepeatMode mode) =>
      mode == playback_repeat.RepeatMode.one
          ? Icons.repeat_one_rounded
          : Icons.repeat_rounded;

  String _repeatTooltip(playback_repeat.RepeatMode mode) {
    switch (mode) {
      case playback_repeat.RepeatMode.none:
        return 'Repeat off';
      case playback_repeat.RepeatMode.all:
        return 'Repeat all';
      case playback_repeat.RepeatMode.one:
        return 'Repeat one';
    }
  }
}

class _AlbumSleeve extends StatelessWidget {
  const _AlbumSleeve({required this.song, required this.size});

  final Song song;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final art = resolveSongArtwork(songId: song.id, albumId: song.albumId);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.48),
            blurRadius: 36,
            offset: const Offset(10, 16),
          ),
        ],
      ),
      child: CachedArtwork(
        key: ValueKey('deck-art-${art.cacheId}'),
        albumId: art.cacheId,
        artworkUrl: art.url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        sizeHint: ArtworkSizeHint.full,
        borderRadius: BorderRadius.circular(8),
        fallback: Container(
          color: colors.surfaceHigh,
          child: Icon(
            LucideIcons.music,
            size: size * 0.3,
            color: colors.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _VinylDisc extends StatelessWidget {
  const _VinylDisc({required this.size, required this.labelColor});

  final double size;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _VinylDiscPainter(labelColor: labelColor),
      ),
    );
  }
}

class _VinylDiscPainter extends CustomPainter {
  const _VinylDiscPainter({required this.labelColor});

  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = const Color(0xFF101114)
        ..style = PaintingStyle.fill,
    );

    final groovePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.055)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (double f = 0.42; f < 0.96; f += 0.06) {
      canvas.drawCircle(center, radius * f, groovePaint);
    }

    canvas.drawCircle(
      center,
      radius * 0.99,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    canvas.drawCircle(center, radius * 0.24, Paint()..color = labelColor);
    canvas.drawCircle(
      center,
      radius * 0.04,
      Paint()..color = const Color(0xFF101114),
    );
  }

  @override
  bool shouldRepaint(covariant _VinylDiscPainter oldDelegate) =>
      oldDelegate.labelColor != labelColor;
}

class _DrawerTab extends StatelessWidget {
  const _DrawerTab({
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
      color: selected
          ? colors.textPrimary.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? colors.textPrimary : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _DeckQueueList extends StatelessWidget {
  const _DeckQueueList({required this.playbackManager});

  final PlaybackManager playbackManager;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final queue = playbackManager.queue;
    final songs = queue.songs;
    final primary = Theme.of(context).colorScheme.primary;

    if (songs.isEmpty) {
      return Center(
        child: Text(
          'Queue is empty',
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
      itemCount: songs.length,
      itemBuilder: (context, index) {
        final item = songs[index];
        final isCurrent = index == queue.currentIndex;
        final art = resolveSongArtwork(songId: item.id, albumId: item.albumId);

        return Material(
          color: isCurrent
              ? colors.textPrimary.withValues(alpha: 0.11)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => playbackManager.skipToQueueItem(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              child: Row(
                children: [
                  CachedArtwork(
                    albumId: art.cacheId,
                    artworkUrl: art.url,
                    width: 36,
                    height: 36,
                    fit: BoxFit.cover,
                    sizeHint: ArtworkSizeHint.thumbnail,
                    borderRadius: BorderRadius.circular(5),
                    fallback: Container(
                      width: 36,
                      height: 36,
                      color: colors.surfaceHigh,
                      child: Icon(
                        Icons.music_note_rounded,
                        size: 16,
                        color: colors.textSecondary,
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
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                isCurrent ? FontWeight.w600 : FontWeight.w500,
                            color: isCurrent ? primary : colors.textPrimary,
                          ),
                        ),
                        Text(
                          item.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    formatDurationMinSec(item.duration),
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.textSecondary,
                      fontFeatures: AppTheme.tabular,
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

class _IdleProgressHairline extends StatelessWidget {
  const _IdleProgressHairline({
    required this.playbackManager,
    required this.color,
    required this.trackColor,
  });

  final PlaybackManager playbackManager;
  final Color color;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Duration>(
      valueListenable: playbackManager.positionNotifier,
      builder: (context, _, __) {
        final totalMs = playbackManager.duration?.inMilliseconds ?? 0;
        final posMs = playbackManager.position.inMilliseconds;
        final fraction = totalMs > 0 ? (posMs / totalMs).clamp(0.0, 1.0) : 0.0;
        return SizedBox(
          height: 2.5,
          child: ColoredBox(
            color: trackColor,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fraction,
              child: ColoredBox(color: color),
            ),
          ),
        );
      },
    );
  }
}
