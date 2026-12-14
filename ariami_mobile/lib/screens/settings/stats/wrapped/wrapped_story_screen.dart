import 'dart:async';

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../services/api/connection_service.dart';
import '../../../../services/playback_manager.dart';
import 'wrapped_dossier_screen.dart';
import 'wrapped_entry_banner.dart';
import 'wrapped_extra_games.dart';
import 'wrapped_interactive_slides.dart';
import 'wrapped_palettes.dart';
import 'wrapped_preview_audio.dart';
import 'wrapped_share_cards.dart';
import 'wrapped_share_sheet.dart';
import 'wrapped_ui.dart';

void _pauseMainPlayback() {
  final playback = PlaybackManager();
  if (playback.isPlaying && !playback.isPlayingHere) {
    unawaited(playback.togglePlayPause());
  }
  unawaited(playback.pauseLocal());
}

Future<void> openAriamiWrapped({
  required BuildContext context,
  WrappedYearsSummary? yearsSummary,
  WrappedScope initialScope = WrappedScope.year,
  int? initialYear,
}) {
  _pauseMainPlayback();
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _MobileWrappedFlowScreen(
        year: initialYear ?? wrappedTargetYear(),
      ),
    ),
  );
}

class _MobileWrappedFlowScreen extends StatefulWidget {
  const _MobileWrappedFlowScreen({required this.year});

  final int year;

  @override
  State<_MobileWrappedFlowScreen> createState() => _MobileWrappedFlowScreenState();
}

class _MobileWrappedFlowScreenState extends State<_MobileWrappedFlowScreen> {
  bool _loading = true;
  bool _storyMode = true;
  String? _error;
  WrappedReport? _report;

  @override
  void initState() {
    super.initState();
    _pauseMainPlayback();
    unawaited(_fetchReport());
  }

  Future<void> _fetchReport() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final client = ConnectionService().apiClient;
    if (client == null || !ConnectionService().isConnected) {
      setState(() {
        _loading = false;
        _error = 'Connect to your Ariami server to open Wrapped.';
      });
      return;
    }
    try {
      final seen = await WrappedSeenState.instance.ensureLoaded(widget.year);
      final report = await client.getWrappedReport(
          scope: WrappedScope.year, year: widget.year, includeImported: true);
      if (!mounted) return;
      setState(() {
        _report = report;
        _loading = false;
        if (report == null) {
          _error = 'Your server needs an update to support Ariami Wrapped.';
        } else {
          _storyMode = report.isEligible && !seen;
        }
      });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = 'Failed to load Wrapped: $e'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    if (report == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF100816),
        body: Center(
          child: _loading
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: Color(0xFFD6FF3F)),
                    const SizedBox(height: 16),
                    Text('COMPOSING YOUR ${widget.year} WRAPPED…',
                        style: WrappedType.kicker(const Color(0xFFD6FF3F))),
                  ],
                )
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error ?? 'Wrapped unavailable',
                          textAlign: TextAlign.center,
                          style: WrappedType.body(14.5, color: Colors.white70)),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Back'),
                      ),
                    ],
                  ),
                ),
        ),
      );
    }

    if (_storyMode && report.isEligible) {
      return _MobileWrappedStoryDeck(
        report: report,
        onFinish: () => setState(() => _storyMode = false),
        onClose: () => Navigator.of(context).pop(),
      );
    }
    return WrappedDossierView(
      report: report,
      loading: _loading,
      onReplayStory: () => setState(() => _storyMode = true),
      onClose: () => Navigator.of(context).pop(),
    );
  }
}

typedef _MobileSlide = ({
  WrappedPalette palette,
  String? previewSongId,
  String? previewLabel,
  bool silenceAudio,
  bool forcePreviewChange,
  bool hideTrackTitle,
  bool waitForInteraction,
  Widget Function(BuildContext, WrappedPalette) builder,
});

class _MobileWrappedStoryDeck extends StatefulWidget {
  const _MobileWrappedStoryDeck({
    required this.report,
    required this.onFinish,
    required this.onClose,
  });

  final WrappedReport report;
  final VoidCallback onFinish;
  final VoidCallback onClose;

  @override
  State<_MobileWrappedStoryDeck> createState() => _MobileWrappedStoryDeckState();
}

class _MobileWrappedStoryDeckState extends State<_MobileWrappedStoryDeck>
    with SingleTickerProviderStateMixin {
  late final List<_MobileSlide> _slides;
  late final WrappedSoundtrackDj _dj;
  late final AnimationController _progress;
  final _preview = WrappedPreviewAudio();
  int _index = 0;
  bool _paused = false;
  bool _slideResolved = false;
  String? _livePreviewLabel;
  String? _actualPreviewLabel;
  WrappedTrackRef? _defaultTrack;

  @override
  void initState() {
    super.initState();
    _dj = WrappedSoundtrackDj(widget.report);
    _slides = _buildSlides(widget.report);
    _progress = AnimationController(vsync: this, duration: const Duration(seconds: 10))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) _next();
      });
    _startSlide();
  }

  void _startSlide() {
    final slide = _slides[_index];
    _slideResolved = false;
    _progress
      ..stop()
      ..value = 0;
    if (!slide.waitForInteraction && !_paused) {
      _progress.forward(from: 0);
    }
    if (slide.silenceAudio) {
      _livePreviewLabel = null;
      _actualPreviewLabel = null;
      unawaited(_preview.previewTrack(null));
      return;
    }
    final shouldSwitch = (slide.forcePreviewChange &&
            slide.previewSongId != null &&
            slide.previewSongId != _preview.activeSongId) ||
        (_preview.activeSongId == null &&
            (slide.previewSongId != null || _defaultTrack != null));
    if (shouldSwitch) {
      final songId = slide.previewSongId ?? _defaultTrack?.songId;
      final realLabel = slide.previewLabel ??
          (_defaultTrack == null
              ? null
              : '${_defaultTrack!.title} — ${_defaultTrack!.artist}');
      _actualPreviewLabel = realLabel;
      _livePreviewLabel =
          slide.hideTrackTitle ? 'Mystery audio clue playing…' : realLabel;
      unawaited(_preview.previewTrack(songId, autoplay: !_paused));
    } else {
      _livePreviewLabel = slide.hideTrackTitle
          ? 'Mystery audio clue playing…'
          : _actualPreviewLabel;
    }
  }

  void _onInteractionResolved() {
    _slideResolved = true;
    if (mounted && !_paused) _progress.forward(from: 0);
  }

  void _previewSpecificTrack(WrappedTrackRef track) {
    if (!track.isPlayable) return;
    final label = '${track.title} — ${track.artist}';
    setState(() {
      _actualPreviewLabel = label;
      _livePreviewLabel = label;
    });
    unawaited(_preview.previewTrack(track.songId, autoplay: true));
  }

  void _shuffleVibe() {
    HapticFeedback.selectionClick();
    final next = _dj.nextAny();
    if (next != null) _previewSpecificTrack(next);
  }

  void _next() {
    HapticFeedback.selectionClick();
    if (_index + 1 >= _slides.length) {
      widget.onFinish();
      return;
    }
    setState(() => _index++);
    _startSlide();
  }

  void _prev() {
    HapticFeedback.selectionClick();
    if (_index == 0) {
      _startSlide();
      return;
    }
    setState(() => _index--);
    _startSlide();
  }

  void _togglePause() {
    HapticFeedback.selectionClick();
    setState(() => _paused = !_paused);
    if (_paused) {
      _progress.stop();
      unawaited(_preview.setPaused(true));
    } else {
      if (!_slides[_index].waitForInteraction || _slideResolved || _progress.value > 0) {
        _progress.forward();
      }
      unawaited(_preview.setPaused(false));
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    _preview.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slide = _slides[_index];
    final p = slide.palette;
    final yearText = '${widget.report.year ?? DateTime.now().year}';

    return Scaffold(
      backgroundColor: Colors.black,
      body: WrappedStageBackdrop(
        palette: p,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    for (var i = 0; i < _slides.length; i++) ...[
                      if (i > 0) const SizedBox(width: 3.5),
                      Expanded(
                        child: AnimatedBuilder(
                          animation: _progress,
                          builder: (_, __) => wrappedProgressBar(
                            i < _index ? 1 : (i == _index ? _progress.value : 0),
                            fill: p.accent,
                            track: p.ink.withValues(alpha: 0.22),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    wrappedAppIcon(size: 17),
                    const SizedBox(width: 6),
                    Text('Ariami Wrapped $yearText', style: WrappedType.heading(12.5, color: p.ink)),
                    const Spacer(),
                    wrappedIconBtn(_paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        _togglePause, color: p.ink, size: 20),
                    ListenableBuilder(
                      listenable: _preview,
                      builder: (_, __) => wrappedIconBtn(
                        _preview.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                        () => unawaited(_preview.toggleMute()),
                        color: p.ink,
                        size: 20,
                      ),
                    ),
                    TextButton(
                      onPressed: widget.onFinish,
                      style: TextButton.styleFrom(
                          foregroundColor: p.ink, padding: const EdgeInsets.symmetric(horizontal: 8)),
                      child: const Text('Dossier'),
                    ),
                    wrappedIconBtn(Icons.close_rounded, widget.onClose, color: p.ink),
                  ],
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragEnd: (d) {
                      final v = d.primaryVelocity ?? 0;
                      if (v < -200) _next();
                      if (v > 200) _prev();
                    },
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 320),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween(begin: const Offset(0, 0.035), end: Offset.zero)
                              .animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
                          child: child,
                        ),
                      ),
                      child: KeyedSubtree(key: ValueKey(_index), child: slide.builder(context, p)),
                    ),
                  ),
                ),
                Row(
                  children: [
                    if (_livePreviewLabel != null)
                      Expanded(
                        child: ListenableBuilder(
                          listenable: _preview,
                          builder: (_, __) => Row(
                            children: [
                              if (_preview.isPlaying)
                                WrappedEqBars(color: p.accent, size: 13)
                              else
                                Icon(Icons.graphic_eq_rounded, size: 15, color: p.mutedInk),
                              const SizedBox(width: 7),
                              Expanded(
                                child: wrappedEllipsis(
                                    _livePreviewLabel!, WrappedType.body(11.5, color: p.mutedInk)),
                              ),
                              if (_dj.allPlayable.length > 1)
                                wrappedIconBtn(Icons.skip_next_rounded, _shuffleVibe,
                                    color: p.mutedInk, size: 18),
                            ],
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    Text('${_index + 1}/${_slides.length}', style: WrappedType.body(11, color: p.mutedInk)),
                    wrappedIconBtn(Icons.chevron_left_rounded, _index == 0 ? null : _prev,
                        color: _index == 0 ? p.ink.withValues(alpha: 0.3) : p.ink),
                    wrappedIconBtn(
                      _index + 1 >= _slides.length ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
                      _next,
                      color: p.accent,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<_MobileSlide> _buildSlides(WrappedReport r) {
    final songs = r.obsessions.topSongs;
    WrappedTrackRef? songAt(int i) => i < songs.length ? songs[i] : null;
    _MobileSlide slide(
      WrappedPalette palette,
      Widget Function(BuildContext, WrappedPalette) builder, {
      WrappedTrackRef? track,
      bool silence = false,
      bool forceChange = false,
      bool hideTitle = false,
      bool wait = false,
    }) =>
        (
          palette: palette,
          previewSongId: track?.songId,
          previewLabel: track == null ? null : '${track.title} — ${track.artist}',
          silenceAudio: silence,
          forcePreviewChange: forceChange,
          hideTrackTitle: hideTitle,
          waitForInteraction: wait,
          builder: builder,
        );

    final openingTrack =
        _dj.pick(preferred: [r.pulse.biggestDay?.topTrack, songAt(2), songs.firstOrNull]);
    _defaultTrack = openingTrack;
    final quizTrack = songs.isNotEmpty ? _dj.pick(preferred: [songs.first], allowReuse: true) : null;

    final hasConfessions = r.obsessions.repeatAnthem != null ||
        r.obsessions.lateNightTrack != null ||
        r.pulse.firstTrack != null ||
        r.pulse.biggestDay != null;

    return [
      slide(
        WrappedPalettes.vermilion,
        (_, p) => WrappedUnwrapCurtain(report: r, palette: p, onUnwrap: _next),
        silence: true,
        wait: true,
      ),
      slide(
        WrappedPalettes.cobalt,
        (_, p) => WrappedPulseSlide(report: r, palette: p),
        track: openingTrack,
      ),
      if (songs.length >= 4)
        slide(
          WrappedPalettes.magenta,
          (_, p) => WrappedSongQuizSlide(
              report: r, palette: p, onResolved: _onInteractionResolved, onPreviewTrack: _previewSpecificTrack),
          track: quizTrack,
          forceChange: true,
          hideTitle: true,
          wait: true,
        ),
      if (songs.isNotEmpty)
        slide(
          WrappedPalettes.ultraviolet,
          (_, p) => ListenableBuilder(
            listenable: _preview,
            builder: (_, __) => WrappedTopFiveSongsSlide(
                report: r, palette: p, activeSongId: _preview.activeSongId, onPreviewTrack: _previewSpecificTrack),
          ),
        ),
      if (r.obsessions.topArtists.isNotEmpty)
        slide(
          WrappedPalettes.vermilion,
          (_, p) => WrappedArtistScratchSlide(report: r, palette: p, onResolved: _onInteractionResolved),
          wait: true,
        ),
      if (songs.length >= 4)
        slide(
          WrappedPalettes.emerald,
          (_, p) => WrappedShowdownSlide(
              report: r, palette: p, onPreviewTrack: _previewSpecificTrack, onResolved: _onInteractionResolved),
          wait: true,
        ),
      if (hasConfessions)
        slide(
          WrappedPalettes.obsidian,
          (_, p) => WrappedConfessionsSlide(report: r, palette: p, onPreviewTrack: _previewSpecificTrack),
        ),
      if (songs.length >= 3)
        slide(
          WrappedPalettes.magenta,
          (_, p) => WrappedSpinWheelSlide(report: r, palette: p, onPreviewTrack: _previewSpecificTrack),
          wait: true,
        ),
      if (r.genreDna != null)
        slide(
          WrappedPalettes.ultraviolet,
          (_, p) => WrappedInteractiveGenreSlide(dna: r.genreDna!, palette: p, onPreviewTrack: _previewSpecificTrack),
        ),
      if (r.seasons != null)
        slide(
          WrappedPalettes.cobalt,
          (_, p) => WrappedInteractiveSeasonsSlide(seasons: r.seasons!, palette: p, onPreviewTrack: _previewSpecificTrack),
        ),
      if (r.circadian != null)
        slide(
          WrappedPalettes.obsidian,
          (_, p) => WrappedInteractiveCircadianSlide(circadian: r.circadian!, palette: p, onPreviewTrack: _previewSpecificTrack),
        ),
      if (r.timeMachine != null)
        slide(
          WrappedPalettes.emerald,
          (_, p) => WrappedInteractiveEraSlide(timeMachine: r.timeMachine!, palette: p),
        ),
      slide(WrappedPalettes.vermilion, (_, p) => WrappedReportCardSlide(report: r, palette: p)),
      slide(
        WrappedPalettes.byId(r.archetype.paletteId),
        (ctx, p) => _buildFinaleSlide(ctx, r, p),
        wait: true,
      ),
    ];
  }

  Widget _buildFinaleSlide(BuildContext ctx, WrappedReport r, WrappedPalette p) =>
      wrappedSlide(wrappedCol([
        wrappedArchetypeHeader(
          r.archetype,
          p,
          kicker: Text('Your ${r.year ?? DateTime.now().year} Musical Archetype',
              style: WrappedType.heading(14, color: p.accent)),
          titleSize: 52,
          titleGap: 5,
        ),
        const SizedBox(height: 14),
      if (r.obsessions.topSongs.isNotEmpty)
        wrappedBox(
          color: p.cardSurface,
          padding: const EdgeInsets.all(10),
          child: wrappedTrackRow(
            r.obsessions.topSongs.first,
            titleColor: p.ink,
            subtitleColor: p.mutedInk,
            artSize: 44,
            artRadius: 6,
            titleSize: 14.5,
            gap: 11,
            tag: '#1 Anthem',
            tagColor: p.accent,
          ),
        ),
      const SizedBox(height: 18),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: () {
            _progress.stop();
            unawaited(showWrappedShareSheet(
                context: ctx, report: r, initialKind: WrappedShareCardKind.topPicks));
          },
          style: FilledButton.styleFrom(
            backgroundColor: p.accent,
            foregroundColor: p.onAccent,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          icon: const Icon(LucideIcons.share2, size: 16),
          label: const Text('Share Wrapped Posters'),
        ),
      ),
      const SizedBox(height: 9),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton(
          onPressed: widget.onFinish,
          style: OutlinedButton.styleFrom(
            foregroundColor: p.ink,
            side: BorderSide(color: p.ink.withValues(alpha: 0.4)),
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          child: const Text('Explore Full Dossier'),
        ),
      ),
    ]));
}
