import 'dart:async';

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../services/audio_controller.dart';
import '../../../../services/connection_controller.dart';
import '../../../../services/library_controller.dart';
import '../../../../services/player_api_client.dart';
import '../../../../services/player_host.dart';
import '../../../../services/theme_controller.dart';
import '../../../artwork.dart';
import 'wrapped_dossier_view.dart';
import 'wrapped_extra_games.dart';
import 'wrapped_interactive_slides.dart';
import 'wrapped_palettes.dart';
import 'wrapped_preview_audio.dart';
import 'wrapped_share_cards.dart';
import 'wrapped_share_dialog.dart';

Future<void> showAriamiWrapped({
  required BuildContext context,
  WrappedYearsSummary? yearsSummary,
  WrappedScope initialScope = WrappedScope.year,
  int? initialYear,
}) {
  final audio = context.read<AudioController>();
  final connection = context.read<ConnectionController>();
  final library = context.read<LibraryController>();
  final theme = context.read<ThemeController>();
  final host = maybeReadHost(context);

  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => MultiProvider(
        providers: [
          if (host != null) ...[
            Provider<PlayerHost>.value(value: host),
            Provider<PlayerHost?>.value(value: host),
          ],
          ChangeNotifierProvider<AudioController>.value(value: audio),
          ChangeNotifierProvider<ConnectionController>.value(value: connection),
          ChangeNotifierProvider<LibraryController>.value(value: library),
          ChangeNotifierProvider<ThemeController>.value(value: theme),
        ],
        child: Consumer<ThemeController>(
          builder: (context, themeController, child) {
            final data = themeController
                .resolveTheme(MediaQuery.platformBrightnessOf(context));
            return AnimatedTheme(data: data, child: child!);
          },
          child: _WrappedFlowScreen(
            year: initialYear ?? yearsSummary?.currentYear ?? DateTime.now().year,
          ),
        ),
      ),
      transitionsBuilder: (_, anim, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      ),
    ),
  );
}

class _WrappedFlowScreen extends StatefulWidget {
  const _WrappedFlowScreen({required this.year});

  final int year;

  @override
  State<_WrappedFlowScreen> createState() => _WrappedFlowScreenState();
}

class _WrappedFlowScreenState extends State<_WrappedFlowScreen> {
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
    final client = context.read<ConnectionController>().client;
    if (client == null) {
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
    final client = context.watch<ConnectionController>().client;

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
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error ?? 'Wrapped unavailable',
                      style: WrappedType.body(15, color: Colors.white70),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Back'),
                    ),
                  ],
                ),
        ),
      );
    }

    if (_storyMode && _report!.isEligible) {
      return _WrappedStoryDeck(
        report: _report!,
        client: client,
        onFinish: () => setState(() => _storyMode = false),
        onClose: () => Navigator.of(context).pop(),
      );
    }

    return WrappedDossierView(
      report: _report!,
      client: client,
      loading: _loading,
      onReplayStory: () => setState(() => _storyMode = true),
      onClose: () => Navigator.of(context).pop(),
    );
  }
}

class _StorySlide {
  const _StorySlide({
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

class _WrappedStoryDeck extends StatefulWidget {
  const _WrappedStoryDeck({
    required this.report,
    required this.client,
    required this.onFinish,
    required this.onClose,
  });

  final WrappedReport report;
  final PlayerApiClient? client;
  final VoidCallback onFinish;
  final VoidCallback onClose;

  @override
  State<_WrappedStoryDeck> createState() => _WrappedStoryDeckState();
}

class _WrappedStoryDeckState extends State<_WrappedStoryDeck>
    with SingleTickerProviderStateMixin {
  static const Duration _slideDuration = Duration(seconds: 10);

  late final List<_StorySlide> _slides;
  late final WrappedSoundtrackDj _dj;
  late final AnimationController _progress;
  late final WrappedPreviewAudio _preview;
  final FocusNode _focusNode = FocusNode();
  int _index = 0;
  bool _paused = false;
  String? _livePreviewLabel;

  @override
  void initState() {
    super.initState();
    _dj = WrappedSoundtrackDj(widget.report);
    _preview = WrappedPreviewAudio(
      client: widget.client,
      mainAudio: context.read<AudioController>(),
    );
    _slides = _buildSlides(widget.report);
    _progress = AnimationController(vsync: this, duration: _slideDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _next();
      });
    _startCurrentSlide();
  }

  void _startCurrentSlide() {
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
    if (!_paused) {
      _progress.forward(from: 0);
    }
  }

  void _previewSpecificTrack(WrappedTrackRef track) {
    if (!track.isPlayable) return;
    setState(() => _livePreviewLabel = '${track.title} — ${track.artist}');
    unawaited(_preview.previewTrack(track.songId));
  }

  void _shuffleVibe() {
    final next = _dj.nextAny();
    if (next != null) _previewSpecificTrack(next);
  }

  void _next() {
    if (_index + 1 >= _slides.length) {
      widget.onFinish();
      return;
    }
    setState(() => _index++);
    _startCurrentSlide();
  }

  void _prev() {
    if (_index == 0) {
      _startCurrentSlide();
      return;
    }
    setState(() => _index--);
    _startCurrentSlide();
  }

  void _togglePause() {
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
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slide = _slides[_index];
    final palette = slide.palette;
    final yearText = '${widget.report.year ?? DateTime.now().year}';

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (event) {
        if (event is! KeyDownEvent) return;
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) _next();
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) _prev();
        if (event.logicalKey == LogicalKeyboardKey.space) {
          if (_index == 0) {
            _next();
          } else {
            _togglePause();
          }
        }
        if (event.logicalKey == LogicalKeyboardKey.escape) widget.onFinish();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: WrappedStageBackdrop(
          palette: palette,
          child: SafeArea(
            child: Column(
              children: [
                if (maybeReadHost(context)?.hasMacWindowChrome ?? false)
                  maybeReadHost(context)
                          ?.windowDragAreaBuilder
                          ?.call(const SizedBox(
                              height: 28, width: double.infinity)) ??
                      const SizedBox(height: 28, width: double.infinity),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                        child: Column(
                          children: [
                            // Progress bars
                            Row(
                              children: [
                                for (var i = 0; i < _slides.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 4),
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(99),
                                      child: AnimatedBuilder(
                                        animation: _progress,
                                        builder: (_, __) =>
                                            LinearProgressIndicator(
                                          minHeight: 3.5,
                                          value: i < _index
                                              ? 1
                                              : (i == _index
                                                  ? _progress.value
                                                  : 0),
                                          backgroundColor: palette.ink
                                              .withValues(alpha: 0.22),
                                          valueColor: AlwaysStoppedAnimation(
                                            palette.accent,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 10),
                            // Top bar
                            Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: Image.asset(
                                    'assets/Ariami_icon.png',
                                    width: 18,
                                    height: 18,
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  'Ariami Wrapped $yearText',
                                  style: WrappedType.heading(
                                    13,
                                    color: palette.ink,
                                  ),
                                ),
                                const Spacer(),
                                IconButton(
                                  onPressed: _togglePause,
                                  tooltip: _paused ? 'Resume' : 'Pause',
                                  icon: Icon(
                                    _paused
                                        ? Icons.play_arrow_rounded
                                        : Icons.pause_rounded,
                                    color: palette.ink,
                                    size: 20,
                                  ),
                                ),
                                ListenableBuilder(
                                  listenable: _preview,
                                  builder: (_, __) => IconButton(
                                    onPressed: () =>
                                        unawaited(_preview.toggleMute()),
                                    tooltip: _preview.muted
                                        ? 'Unmute preview'
                                        : 'Mute preview',
                                    icon: Icon(
                                      _preview.muted
                                          ? Icons.volume_off_rounded
                                          : Icons.volume_up_rounded,
                                      color: palette.ink,
                                      size: 20,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: widget.onFinish,
                                  style: TextButton.styleFrom(
                                    foregroundColor: palette.ink,
                                  ),
                                  child: const Text('Dossier'),
                                ),
                                IconButton(
                                  onPressed: widget.onClose,
                                  icon: Icon(
                                    Icons.close_rounded,
                                    color: palette.ink,
                                  ),
                                ),
                              ],
                            ),
                            // Slide body — swipe left/right works without stealing taps from interactive games!
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onHorizontalDragEnd: (details) {
                                  final v = details.primaryVelocity ?? 0;
                                  if (v < -250) _next();
                                  if (v > 250) _prev();
                                },
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 340),
                                  transitionBuilder: (child, anim) =>
                                      FadeTransition(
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
                                    child: slide.builder(context, palette),
                                  ),
                                ),
                              ),
                            ),
                            // Bottom live audio pill + prev/next controls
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
                                            WrappedEqBars(
                                              color: palette.accent,
                                              size: 14,
                                            )
                                          else
                                            Icon(
                                              Icons.graphic_eq_rounded,
                                              size: 16,
                                              color: palette.mutedInk,
                                            ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              _livePreviewLabel!,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: WrappedType.body(
                                                12,
                                                color: palette.mutedInk,
                                              ),
                                            ),
                                          ),
                                          if (_dj.allPlayable.length > 1)
                                            IconButton(
                                              onPressed: _shuffleVibe,
                                              tooltip: 'Switch preview song',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              icon: Icon(
                                                Icons.skip_next_rounded,
                                                size: 18,
                                                color: palette.mutedInk,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  )
                                else
                                  const Spacer(),
                                Text(
                                  '${_index + 1}/${_slides.length}',
                                  style: WrappedType.body(
                                    11.5,
                                    color: palette.mutedInk,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  onPressed: _index == 0 ? null : _prev,
                                  icon: Icon(
                                    Icons.chevron_left_rounded,
                                    color: _index == 0
                                        ? palette.ink.withValues(alpha: 0.3)
                                        : palette.ink,
                                  ),
                                ),
                                IconButton(
                                  onPressed: _next,
                                  icon: Icon(
                                    _index + 1 >= _slides.length
                                        ? Icons.check_circle_rounded
                                        : Icons.chevron_right_rounded,
                                    color: palette.accent,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<_StorySlide> _buildSlides(WrappedReport r) {
    // Every slide gets its own unique track via _dj so songs never feel repetitive!
    String? labelFor(WrappedTrackRef? t) =>
        t == null ? null : '${t.title} — ${t.artist}';

    final pulseTrack = _dj.pick(preferred: [
      r.pulse.biggestDay?.topTrack,
      if (r.obsessions.topSongs.length > 2) r.obsessions.topSongs[2],
    ]);
    final quizTrack = r.obsessions.topSongs.isNotEmpty
        ? _dj.pick(preferred: [r.obsessions.topSongs.first], allowReuse: true)
        : null;
    final top5Track = _dj.pick(preferred: [
      if (r.obsessions.topSongs.length > 1) r.obsessions.topSongs[1],
      r.obsessions.topSongs.firstOrNull,
    ]);
    final artistTrack = _dj.pick(preferred: [
      if (r.obsessions.topSongs.length > 3) r.obsessions.topSongs[3],
    ]);
    final showdownTrack = _dj.pick(preferred: [
      if (r.obsessions.topSongs.length > 4) r.obsessions.topSongs[4],
    ]);
    final confessionTrack = _dj.pick(preferred: [
      r.obsessions.lateNightTrack,
      r.pulse.firstTrack,
      r.obsessions.repeatAnthem,
    ]);
    final wheelTrack = _dj.pick(preferred: [
      if (r.obsessions.topSongs.length > 5) r.obsessions.topSongs[5],
    ]);
    final genreTrack = _dj.pick(preferred: [
      if (r.genreDna != null) ...r.genreDna!.families.map((f) => f.featuredTrack),
      if (r.genreDna != null)
        ...r.genreDna!.topSubGenres.map((s) => s.featuredTrack),
    ]);
    final seasonTrack = _dj.pick(preferred: [
      if (r.seasons != null) ...r.seasons!.buckets.map((b) => b.signatureTrack),
    ]);
    final circadianTrack = _dj.pick(preferred: [
      if (r.circadian != null)
        ...r.circadian!.windows.map((w) => w.signatureTrack),
    ]);
    final eraTrack = _dj.pick();
    final reportCardTrack = _dj.pick();
    final finaleTrack = _dj.pick(preferred: [
      r.archetype.featuredTrack,
      r.obsessions.topSongs.firstOrNull,
    ], allowReuse: true);

    final slides = <_StorySlide>[
      // 1. Opening Curtain — Press to Unwrap!
      _StorySlide(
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

      // 2. Pulse + Interactive Perspective Switcher + Weekday Rhythm
      _StorySlide(
        palette: WrappedPalettes.cobalt,
        previewSongId: pulseTrack?.songId,
        previewLabel: labelFor(pulseTrack),
        builder: (_, p) => WrappedPulseSlide(report: r, palette: p),
      ),
    ];

    // 3. Interactive Mini-Game #1: Guess Your #1 Song!
    if (r.obsessions.topSongs.length >= 4) {
      slides.add(_StorySlide(
        palette: WrappedPalettes.magenta,
        previewSongId: quizTrack?.songId,
        previewLabel: 'Mystery audio clue playing…',
        waitForInteraction: true,
        builder: (_, p) => WrappedSongQuizSlide(
          report: r,
          palette: p,
          client: widget.client,
          onResolved: _onInteractionResolved,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    // 4. Interactive Top 5 Songs (Tap any song to preview!)
    if (r.obsessions.topSongs.isNotEmpty) {
      slides.add(_StorySlide(
        palette: WrappedPalettes.ultraviolet,
        previewSongId: top5Track?.songId,
        previewLabel: labelFor(top5Track),
        builder: (_, p) => ListenableBuilder(
          listenable: _preview,
          builder: (_, __) => WrappedTopFiveSongsSlide(
            report: r,
            palette: p,
            client: widget.client,
            activeSongId: _preview.activeSongId,
            onPreviewTrack: _previewSpecificTrack,
          ),
        ),
      ));
    }

    // 5. Interactive Mini-Game #2: Scratch to Reveal #1 Artist + Top 5 Artists!
    if (r.obsessions.topArtists.isNotEmpty) {
      slides.add(_StorySlide(
        palette: WrappedPalettes.vermilion,
        previewSongId: artistTrack?.songId,
        previewLabel: labelFor(artistTrack),
        waitForInteraction: true,
        builder: (_, p) => WrappedArtistScratchSlide(
          report: r,
          palette: p,
          onResolved: _onInteractionResolved,
        ),
      ));
    }

    // 6. Interactive Mini-Game #3: This or That — 2026 Song Showdown Bracket!
    if (r.obsessions.topSongs.length >= 4) {
      slides.add(_StorySlide(
        palette: WrappedPalettes.emerald,
        previewSongId: showdownTrack?.songId,
        previewLabel: labelFor(showdownTrack),
        waitForInteraction: true,
        builder: (_, p) => WrappedShowdownSlide(
          report: r,
          palette: p,
          client: widget.client,
          onPreviewTrack: _previewSpecificTrack,
          onResolved: _onInteractionResolved,
        ),
      ));
    }

    // 7. Interactive Listening Confessions Flip Deck!
    final hasConfessions = r.obsessions.repeatAnthem != null ||
        r.obsessions.lateNightTrack != null ||
        r.pulse.firstTrack != null ||
        r.pulse.biggestDay != null;
    if (hasConfessions) {
      slides.add(_StorySlide(
        palette: WrappedPalettes.obsidian,
        previewSongId: confessionTrack?.songId,
        previewLabel: labelFor(confessionTrack),
        builder: (_, p) => WrappedConfessionsSlide(
          report: r,
          palette: p,
          client: widget.client,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    // 8. Interactive Mini-Game #4: Spin the 2026 Vinyl Roulette Wheel!
    if (r.obsessions.topSongs.length >= 3) {
      slides.add(_StorySlide(
        palette: WrappedPalettes.magenta,
        previewSongId: wheelTrack?.songId,
        previewLabel: labelFor(wheelTrack),
        waitForInteraction: true,
        builder: (_, p) => WrappedSpinWheelSlide(
          report: r,
          palette: p,
          client: widget.client,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    // 9. Interactive Genre DNA (Tap any genre to preview!)
    if (r.genreDna != null) {
      final dna = r.genreDna!;
      slides.add(_StorySlide(
        palette: WrappedPalettes.ultraviolet,
        previewSongId: genreTrack?.songId,
        previewLabel: labelFor(genreTrack),
        builder: (_, p) => WrappedInteractiveGenreSlide(
          dna: dna,
          palette: p,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    // 10. Interactive Musical Seasons (Tap any month to hear!)
    if (r.seasons != null) {
      slides.add(_StorySlide(
        palette: WrappedPalettes.cobalt,
        previewSongId: seasonTrack?.songId,
        previewLabel: labelFor(seasonTrack),
        builder: (_, p) => WrappedInteractiveSeasonsSlide(
          seasons: r.seasons!,
          palette: p,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    // 11. Interactive 24-Hour Taste Clock (Tap dayparts!)
    if (r.circadian != null) {
      slides.add(_StorySlide(
        palette: WrappedPalettes.obsidian,
        previewSongId: circadianTrack?.songId,
        previewLabel: labelFor(circadianTrack),
        builder: (_, p) => WrappedInteractiveCircadianSlide(
          circadian: r.circadian!,
          palette: p,
          onPreviewTrack: _previewSpecificTrack,
        ),
      ));
    }

    // 12. Interactive Era Time Machine (Tap decades!)
    if (r.timeMachine != null) {
      slides.add(_StorySlide(
        palette: WrappedPalettes.emerald,
        previewSongId: eraTrack?.songId,
        previewLabel: labelFor(eraTrack),
        builder: (_, p) => WrappedInteractiveEraSlide(
          timeMachine: r.timeMachine!,
          palette: p,
        ),
      ));
    }

    // 13. Interactive 2026 Music Report Card + Clapback!
    slides.add(_StorySlide(
      palette: WrappedPalettes.vermilion,
      previewSongId: reportCardTrack?.songId,
      previewLabel: labelFor(reportCardTrack),
      builder: (_, p) => WrappedReportCardSlide(report: r, palette: p),
    ));

    // 14. Grand Finale — Archetype + Share Posters (Instagram Ready) + Dossier
    final arch = r.archetype;
    slides.add(_StorySlide(
      palette: WrappedPalettes.byId(arch.paletteId),
      previewSongId: finaleTrack?.songId,
      previewLabel: labelFor(finaleTrack),
      waitForInteraction: true,
      builder: (ctx, p) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Your ${r.year ?? DateTime.now().year} Musical Archetype',
                  style: WrappedType.heading(15, color: p.accent)),
              const SizedBox(height: 6),
              Text(
                arch.title.toUpperCase(),
                style: WrappedType.poster(60, color: p.ink),
              ),
              const SizedBox(height: 8),
              Text(arch.tagline, style: WrappedType.body(14.5, color: p.mutedInk)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final t in arch.traits)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: p.cardSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: p.ink.withValues(alpha: 0.16),
                        ),
                      ),
                      child: Text(
                        t,
                        style: WrappedType.heading(12, color: p.ink),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (r.obsessions.topArtists.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('#1 Artist',
                                style: WrappedType.heading(11.5, color: p.accent)),
                            Text(
                              r.obsessions.topArtists.first.name,
                              style: WrappedType.heading(18, color: p.ink),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        formatWrappedDuration(
                          r.obsessions.topArtists.first.listenedMs,
                        ),
                        style: WrappedType.heading(14, color: p.mutedInk),
                      ),
                    ],
                  ),
                ),
              if (r.obsessions.topSongs.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Artwork(
                        client: widget.client,
                        albumId: r.obsessions.topSongs.first.albumId,
                        songId: r.obsessions.topSongs.first.songId,
                        size: 44,
                        borderRadius: 6,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('#1 Anthem',
                                style: WrappedType.heading(11.5, color: p.accent)),
                            Text(
                              '${r.obsessions.topSongs.first.title} — ${r.obsessions.topSongs.first.artist}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WrappedType.heading(15, color: p.ink),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    _progress.stop();
                    unawaited(showWrappedShareDialog(
                      context: ctx,
                      report: r,
                      client: widget.client,
                      initialKind: WrappedShareCardKind.topPicks,
                    ));
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                  icon: const Icon(Icons.ios_share_rounded, size: 18),
                  label: const Text('Share Wrapped Posters'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: widget.onFinish,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.ink,
                    side: BorderSide(color: p.ink.withValues(alpha: 0.4)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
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
