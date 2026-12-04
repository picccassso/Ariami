import 'dart:async';

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../services/api/connection_service.dart';
import 'wrapped_dossier_screen.dart';
import 'wrapped_interactive_slides.dart';
import 'wrapped_palettes.dart';
import 'wrapped_preview_audio.dart';
import 'wrapped_share_cards.dart';
import 'wrapped_share_sheet.dart';

Future<void> openAriamiWrapped({
  required BuildContext context,
  required WrappedYearsSummary yearsSummary,
  WrappedScope initialScope = WrappedScope.year,
  int? initialYear,
}) {
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _MobileWrappedFlowScreen(
        year: initialYear ?? yearsSummary.currentYear,
      ),
    ),
  );
}

class _MobileWrappedFlowScreen extends StatefulWidget {
  const _MobileWrappedFlowScreen({required this.year});

  final int year;

  @override
  State<_MobileWrappedFlowScreen> createState() =>
      _MobileWrappedFlowScreenState();
}

class _MobileWrappedFlowScreenState extends State<_MobileWrappedFlowScreen> {
  bool _loading = true;
  bool _storyMode = true;
  String? _error;
  WrappedReport? _report;

  @override
  void initState() {
    super.initState();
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
      // Current year only + always include Spotify + Ariami combined.
      final report = await client.getWrappedReport(
        scope: WrappedScope.year,
        year: widget.year,
        includeImported: true,
      );
      if (!mounted) return;
      setState(() {
        _report = report;
        _loading = false;
        if (report == null) {
          _error = 'Your server needs an update to support Ariami Wrapped.';
        } else {
          _storyMode = report.isEligible;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Failed to load Wrapped: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_report == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF100816),
        body: Center(
          child: _loading
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: Color(0xFFD6FF3F)),
                    const SizedBox(height: 16),
                    Text(
                      'COMPOSING YOUR ${widget.year} WRAPPED…',
                      style: WrappedType.kicker(const Color(0xFFD6FF3F)),
                    ),
                  ],
                )
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error ?? 'Wrapped unavailable',
                        textAlign: TextAlign.center,
                        style: WrappedType.body(14.5, color: Colors.white70),
                      ),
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

    if (_storyMode && _report!.isEligible) {
      return _MobileWrappedStoryDeck(
        report: _report!,
        onFinish: () => setState(() => _storyMode = false),
        onClose: () => Navigator.of(context).pop(),
      );
    }

    return WrappedDossierView(
      report: _report!,
      loading: _loading,
      onReplayStory: () => setState(() => _storyMode = true),
      onClose: () => Navigator.of(context).pop(),
    );
  }
}

class _MobileSlide {
  const _MobileSlide({
    required this.palette,
    required this.previewSongId,
    required this.previewLabel,
    required this.builder,
    this.waitForInteraction = false,
  });

  final WrappedPalette palette;
  final String? previewSongId;
  final String? previewLabel;
  final bool waitForInteraction;
  final Widget Function(BuildContext context, WrappedPalette palette) builder;
}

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
  State<_MobileWrappedStoryDeck> createState() =>
      _MobileWrappedStoryDeckState();
}

class _MobileWrappedStoryDeckState extends State<_MobileWrappedStoryDeck>
    with SingleTickerProviderStateMixin {
  static const Duration _slideDuration = Duration(seconds: 10);

  late final List<_MobileSlide> _slides;
  late final AnimationController _progress;
  final WrappedPreviewAudio _preview = WrappedPreviewAudio();
  int _index = 0;
  bool _paused = false;
  String? _livePreviewLabel;

  @override
  void initState() {
    super.initState();
    _slides = _buildSlides(widget.report);
    _progress = AnimationController(vsync: this, duration: _slideDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _next();
      });
    _startSlide();
  }

  void _startSlide() {
    final slide = _slides[_index];
    _livePreviewLabel = slide.previewLabel;
    if (slide.waitForInteraction) {
      _progress.value = 0;
      _progress.stop();
    } else if (!_paused) {
      _progress.forward(from: 0);
    }
    if (slide.previewSongId != null) {
      unawaited(_preview.previewTrack(slide.previewSongId));
    }
  }

  void _onInteractionResolved() {
    if (!mounted) return;
    if (!_paused) _progress.forward(from: 0);
  }

  void _previewSpecificTrack(WrappedTrackRef track) {
    if (!track.isPlayable) return;
    setState(() => _livePreviewLabel = '${track.title} — ${track.artist}');
    unawaited(_preview.previewTrack(track.songId));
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
    } else if (!_slides[_index].waitForInteraction || _progress.value > 0) {
      _progress.forward();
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
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: AnimatedBuilder(
                            animation: _progress,
                            builder: (_, __) => LinearProgressIndicator(
                              minHeight: 3,
                              value: i < _index
                                  ? 1
                                  : (i == _index ? _progress.value : 0),
                              backgroundColor: p.ink.withValues(alpha: 0.22),
                              valueColor: AlwaysStoppedAnimation(p.accent),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image.asset(
                        'assets/Ariami_icon.png',
                        width: 17,
                        height: 17,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Ariami Wrapped $yearText',
                      style: WrappedType.heading(12.5, color: p.ink),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: _togglePause,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        _paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                        color: p.ink,
                        size: 20,
                      ),
                    ),
                    ListenableBuilder(
                      listenable: _preview,
                      builder: (_, __) => IconButton(
                        onPressed: () => unawaited(_preview.toggleMute()),
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          _preview.muted
                              ? Icons.volume_off_rounded
                              : Icons.volume_up_rounded,
                          color: p.ink,
                          size: 20,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: widget.onFinish,
                      style: TextButton.styleFrom(
                        foregroundColor: p.ink,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text('Dossier'),
                    ),
                    IconButton(
                      onPressed: widget.onClose,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.close_rounded, color: p.ink),
                    ),
                  ],
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragEnd: (details) {
                      final v = details.primaryVelocity ?? 0;
                      if (v < -200) _next();
                      if (v > 200) _prev();
                    },
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 320),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.035),
                            end: Offset.zero,
                          ).animate(CurvedAnimation(
                            parent: anim,
                            curve: Curves.easeOutCubic,
                          )),
                          child: child,
                        ),
                      ),
                      child: KeyedSubtree(
                        key: ValueKey(_index),
                        child: slide.builder(context, p),
                      ),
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
                              if (!_preview.muted &&
                                  _preview.activeSongId != null)
                                WrappedEqBars(color: p.accent, size: 13)
                              else
                                Icon(Icons.graphic_eq_rounded,
                                    size: 15, color: p.mutedInk),
                              const SizedBox(width: 7),
                              Expanded(
                                child: Text(
                                  _livePreviewLabel!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: WrappedType.body(11.5, color: p.mutedInk),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    Text('${_index + 1}/${_slides.length}',
                        style: WrappedType.body(11, color: p.mutedInk)),
                    IconButton(
                      onPressed: _index == 0 ? null : _prev,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.chevron_left_rounded,
                        color: _index == 0
                            ? p.ink.withValues(alpha: 0.3)
                            : p.ink,
                      ),
                    ),
                    IconButton(
                      onPressed: _next,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        _index + 1 >= _slides.length
                            ? Icons.check_circle_rounded
                            : Icons.chevron_right_rounded,
                        color: p.accent,
                      ),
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
    final fallback = r.obsessions.topSongs.where((s) => s.isPlayable).firstOrNull;
    String? songIdOf(WrappedTrackRef? t) =>
        (t != null && t.isPlayable) ? t.songId : fallback?.songId;
    String? labelOf(WrappedTrackRef? t) {
      final chosen = (t != null && t.isPlayable) ? t : fallback;
      return chosen == null ? null : '${chosen.title} — ${chosen.artist}';
    }

    final slides = <_MobileSlide>[
      _MobileSlide(
        palette: WrappedPalettes.vermilion,
        previewSongId: null,
        previewLabel: null,
        waitForInteraction: true,
        builder: (_, p) => WrappedUnwrapCurtain(
          report: r,
          palette: p,
          onUnwrap: _next,
        ),
      ),
      _MobileSlide(
        palette: WrappedPalettes.cobalt,
        previewSongId: songIdOf(r.pulse.biggestDay?.topTrack),
        previewLabel: labelOf(r.pulse.biggestDay?.topTrack),
        builder: (_, p) => WrappedPulseSlide(report: r, palette: p),
      ),
    ];

    if (r.obsessions.topSongs.length >= 4) {
      slides.add(_MobileSlide(
        palette: WrappedPalettes.magenta,
        previewSongId: songIdOf(r.obsessions.topSongs.first),
        previewLabel: 'Mystery audio clue playing…',
        waitForInteraction: true,
        builder: (_, p) => WrappedSongQuizSlide(
          report: r,
          palette: p,
          onResolved: _onInteractionResolved,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    if (r.obsessions.topSongs.isNotEmpty) {
      slides.add(_MobileSlide(
        palette: WrappedPalettes.ultraviolet,
        previewSongId: songIdOf(r.obsessions.topSongs.first),
        previewLabel: labelOf(r.obsessions.topSongs.first),
        builder: (_, p) => ListenableBuilder(
          listenable: _preview,
          builder: (_, __) => WrappedTopFiveSongsSlide(
            report: r,
            palette: p,
            activeSongId: _preview.activeSongId,
            onPreviewTrack: _previewSpecificTrack,
          ),
        ),
      ));
    }

    if (r.obsessions.topArtists.isNotEmpty) {
      slides.add(_MobileSlide(
        palette: WrappedPalettes.vermilion,
        previewSongId: songIdOf(fallback),
        previewLabel: labelOf(fallback),
        waitForInteraction: true,
        builder: (_, p) => WrappedArtistScratchSlide(
          report: r,
          palette: p,
          onResolved: _onInteractionResolved,
        ),
      ));
    }

    final hasConfessions = r.obsessions.repeatAnthem != null ||
        r.obsessions.lateNightTrack != null ||
        r.pulse.firstTrack != null ||
        r.pulse.biggestDay != null;
    if (hasConfessions) {
      slides.add(_MobileSlide(
        palette: WrappedPalettes.obsidian,
        previewSongId:
            songIdOf(r.obsessions.repeatAnthem ?? r.obsessions.lateNightTrack),
        previewLabel:
            labelOf(r.obsessions.repeatAnthem ?? r.obsessions.lateNightTrack),
        builder: (_, p) => WrappedConfessionsSlide(
          report: r,
          palette: p,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    if (r.genreDna != null) {
      final dna = r.genreDna!;
      slides.add(_MobileSlide(
        palette: WrappedPalettes.ultraviolet,
        previewSongId: songIdOf(dna.families.first.featuredTrack),
        previewLabel: labelOf(dna.families.first.featuredTrack),
        builder: (_, p) => WrappedInteractiveGenreSlide(
          dna: dna,
          palette: p,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    if (r.seasons != null) {
      final peak = r.seasons!.buckets.fold<WrappedSeasonBucket>(
        r.seasons!.buckets.first,
        (best, b) => b.listenedMs > best.listenedMs ? b : best,
      );
      slides.add(_MobileSlide(
        palette: WrappedPalettes.cobalt,
        previewSongId: songIdOf(peak.signatureTrack),
        previewLabel: labelOf(peak.signatureTrack),
        builder: (_, p) => WrappedInteractiveSeasonsSlide(
          seasons: r.seasons!,
          palette: p,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    if (r.circadian != null) {
      final topDp = r.circadian!.windows.fold<WrappedDaypart>(
        r.circadian!.windows.first,
        (best, w) => w.listenedMs > best.listenedMs ? w : best,
      );
      slides.add(_MobileSlide(
        palette: WrappedPalettes.obsidian,
        previewSongId: songIdOf(topDp.signatureTrack),
        previewLabel: labelOf(topDp.signatureTrack),
        builder: (_, p) => WrappedInteractiveCircadianSlide(
          circadian: r.circadian!,
          palette: p,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    if (r.timeMachine != null) {
      slides.add(_MobileSlide(
        palette: WrappedPalettes.emerald,
        previewSongId: songIdOf(fallback),
        previewLabel: labelOf(fallback),
        builder: (_, p) => WrappedInteractiveEraSlide(
          timeMachine: r.timeMachine!,
          palette: p,
        ),
      ));
    }

    final arch = r.archetype;
    slides.add(_MobileSlide(
      palette: WrappedPalettes.byId(arch.paletteId),
      previewSongId: songIdOf(arch.featuredTrack),
      previewLabel: labelOf(arch.featuredTrack),
      waitForInteraction: true,
      builder: (ctx, p) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Your ${r.year ?? DateTime.now().year} Musical Archetype',
                  style: WrappedType.heading(14, color: p.accent)),
              const SizedBox(height: 5),
              Text(arch.title.toUpperCase(),
                  style: WrappedType.poster(52, color: p.ink)),
              const SizedBox(height: 6),
              Text(arch.tagline, style: WrappedType.body(13.5, color: p.mutedInk)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in arch.traits)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.cardSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: p.ink.withValues(alpha: 0.16)),
                      ),
                      child: Text(t,
                          style: WrappedType.heading(11.5, color: p.ink)),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (r.obsessions.topSongs.isNotEmpty)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      wrappedTrackArtwork(
                        r.obsessions.topSongs.first,
                        size: 44,
                        radius: 6,
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('#1 Anthem',
                                style: WrappedType.heading(11, color: p.accent)),
                            Text(
                              r.obsessions.topSongs.first.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WrappedType.heading(14.5, color: p.ink),
                            ),
                            Text(
                              r.obsessions.topSongs.first.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WrappedType.body(11.5, color: p.mutedInk),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    _progress.stop();
                    unawaited(showWrappedShareSheet(
                      context: ctx,
                      report: r,
                      initialKind: WrappedShareCardKind.topPicks,
                    ));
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
            ],
          ),
        ),
      ),
    ));

    return slides;
  }
}
