import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/song.dart';
import '../../services/color_extraction_service.dart';
import '../../services/playback_manager.dart';
import '../../utils/artwork_url.dart';
import '../../utils/constants.dart';
import '../common/adaptive_marquee_text.dart';
import '../common/cached_artwork.dart';

class ProgressFill extends StatefulWidget {
  const ProgressFill({super.key, required this.fill, this.edge});
  final Color fill;
  final Color? edge;

  static const _beatMs = 1000 ~/ 30;
  static const _jumpMs = 750.0;
  static final _beat = Stopwatch()..start();

  @override
  State<ProgressFill> createState() => _ProgressFillState();
}

class _ProgressFillState extends State<ProgressFill> {
  final _playback = PlaybackManager();
  final _clock = Stopwatch();
  double _anchorMs = 0, _shownMs = 0, _devicePx = 0;
  Timer? _next;

  double get _totalMs => (_playback.duration ?? Duration.zero).inMilliseconds.toDouble();
  int _pixel(double ms) => _totalMs <= 0 ? 0 : (ms / _totalMs * _devicePx).floor();
  double get _estimateMs =>
      math.min(_anchorMs + (_playback.isPlaying ? _clock.elapsedMilliseconds : 0), _totalMs);

  @override
  void initState() {
    super.initState();
    _playback.positionNotifier.addListener(_report);
    _playback.addListener(_report);
    _report();
  }

  @override
  void dispose() {
    _next?.cancel();
    _playback.positionNotifier.removeListener(_report);
    _playback.removeListener(_report);
    super.dispose();
  }

  void _report() {
    _anchorMs = _playback.position.inMilliseconds.toDouble();
    _clock..reset()..start();
    _advance();
  }

  void _advance() {
    _next?.cancel();
    _next = null;
    if (!mounted) return;
    final estimate = _estimateMs;
    final behind = _shownMs - estimate;
    final shown = behind > 0 && behind < ProgressFill._jumpMs ? _shownMs : estimate;
    if (_pixel(shown) != _pixel(_shownMs) || shown < _shownMs) {
      setState(() => _shownMs = shown);
    } else {
      _shownMs = shown;
    }

    if (!_playback.isPlaying || _totalMs <= 0 || _devicePx <= 0) return;
    final due = (_pixel(_shownMs) + 1) * (_totalMs / _devicePx) - estimate;
    final now = ProgressFill._beat.elapsedMilliseconds;
    final at = now + due.clamp(ProgressFill._beatMs.toDouble(), 1000.0);
    final onBeat = (at / ProgressFill._beatMs).ceil() * ProgressFill._beatMs;
    _next = Timer(Duration(milliseconds: onBeat - now), _advance);
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      final devicePx = constraints.maxWidth * dpr;
      if (devicePx != _devicePx) {
        _devicePx = devicePx;
        WidgetsBinding.instance.addPostFrameCallback((_) => _advance());
      }
      final total = _totalMs;
      return RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _FillPainter(
            fraction: total <= 0 ? 0 : (_shownMs / total).clamp(0.0, 1.0),
            fill: widget.fill,
            edge: widget.edge,
          ),
        ),
      );
    });
  }
}

class ProgressFillRow extends StatelessWidget {
  const ProgressFillRow({super.key, required this.songId, required this.child, this.enabled = true});
  final String songId;
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final playback = PlaybackManager();
    return ListenableBuilder(
      listenable: playback,
      child: child,
      builder: (context, child) => Stack(children: [
        Positioned.fill(
          child: enabled && playback.currentSong?.id == songId
              ? ProgressFill(fill: context.colors.fill)
              : const SizedBox.shrink(),
        ),
        child!,
      ]),
    );
  }
}

class CoverProgressBand extends StatelessWidget {
  const CoverProgressBand({super.key, this.height, required this.onTap, required this.builder});
  final double? height;
  final VoidCallback onTap;
  final Widget Function(BuildContext context, PlayerColors colors) builder;

  @override
  Widget build(BuildContext context) {
    final coverColors = ColorExtractionService();
    return ListenableBuilder(
      listenable: coverColors,
      builder: (context, _) {
        final cover = coverColors.currentColors;
        final colors = PlayerColors.fromSeed(cover.primary, ambient: cover.ambientColors);
        return Container(
          height: height,
          decoration: BoxDecoration(color: colors.band, border: Border(top: BorderSide(color: colors.border))),
          child: Stack(
            fit: height != null ? StackFit.expand : StackFit.loose,
            children: [
              Positioned.fill(child: ProgressFill(fill: colors.fill)),
              Material(color: Colors.transparent, child: InkWell(onTap: onTap, child: builder(context, colors))),
            ],
          ),
        );
      },
    );
  }
}

class PlayerSongArtwork extends StatelessWidget {
  const PlayerSongArtwork({
    super.key,
    required this.song,
    this.size,
    this.radius,
    this.sizeHint = ArtworkSizeHint.full,
    this.fallbackIcon = Icons.music_note_rounded,
    this.fallbackIconSize = 24,
    this.fallbackBg,
    this.fallbackIconColor,
  });

  final Song song;
  final double? size, radius;
  final ArtworkSizeHint sizeHint;
  final IconData fallbackIcon;
  final double fallbackIconSize;
  final Color? fallbackBg, fallbackIconColor;

  @override
  Widget build(BuildContext context) {
    final art = resolveSongArtwork(songId: song.id, albumId: song.albumId);
    final br = radius != null ? BorderRadius.circular(radius!) : null;
    return CachedArtwork(
      albumId: art.cacheId,
      artworkUrl: art.url,
      width: size,
      height: size,
      fit: BoxFit.cover,
      borderRadius: br,
      sizeHint: sizeHint,
      fallbackIcon: fallbackIcon,
      fallbackIconSize: fallbackIconSize,
      fallback: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: fallbackBg ?? context.colors.surfaceHigh, borderRadius: br),
        child: Center(
          child: Icon(fallbackIcon, size: fallbackIconSize, color: fallbackIconColor ?? context.colors.textSecondary),
        ),
      ),
    );
  }
}

class SongMarqueePair extends StatelessWidget {
  const SongMarqueePair({
    super.key,
    required this.title,
    required this.artist,
    required this.titleKey,
    required this.artistKey,
    required this.titleStyle,
    required this.artistStyle,
    required this.titleHeight,
    required this.artistHeight,
    this.spacing = 0,
    this.titleVelocity = 30.0,
    this.artistVelocity = 20.0,
    this.onTitleTap,
    this.onArtistTap,
    this.center = false,
  });

  final String title, artist;
  final Key titleKey, artistKey;
  final TextStyle? titleStyle, artistStyle;
  final double titleHeight, artistHeight, spacing, titleVelocity, artistVelocity;
  final VoidCallback? onTitleTap, onArtistTap;
  final bool center;

  @override
  Widget build(BuildContext context) {
    Widget tap(Widget child, VoidCallback? onTap) =>
        onTap == null ? child : GestureDetector(onTap: onTap, behavior: HitTestBehavior.opaque, child: child);
    return Column(
      mainAxisAlignment: center ? MainAxisAlignment.center : MainAxisAlignment.start,
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: center ? MainAxisSize.max : MainAxisSize.min,
      children: [
        tap(AdaptiveMarqueeText(key: titleKey, text: title, style: titleStyle, height: titleHeight, velocity: titleVelocity), onTitleTap),
        if (spacing > 0) SizedBox(height: spacing),
        tap(AdaptiveMarqueeText(key: artistKey, text: artist, style: artistStyle, height: artistHeight, velocity: artistVelocity), onArtistTap),
      ],
    );
  }
}

IconButton playerIconBtn(
  IconData icon,
  VoidCallback? onPressed, {
  Key? key,
  double? size,
  Color? color,
  Color? disabledColor,
  String? tooltip,
  bool compact = false,
  ButtonStyle? style,
}) =>
    IconButton(
      key: key,
      icon: Icon(icon),
      iconSize: size,
      color: color,
      disabledColor: disabledColor,
      onPressed: onPressed,
      tooltip: tooltip,
      visualDensity: compact ? VisualDensity.compact : null,
      style: style,
    );

class _FillPainter extends CustomPainter {
  _FillPainter({required this.fraction, required this.fill, this.edge});
  final double fraction;
  final Color fill;
  final Color? edge;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width * fraction;
    canvas.drawRect(Rect.fromLTWH(0, 0, x, size.height), Paint()..color = fill);
    if (edge != null && x > 0) {
      canvas.drawRect(Rect.fromLTWH(x - 1, 0, 2, size.height), Paint()..color = edge!);
    }
  }

  @override
  bool shouldRepaint(_FillPainter old) => old.fraction != fraction || old.fill != fill || old.edge != edge;
}
