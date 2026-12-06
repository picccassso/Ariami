import 'dart:async';

import 'package:ariami_core/models/lyrics_models.dart';
import 'package:flutter/material.dart';

import '../../models/song.dart';
import '../../services/lyrics/lyrics_service.dart';
import '../../services/playback_manager.dart';

class PlayerLyricsView extends StatefulWidget {
  final Song song;
  const PlayerLyricsView({super.key, required this.song});

  @override
  State<PlayerLyricsView> createState() => _PlayerLyricsViewState();
}

class _PlayerLyricsViewState extends State<PlayerLyricsView>
    with WidgetsBindingObserver {
  static const _backwardTolerance = Duration(seconds: 1);
  static const _fadeMask = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
    stops: [0.0, 0.08, 0.90, 1.0],
  );

  final _lyricsService = LyricsService();
  final _playbackManager = PlaybackManager();
  final _scrollController = ScrollController();
  final List<GlobalKey> _lineKeys = [];

  SongLyrics? _lyrics;
  bool _isLoading = true, _userIsScrolling = false, _isForeground = true;
  int _activeLineIndex = -1;
  Timer? _resumeTimer, _poller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isForeground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _loadLyrics();
    _playbackManager.addListener(_syncPoller);
    _playbackManager.positionNotifier.addListener(_onPositionChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (_isForeground == foreground) return;
    _isForeground = foreground;
    _syncPoller();
  }

  void _syncPoller() {
    final shouldPoll = _isForeground &&
        (_lyrics?.isSynced ?? false) &&
        _playbackManager.isConnectRemoteActive &&
        _playbackManager.isPlaying;
    if (shouldPoll && !(_poller?.isActive ?? false)) {
      _poller = Timer.periodic(const Duration(milliseconds: 200), (_) => _onPositionChanged());
    } else if (!shouldPoll) {
      _poller?.cancel();
      _poller = null;
    }
  }

  @override
  void didUpdateWidget(covariant PlayerLyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.song.id != widget.song.id) _loadLyrics();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playbackManager.removeListener(_syncPoller);
    _playbackManager.positionNotifier.removeListener(_onPositionChanged);
    _resumeTimer?.cancel();
    _poller?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadLyrics() async {
    _poller?.cancel();
    _poller = null;
    setState(() {
      _isLoading = true;
      _activeLineIndex = -1;
      _lineKeys.clear();
    });
    final songId = widget.song.id;
    final lyrics = await _lyricsService.getLyrics(songId);
    if (!mounted || songId != widget.song.id) return;

    if (lyrics != null && lyrics.isSynced) {
      _lineKeys.addAll(List.generate(lyrics.lines.length, (_) => GlobalKey()));
    }
    setState(() {
      _lyrics = lyrics;
      _isLoading = false;
    });
    _syncPoller();
    _onPositionChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToActiveLine(_activeLineIndex, animate: false);
    });
  }

  void _onPositionChanged() {
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.isSynced || lyrics.lines.isEmpty) return;
    final pos = _playbackManager.position;
    final next = lyrics.activeLineIndexAt(pos);
    final smallBackward = next < _activeLineIndex &&
        lyrics.lines[_activeLineIndex].timestamp - pos < _backwardTolerance;
    if (next != _activeLineIndex && !smallBackward) {
      setState(() => _activeLineIndex = next);
      if (!_userIsScrolling && next >= 0) _scrollToActiveLine(next);
    }
  }

  void _scrollToActiveLine(int index, {bool animate = true}) {
    if (index < 0 || index >= _lineKeys.length) return;
    final ctx = _lineKeys[index].currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: animate ? const Duration(milliseconds: 450) : Duration.zero,
      curve: Curves.easeInOutCubic,
      alignment: 0.35,
    );
  }

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    if (_isLoading) return const Center(child: CircularProgressIndicator());

    final lyrics = _lyrics;
    if (lyrics == null || lyrics.lines.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            'Lyrics not available',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: onSurface.withValues(alpha: 0.4)),
          ),
        ),
      );
    }

    if (lyrics.isPlain) {
      return SingleChildScrollView(
        controller: _scrollController,
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 36),
        physics: const BouncingScrollPhysics(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final line in lyrics.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                line.text.isEmpty ? ' ' : line.text,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: -0.3, height: 1.4, color: onSurface.withValues(alpha: 0.9)),
              ),
            ),
        ]),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is UserScrollNotification) {
          _userIsScrolling = true;
          _resumeTimer?.cancel();
          _resumeTimer = Timer(const Duration(seconds: 4), () {
            if (!mounted) return;
            _userIsScrolling = false;
            if (_activeLineIndex >= 0) _scrollToActiveLine(_activeLineIndex);
          });
        }
        return false;
      },
      child: ShaderMask(
        shaderCallback: _fadeMask.createShader,
        blendMode: BlendMode.dstIn,
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 80),
          physics: const BouncingScrollPhysics(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < lyrics.lines.length; i++) _syncedLine(lyrics.lines[i], i, onSurface),
          ]),
        ),
      ),
    );
  }

  Widget _syncedLine(LyricsLine line, int index, Color onSurface) {
    final active = index == _activeLineIndex;
    final past = index < _activeLineIndex;
    return GestureDetector(
      key: _lineKeys.length > index ? _lineKeys[index] : null,
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _playbackManager.seek(line.timestamp);
        _userIsScrolling = false;
        _resumeTimer?.cancel();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          style: TextStyle(
            fontSize: active ? 26 : 22,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            letterSpacing: -0.4,
            height: 1.35,
            color: active ? onSurface : onSurface.withValues(alpha: past ? 0.45 : 0.28),
            shadows: active ? [Shadow(color: onSurface.withValues(alpha: 0.25), blurRadius: 16)] : null,
          ),
          child: Text(line.text.isEmpty ? '♪' : line.text),
        ),
      ),
    );
  }
}
