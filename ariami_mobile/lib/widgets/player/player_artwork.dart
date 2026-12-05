import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/playback_queue.dart';
import '../../models/repeat_mode.dart' as playback_repeat;
import '../../models/song.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../utils/shared_preferences_cache.dart';
import 'player_artwork_indices.dart';
import 'progress_fill.dart';

const _kPageTurnDuration = Duration(milliseconds: 450);
const _kAutoAdvanceDuration = Duration(milliseconds: 700);
const _kEdgeGuard = 28.0;

class _IntentionalPageScrollPhysics extends PageScrollPhysics {
  const _IntentionalPageScrollPhysics({super.parent});
  @override double get dragStartDistanceMotionThreshold => 18.0;
  @override double get minFlingDistance => 28.0;
  @override double get minFlingVelocity => 1000.0;
  @override
  _IntentionalPageScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _IntentionalPageScrollPhysics(parent: buildParent(ancestor));
}

class PlayerArtworkController {
  _PlayerArtworkState? _state;
  void _attach(_PlayerArtworkState state) => _state = state;
  void _detach(_PlayerArtworkState state) { if (_state == state) _state = null; }
  Future<bool> animateToIndex(int index) async => _state?.animateToIndex(index) ?? false;
}

class PlayerArtwork extends StatefulWidget {
  static const String volumeHintSeenKey = 'player_artwork_volume_hint_seen';

  final PlaybackQueue queue;
  final int currentIndex;
  final playback_repeat.RepeatMode repeatMode;
  final ValueChanged<int> onPageChanged;
  final PlayerArtworkController? controller;
  final String? volumeOutputId;
  final double volume;
  final String volumeLabel;
  final ValueChanged<double>? onVolumeChanged;
  final VoidCallback? onVolumeChangeEnd;

  const PlayerArtwork({
    super.key,
    required this.queue,
    required this.currentIndex,
    this.repeatMode = playback_repeat.RepeatMode.none,
    required this.onPageChanged,
    this.controller,
    this.volumeOutputId,
    this.volume = 1,
    this.volumeLabel = 'Cast volume',
    this.onVolumeChanged,
    this.onVolumeChangeEnd,
  });

  @override
  State<PlayerArtwork> createState() => _PlayerArtworkState();
}

class _PlayerArtworkState extends State<PlayerArtwork> {
  late PageController _pageController;
  late int _visualIndex;
  late bool _wrapEnabled;
  late List<String> _songIds;

  Timer? _hintTimer, _hudTimer;
  bool _showVolumeHint = false, _showVolumeHud = false;
  double _volumeHudValue = 0.0;
  String? _volumeDragOutputId;
  bool _allowHorizontalPaging = true, _disableHeroThisFrame = false;
  int _playbackSyncGen = 0, _buttonAnimateGen = 0;

  bool get _canControlVolume => widget.volumeOutputId != null && widget.onVolumeChanged != null;
  bool get _wrapForWidget =>
      playerArtworkWrapEnabled(repeatMode: widget.repeatMode, queueLength: widget.queue.length);

  bool _isHintSeen() {
    try { return sharedPrefs.getBool(PlayerArtwork.volumeHintSeenKey) ?? false; } catch (_) { return false; }
  }

  void _markHintSeen() {
    try { unawaited(sharedPrefs.setBool(PlayerArtwork.volumeHintSeenKey, true)); } catch (_) {}
  }

  int _toPage(int i) => playerArtworkQueueIndexToPageIndex(
        queueIndex: i, wrapEnabled: _wrapEnabled, queueLength: widget.queue.length);
  int _toQueue(int i) => playerArtworkPageIndexToQueueIndex(
        pageIndex: i, wrapEnabled: _wrapEnabled, queueLength: widget.queue.length);

  @override
  void initState() {
    super.initState();
    _wrapEnabled = _wrapForWidget;
    _visualIndex = _toPage(widget.currentIndex);
    _pageController = PageController(initialPage: _visualIndex, viewportFraction: 0.9);
    _songIds = [for (final s in widget.queue.songs) s.id];
    widget.controller?._attach(this);
    if (_canControlVolume && !_isHintSeen()) _showHint();
  }

  @override
  void didUpdateWidget(covariant PlayerArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.volumeOutputId != widget.volumeOutputId ||
        (oldWidget.onVolumeChanged == null) != (widget.onVolumeChanged == null)) {
      _hintTimer?.cancel();
      _hudTimer?.cancel();
      _volumeDragOutputId = null;
      _showVolumeHint = false;
      _showVolumeHud = false;
      if (_canControlVolume && !_isHintSeen()) _showHint();
    } else if (_volumeDragOutputId == null) {
      _volumeHudValue = widget.volume;
    }

    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }

    final wrapEnabled = _wrapForWidget;
    final wrapChanged = wrapEnabled != _wrapEnabled;
    _wrapEnabled = wrapEnabled;

    final newIds = [for (final s in widget.queue.songs) s.id];
    final orderChanged = !listEquals(newIds, _songIds);
    _songIds = newIds;

    if (orderChanged || wrapChanged) {
      _disableHeroThisFrame = true;
      final target = _toPage(widget.currentIndex);
      _visualIndex = target;
      if (_pageController.hasClients) {
        final pos = _pageController.position;
        if (pos.viewportDimension > 0) {
          pos.correctPixels(target * pos.viewportDimension * _pageController.viewportFraction);
        }
      } else {
        final old = _pageController;
        _pageController = PageController(initialPage: target, viewportFraction: 0.9);
        old.dispose();
      }
      return;
    }

    if (widget.currentIndex != oldWidget.currentIndex) _scheduleSyncPage();
  }

  void _scheduleSyncPage() {
    final gen = ++_playbackSyncGen;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || gen != _playbackSyncGen || !_pageController.hasClients ||
          _pageController.position.isScrollingNotifier.value || widget.queue.isEmpty) {
        return;
      }
      final target = _toPage(widget.currentIndex);
      final current = _pageController.page?.round() ?? _visualIndex;
      if (current == target) return;

      if (playerArtworkIsSentinelPageIndex(
          pageIndex: current, wrapEnabled: _wrapEnabled, queueLength: widget.queue.length)) {
        _pageController.jumpToPage(target);
        _visualIndex = target;
      } else {
        _pageController.animateToPage(target, duration: _kAutoAdvanceDuration, curve: Curves.easeInOut);
      }
    });
  }

  @override
  void dispose() {
    _playbackSyncGen++;
    widget.controller?._detach(this);
    _pageController.dispose();
    _hintTimer?.cancel();
    _hudTimer?.cancel();
    if (_volumeDragOutputId != null) widget.onVolumeChangeEnd?.call();
    super.dispose();
  }

  Future<bool> animateToIndex(int index) async {
    if (!mounted || !_pageController.hasClients || index < 0 || index >= widget.queue.length) {
      return false;
    }
    final current = _pageController.page?.round() ?? _visualIndex;
    final target = playerArtworkAnimateTargetPageIndex(
      fromQueueIndex: _toQueue(current),
      toQueueIndex: index,
      wrapEnabled: _wrapEnabled,
      queueLength: widget.queue.length,
    );
    if (current == target) return false;

    final gen = ++_buttonAnimateGen;
    if (_pageController.position.isScrollingNotifier.value) {
      _pageController.jumpToPage(target);
      _visualIndex = target;
      return true;
    }
    await _pageController.animateToPage(target, duration: _kPageTurnDuration, curve: Curves.easeInOut);
    if (mounted && gen == _buttonAnimateGen) _visualIndex = target;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (_disableHeroThisFrame) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _disableHeroThisFrame = false);
      });
    }

    void resetGuard(_) { if (!_allowHorizontalPaging) setState(() => _allowHorizontalPaging = true); }
    return Listener(
      onPointerDown: (e) {
        final w = MediaQuery.sizeOf(context).width;
        final inside = e.position.dx >= _kEdgeGuard && e.position.dx <= w - _kEdgeGuard;
        if (_allowHorizontalPaging != inside) setState(() => _allowHorizontalPaging = inside);
      },
      onPointerUp: resetGuard,
      onPointerCancel: resetGuard,
      child: GestureDetector(
        onVerticalDragStart: _canControlVolume ? _onVolumeDragStart : null,
        onVerticalDragUpdate: _canControlVolume ? _onVolumeDragUpdate : null,
        onVerticalDragEnd: _canControlVolume ? (_) => _finishVolumeDrag() : null,
        onVerticalDragCancel: _canControlVolume ? _finishVolumeDrag : null,
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n is ScrollEndNotification) {
              final qIdx = _toQueue(_visualIndex);
              if (qIdx != widget.currentIndex) widget.onPageChanged(qIdx);
            }
            return false;
          },
          child: PageView.builder(
            controller: _pageController,
            physics: _allowHorizontalPaging
                ? const _IntentionalPageScrollPhysics()
                : const NeverScrollableScrollPhysics(),
            onPageChanged: (index) => _visualIndex = index,
            itemCount: playerArtworkPageCount(wrapEnabled: _wrapEnabled, queueLength: widget.queue.length),
            itemBuilder: (context, index) {
              final qIdx = _toQueue(index);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: _buildArtworkContainer(context, widget.queue.songs[qIdx], qIdx),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildArtworkContainer(BuildContext context, Song song, int queueIndex) {
    final isCurrent = queueIndex == widget.currentIndex;
    final maxExtent = isExpandedWidth(context) ? 480.0 : 350.0;
    final primary = Theme.of(context).colorScheme.primary;
    final radius = BorderRadius.circular(AppTheme.coverRadius);

    return Center(
      child: HeroMode(
        enabled: !_disableHeroThisFrame,
        child: Hero(
          tag: isCurrent ? 'album_art_${song.id}' : 'album_art_${song.id}_$queueIndex',
          child: Container(
            constraints: BoxConstraints(maxWidth: maxExtent, maxHeight: maxExtent),
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 20, offset: const Offset(0, 10))],
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: AspectRatio(
                aspectRatio: 1,
                child: Stack(fit: StackFit.expand, children: [
                  PlayerSongArtwork(
                    song: song,
                    size: 350,
                    fallbackIcon: Icons.music_note,
                    fallbackIconSize: 120,
                    fallbackBg: primary.withValues(alpha: 0.2),
                    fallbackIconColor: primary.withValues(alpha: 0.5),
                  ),
                  if (isCurrent)
                    IgnorePointer(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        child: _buildOverlay(context),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showHint() {
    _hintTimer?.cancel();
    _hudTimer?.cancel();
    if (!mounted) return;
    _markHintSeen();
    setState(() { _showVolumeHint = true; _showVolumeHud = false; });
    _hintTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _showVolumeHint = false);
    });
  }

  void _onVolumeDragStart(DragStartDetails _) {
    if (!_canControlVolume) return;
    _markHintSeen();
    _hintTimer?.cancel();
    _hudTimer?.cancel();
    _volumeDragOutputId = widget.volumeOutputId;
    setState(() { _showVolumeHint = false; _showVolumeHud = true; _volumeHudValue = widget.volume; });
  }

  void _onVolumeDragUpdate(DragUpdateDetails details) {
    if (_volumeDragOutputId == null || _volumeDragOutputId != widget.volumeOutputId) return;
    final next = (_volumeHudValue - details.delta.dy / 280).clamp(0.0, 1.0).toDouble();
    setState(() => _volumeHudValue = next);
    widget.onVolumeChanged?.call(next);
  }

  void _finishVolumeDrag() {
    if (_volumeDragOutputId == null) return;
    _volumeDragOutputId = null;
    widget.onVolumeChangeEnd?.call();
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _showVolumeHud = false);
    });
  }

  Widget? _buildOverlay(BuildContext context) {
    Widget pill(IconData icon, String text) => Container(
          margin: const EdgeInsets.symmetric(horizontal: 18),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.58),
            borderRadius: BorderRadius.circular(AppTheme.coverRadius),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 18, color: Colors.white.withValues(alpha: 0.92)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Colors.white.withValues(alpha: 0.96), fontWeight: FontWeight.w600),
              ),
            ),
          ]),
        );

    if (_showVolumeHud) {
      return Align(
        key: const ValueKey('cast-volume-hud'),
        child: pill(
          _volumeHudValue == 0 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          '${widget.volumeLabel} ${(_volumeHudValue * 100).round()}%',
        ),
      );
    }
    if (_showVolumeHint) {
      return Align(
        key: const ValueKey('cast-volume-hint'),
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.only(top: 18),
          child: pill(Icons.swipe_vertical_rounded, 'Slide up and down the cover art to control volume'),
        ),
      );
    }
    return null;
  }
}
