import 'dart:async';

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../services/audio_controller.dart';
import '../../../../services/connection_controller.dart';
import '../../../../services/player_api_client.dart';
import '../../../artwork.dart';
import 'wrapped_charts.dart';
import 'wrapped_dossier_view.dart';
import 'wrapped_palettes.dart';
import 'wrapped_preview_audio.dart';
import 'wrapped_share_dialog.dart';

Future<void> showAriamiWrapped({
  required BuildContext context,
  required WrappedYearsSummary yearsSummary,
  WrappedScope initialScope = WrappedScope.year,
  int? initialYear,
}) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => _WrappedFlowScreen(
        yearsSummary: yearsSummary,
        initialScope: initialScope,
        initialYear: initialYear,
      ),
      transitionsBuilder: (_, anim, __, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      ),
    ),
  );
}

class _WrappedFlowScreen extends StatefulWidget {
  const _WrappedFlowScreen({
    required this.yearsSummary,
    required this.initialScope,
    this.initialYear,
  });

  final WrappedYearsSummary yearsSummary;
  final WrappedScope initialScope;
  final int? initialYear;

  @override
  State<_WrappedFlowScreen> createState() => _WrappedFlowScreenState();
}

class _WrappedFlowScreenState extends State<_WrappedFlowScreen> {
  late WrappedScope _scope;
  int? _year;
  bool _includeImported = true;
  bool _loading = true;
  bool _storyMode = true;
  String? _error;
  WrappedReport? _report;

  @override
  void initState() {
    super.initState();
    _scope = widget.initialScope;
    _year = widget.initialYear ??
        (widget.yearsSummary.availableYears.isNotEmpty
            ? widget.yearsSummary.availableYears.first
            : widget.yearsSummary.currentYear);
    unawaited(_fetchReport(startStory: true));
  }

  Future<void> _fetchReport({required bool startStory}) async {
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
      final report = await client.getWrappedReport(
        scope: _scope,
        year: _scope == WrappedScope.year ? _year : null,
        includeImported: _includeImported,
      );
      if (!mounted) return;
      setState(() {
        _report = report;
        _loading = false;
        if (report == null) {
          _error = 'Your server needs an update to support Ariami Wrapped.';
        } else if (startStory) {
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
                      'COMPOSING YOUR GENRE & ERA DNA…',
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
      yearsSummary: widget.yearsSummary,
      client: client,
      loading: _loading,
      onSelectPeriod: (scope, year) {
        setState(() {
          _scope = scope;
          _year = year;
        });
        unawaited(_fetchReport(startStory: false));
      },
      onToggleIncludeImported: (include) {
        setState(() => _includeImported = include);
        unawaited(_fetchReport(startStory: false));
      },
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
  });

  final WrappedPalette palette;
  final String? previewSongId;
  final String? previewLabel;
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
  static const Duration _slideDuration = Duration(seconds: 8);

  late final List<_StorySlide> _slides;
  late final AnimationController _progress;
  late final WrappedPreviewAudio _preview;
  final FocusNode _focusNode = FocusNode();
  int _index = 0;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    _slides = _buildSlides(widget.report);
    _preview = WrappedPreviewAudio(
      client: widget.client,
      mainAudio: context.read<AudioController>(),
    );
    _progress = AnimationController(vsync: this, duration: _slideDuration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _next();
      });
    _startCurrentSlide();
  }

  void _startCurrentSlide() {
    _progress.forward(from: 0);
    final slide = _slides[_index];
    unawaited(_preview.previewTrack(slide.previewSongId));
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
      _progress.forward(from: 0);
      return;
    }
    setState(() => _index--);
    _startCurrentSlide();
  }

  void _togglePause() {
    setState(() => _paused = !_paused);
    if (_paused) {
      _progress.stop();
    } else {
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

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (event) {
        if (event is! KeyDownEvent) return;
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) _next();
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) _prev();
        if (event.logicalKey == LogicalKeyboardKey.space) _togglePause();
        if (event.logicalKey == LogicalKeyboardKey.escape) widget.onFinish();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: AnimatedContainer(
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(gradient: palette.gradient),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Column(
                    children: [
                      // Progress bars
                      Row(
                        children: [
                          for (var i = 0; i < _slides.length; i++) ...[
                            if (i > 0) const SizedBox(width: 5),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: AnimatedBuilder(
                                  animation: _progress,
                                  builder: (_, __) => LinearProgressIndicator(
                                    minHeight: 3.5,
                                    value: i < _index
                                        ? 1
                                        : (i == _index ? _progress.value : 0),
                                    backgroundColor:
                                        palette.ink.withValues(alpha: 0.22),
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
                      const SizedBox(height: 12),
                      // Top controls
                      Row(
                        children: [
                          Text(
                            'ARIAMI WRAPPED · ${widget.report.periodLabel.toUpperCase()}',
                            style: WrappedType.kicker(palette.ink),
                          ),
                          const Spacer(),
                          ListenableBuilder(
                            listenable: _preview,
                            builder: (_, __) => IconButton(
                              onPressed: () => unawaited(_preview.toggleMute()),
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
                            icon: Icon(Icons.close_rounded, color: palette.ink),
                          ),
                        ],
                      ),
                      // Slide body
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onLongPressStart: (_) => _progress.stop(),
                          onLongPressEnd: (_) {
                            if (!_paused) _progress.forward();
                          },
                          onTapUp: (details) {
                            final box = context.findRenderObject() as RenderBox?;
                            final width = box?.size.width ?? 500;
                            if (details.localPosition.dx < width * 0.3) {
                              _prev();
                            } else {
                              _next();
                            }
                          },
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 340),
                            transitionBuilder: (child, anim) => FadeTransition(
                              opacity: anim,
                              child: SlideTransition(
                                position: Tween<Offset>(
                                  begin: const Offset(0, 0.04),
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
                      // Bottom preview pill + nav arrows
                      Row(
                        children: [
                          if (slide.previewLabel != null)
                            Expanded(
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.graphic_eq_rounded,
                                    size: 16,
                                    color: palette.accent,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      slide.previewLabel!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: WrappedType.body(
                                        12,
                                        color: palette.mutedInk,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            const Spacer(),
                          IconButton(
                            onPressed: _prev,
                            icon: Icon(Icons.chevron_left_rounded,
                                color: palette.ink),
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
        ),
      ),
    );
  }

  List<_StorySlide> _buildSlides(WrappedReport r) {
    final fallbackTrack = r.obsessions.topSongs
        .where((s) => s.isPlayable)
        .firstOrNull;
    String? songIdOf(WrappedTrackRef? t) =>
        (t != null && t.isPlayable) ? t.songId : fallbackTrack?.songId;
    String? labelOf(WrappedTrackRef? t) {
      final chosen = (t != null && t.isPlayable) ? t : fallbackTrack;
      return chosen == null ? null : '${chosen.title} — ${chosen.artist}';
    }

    final slides = <_StorySlide>[
      // Chapter 1: Pulse & Biggest Day
      _StorySlide(
        palette: WrappedPalettes.vermilion,
        previewSongId: songIdOf(r.pulse.biggestDay?.topTrack),
        previewLabel: labelOf(r.pulse.biggestDay?.topTrack),
        builder: (_, p) => _slideFrame(
          kicker: 'CHAPTER 01 · YOUR RHYTHM',
          palette: p,
          children: [
            Text(
              formatWrappedDuration(r.pulse.totalListenedMs).toUpperCase(),
              style: WrappedType.poster(86, color: p.accent),
            ),
            Text(
              'OF PURE LISTENING ACROSS ${r.pulse.activeDays} DAYS',
              style: WrappedType.heading(22, color: p.ink),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _statBadge(p, '${r.pulse.totalPlays}', 'PLAYS'),
                _statBadge(p, '${r.pulse.uniqueArtists}', 'ARTISTS'),
                _statBadge(p, '${r.pulse.longestStreakDays} DAYS', 'BEST STREAK'),
              ],
            ),
            if (r.pulse.biggestDay != null) ...[
              const SizedBox(height: 22),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('BIGGEST DAY', style: WrappedType.kicker(p.accent)),
                    const SizedBox(height: 4),
                    Text(
                      '${formatWrappedDate(r.pulse.biggestDay!.localDay)} · ${formatWrappedDuration(r.pulse.biggestDay!.listenedMs)}',
                      style: WrappedType.heading(18, color: p.ink),
                    ),
                    if (r.pulse.biggestDay!.topGenre != null)
                      Text(
                        'Powered by ${r.pulse.biggestDay!.topGenre}',
                        style: WrappedType.body(13, color: p.mutedInk),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    ];

    // Chapter 2: Genre DNA & Crossovers
    if (r.genreDna != null) {
      final dna = r.genreDna!;
      final topFam = dna.families.first;
      slides.add(_StorySlide(
        palette: WrappedPalettes.ultraviolet,
        previewSongId: songIdOf(topFam.featuredTrack),
        previewLabel: labelOf(topFam.featuredTrack),
        builder: (_, p) => _slideFrame(
          kicker: 'CHAPTER 02 · GENRE DNA',
          palette: p,
          children: [
            Text(
              topFam.name.toUpperCase(),
              style: WrappedType.poster(64, color: p.ink),
            ),
            Text(
              '${(topFam.share * 100).round()}% of your year · ${dna.diversityTier} (${dna.diversityScore}/100)',
              style: WrappedType.body(14.5, color: p.mutedInk),
            ),
            const SizedBox(height: 16),
            WrappedGenreDnaBar(families: dna.families, height: 20),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final sub in dna.topSubGenres.take(6))
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: p.cardSurface,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${sub.name} ${(sub.share * 100).round()}%',
                      style: WrappedType.heading(13, color: p.ink),
                    ),
                  ),
              ],
            ),
            if (dna.crossovers.isNotEmpty) ...[
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.cardSurface,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('SIGNATURE SESSION CROSSOVER',
                        style: WrappedType.kicker(p.accent)),
                    const SizedBox(height: 4),
                    Text(
                      '${dna.crossovers.first.fromGenre} ↔ ${dna.crossovers.first.toGenre}',
                      style: WrappedType.heading(20, color: p.ink),
                    ),
                    Text(
                      '${dna.crossovers.first.transitions} back-to-back genre switches in the same sitting.',
                      style: WrappedType.body(12.5, color: p.mutedInk),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ));
    }

    // Chapter 3: Musical Seasons
    if (r.seasons != null) {
      final seasons = r.seasons!;
      final peakBucket = seasons.buckets.fold<WrappedSeasonBucket>(
        seasons.buckets.first,
        (best, b) => b.listenedMs > best.listenedMs ? b : best,
      );
      slides.add(_StorySlide(
        palette: WrappedPalettes.cobalt,
        previewSongId: songIdOf(peakBucket.signatureTrack),
        previewLabel: labelOf(peakBucket.signatureTrack),
        builder: (_, p) => _slideFrame(
          kicker: 'CHAPTER 03 · MUSICAL SEASONS',
          palette: p,
          children: [
            Text(
              seasons.headline ?? 'HOW YOUR SOUND SHIFTED',
              style: WrappedType.heading(26, color: p.ink),
            ),
            const SizedBox(height: 20),
            WrappedSeasonsRibbon(
              buckets: seasons.buckets,
              ink: p.ink,
              mutedInk: p.mutedInk,
              height: 150,
            ),
            if (seasons.seasons.isNotEmpty) ...[
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in seasons.seasons)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: p.cardSurface,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${s.label}: ${s.topSubGenre ?? s.topArtist ?? '—'}',
                        style: WrappedType.heading(13.5, color: p.ink),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ));
    }

    // Chapter 4: Circadian Soundtrack
    if (r.circadian != null) {
      final circ = r.circadian!;
      final topDp = circ.windows.fold<WrappedDaypart>(
        circ.windows.first,
        (best, w) => w.listenedMs > best.listenedMs ? w : best,
      );
      slides.add(_StorySlide(
        palette: WrappedPalettes.obsidian,
        previewSongId: songIdOf(topDp.signatureTrack),
        previewLabel: labelOf(topDp.signatureTrack),
        builder: (_, p) => _slideFrame(
          kicker: 'CHAPTER 04 · 24-HOUR TASTE MAP',
          palette: p,
          children: [
            Center(
              child: WrappedCircadianClock(
                circadian: circ,
                ink: p.ink,
                mutedInk: p.mutedInk,
                size: 190,
              ),
            ),
            const SizedBox(height: 16),
            for (final w in circ.windows)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  children: [
                    SizedBox(
                      width: 88,
                      child: Text(w.label.toUpperCase(),
                          style: WrappedType.kicker(p.accent)),
                    ),
                    Expanded(
                      child: Text(
                        w.topGenre ?? w.topArtist ?? '—',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.heading(16, color: p.ink),
                      ),
                    ),
                    Text('${(w.share * 100).round()}%',
                        style: WrappedType.heading(14, color: p.mutedInk)),
                  ],
                ),
              ),
          ],
        ),
      ));
    }

    // Chapter 5: Time Machine
    if (r.timeMachine != null) {
      final tm = r.timeMachine!;
      slides.add(_StorySlide(
        palette: WrappedPalettes.emerald,
        previewSongId: songIdOf(fallbackTrack),
        previewLabel: labelOf(fallbackTrack),
        builder: (_, p) => _slideFrame(
          kicker: 'CHAPTER 05 · ERA TIME MACHINE',
          palette: p,
          children: [
            Text('YOUR MUSICAL ERA', style: WrappedType.heading(18, color: p.mutedInk)),
            Text(
              '${tm.medianYear}',
              style: WrappedType.poster(92, color: p.accent),
            ),
            Text(
              tm.eraLabel.toUpperCase(),
              style: WrappedType.heading(22, color: p.ink),
            ),
            const SizedBox(height: 18),
            WrappedDecadeBars(
              decades: tm.decades,
              accent: p.accent,
              ink: p.ink,
              mutedInk: p.mutedInk,
              height: 130,
            ),
          ],
        ),
      ));
    }

    // Chapter 6: Obsessions + Archetype Reveal
    final arch = r.archetype;
    slides.add(_StorySlide(
      palette: WrappedPalettes.byId(arch.paletteId),
      previewSongId: songIdOf(arch.featuredTrack),
      previewLabel: labelOf(arch.featuredTrack),
      builder: (ctx, p) => _slideFrame(
        kicker: 'FINALE · YOUR MUSICAL ARCHETYPE',
        palette: p,
        children: [
          Text(
            arch.title.toUpperCase(),
            style: WrappedType.poster(62, color: p.accent),
          ),
          const SizedBox(height: 8),
          Text(arch.tagline, style: WrappedType.body(15, color: p.ink)),
          const SizedBox(height: 16),
          if (r.obsessions.topArtists.isNotEmpty)
            _finaleRow(
              p,
              '#1 ARTIST',
              r.obsessions.topArtists.first.name,
              formatWrappedDuration(r.obsessions.topArtists.first.listenedMs),
            ),
          if (r.obsessions.topSongs.isNotEmpty) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Artwork(
                  client: widget.client,
                  albumId: r.obsessions.topSongs.first.albumId,
                  songId: r.obsessions.topSongs.first.songId,
                  size: 46,
                  borderRadius: 6,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('#1 ANTHEM', style: WrappedType.kicker(p.accent)),
                      Text(
                        '${r.obsessions.topSongs.first.title} — ${r.obsessions.topSongs.first.artist}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.heading(16, color: p.ink),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: widget.onFinish,
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accent,
                    foregroundColor: p.onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Explore Deep-Dive Dossier'),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () {
                  _progress.stop();
                  unawaited(showWrappedShareDialog(
                    context: ctx,
                    report: r,
                    client: widget.client,
                  ));
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.ink,
                  side: BorderSide(color: p.ink.withValues(alpha: 0.4)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
                icon: const Icon(Icons.ios_share_rounded, size: 16),
                label: const Text('Share'),
              ),
            ],
          ),
        ],
      ),
    ));

    return slides;
  }

  Widget _slideFrame({
    required String kicker,
    required WrappedPalette palette,
    required List<Widget> children,
  }) =>
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(kicker, style: WrappedType.kicker(palette.accent)),
              const SizedBox(height: 10),
              ...children,
            ],
          ),
        ),
      );

  Widget _statBadge(WrappedPalette p, String value, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: p.cardSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: WrappedType.poster(28, color: p.ink)),
            Text(label, style: WrappedType.kicker(p.mutedInk)),
          ],
        ),
      );

  Widget _finaleRow(
    WrappedPalette p,
    String kicker,
    String title,
    String meta,
  ) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: p.cardSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(kicker, style: WrappedType.kicker(p.accent)),
                  Text(title, style: WrappedType.heading(18, color: p.ink)),
                ],
              ),
            ),
            Text(meta, style: WrappedType.heading(14, color: p.mutedInk)),
          ],
        ),
      );
}
