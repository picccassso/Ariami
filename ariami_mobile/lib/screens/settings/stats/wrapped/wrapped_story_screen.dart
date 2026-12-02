import 'dart:async';

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../services/api/connection_service.dart';
import 'wrapped_charts.dart';
import 'wrapped_dossier_screen.dart';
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
        yearsSummary: yearsSummary,
        initialScope: initialScope,
        initialYear: initialYear,
      ),
    ),
  );
}

class _MobileWrappedFlowScreen extends StatefulWidget {
  const _MobileWrappedFlowScreen({
    required this.yearsSummary,
    required this.initialScope,
    this.initialYear,
  });

  final WrappedYearsSummary yearsSummary;
  final WrappedScope initialScope;
  final int? initialYear;

  @override
  State<_MobileWrappedFlowScreen> createState() =>
      _MobileWrappedFlowScreenState();
}

class _MobileWrappedFlowScreenState extends State<_MobileWrappedFlowScreen> {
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
    final client = ConnectionService().apiClient;
    if (client == null || !ConnectionService().isConnected) {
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
      yearsSummary: widget.yearsSummary,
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

class _MobileSlide {
  const _MobileSlide({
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
  static const Duration _slideDuration = Duration(seconds: 8);

  late final List<_MobileSlide> _slides;
  late final AnimationController _progress;
  final WrappedPreviewAudio _preview = WrappedPreviewAudio();
  int _index = 0;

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
    _progress.forward(from: 0);
    unawaited(_preview.previewTrack(_slides[_index].previewSongId));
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
      _progress.forward(from: 0);
      return;
    }
    setState(() => _index--);
    _startSlide();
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

    return Scaffold(
      backgroundColor: Colors.black,
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(gradient: p.gradient),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
            child: Column(
              children: [
                Row(
                  children: [
                    for (var i = 0; i < _slides.length; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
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
                    Text(
                      'WRAPPED · ${widget.report.periodLabel.toUpperCase()}',
                      style: WrappedType.kicker(p.ink),
                    ),
                    const Spacer(),
                    ListenableBuilder(
                      listenable: _preview,
                      builder: (_, __) => IconButton(
                        onPressed: () => unawaited(_preview.toggleMute()),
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
                      style: TextButton.styleFrom(foregroundColor: p.ink),
                      child: const Text('Dossier'),
                    ),
                    IconButton(
                      onPressed: widget.onClose,
                      icon: Icon(Icons.close_rounded, color: p.ink),
                    ),
                  ],
                ),
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onLongPressStart: (_) => _progress.stop(),
                    onLongPressEnd: (_) => _progress.forward(),
                    onHorizontalDragEnd: (details) {
                      final v = details.primaryVelocity ?? 0;
                      if (v < -200) _next();
                      if (v > 200) _prev();
                    },
                    onTapUp: (details) {
                      final width = MediaQuery.of(context).size.width;
                      if (details.localPosition.dx < width * 0.3) {
                        _prev();
                      } else {
                        _next();
                      }
                    },
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 320),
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
                        child: slide.builder(context, p),
                      ),
                    ),
                  ),
                ),
                if (slide.previewLabel != null)
                  Row(
                    children: [
                      Icon(Icons.graphic_eq_rounded, size: 15, color: p.accent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          slide.previewLabel!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: WrappedType.body(12, color: p.mutedInk),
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
        previewSongId: songIdOf(r.pulse.biggestDay?.topTrack),
        previewLabel: labelOf(r.pulse.biggestDay?.topTrack),
        builder: (_, p) => _frame(p, 'CHAPTER 01 · YOUR RHYTHM', [
          Text(
            formatWrappedDuration(r.pulse.totalListenedMs).toUpperCase(),
            style: WrappedType.poster(76, color: p.accent),
          ),
          Text(
            'ACROSS ${r.pulse.activeDays} LISTENING DAYS',
            style: WrappedType.heading(20, color: p.ink),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _badge(p, '${r.pulse.totalPlays}', 'PLAYS'),
              _badge(p, '${r.pulse.uniqueArtists}', 'ARTISTS'),
              _badge(p, '${r.pulse.longestStreakDays}D', 'STREAK'),
            ],
          ),
          if (r.pulse.biggestDay != null) ...[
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
                  Text('BIGGEST DAY', style: WrappedType.kicker(p.accent)),
                  const SizedBox(height: 4),
                  Text(
                    '${formatWrappedDate(r.pulse.biggestDay!.localDay)} · ${formatWrappedDuration(r.pulse.biggestDay!.listenedMs)}',
                    style: WrappedType.heading(16, color: p.ink),
                  ),
                ],
              ),
            ),
          ],
        ]),
      ),
    ];

    if (r.genreDna != null) {
      final dna = r.genreDna!;
      final top = dna.families.first;
      slides.add(_MobileSlide(
        palette: WrappedPalettes.ultraviolet,
        previewSongId: songIdOf(top.featuredTrack),
        previewLabel: labelOf(top.featuredTrack),
        builder: (_, p) => _frame(p, 'CHAPTER 02 · GENRE DNA', [
          Text(top.name.toUpperCase(),
              style: WrappedType.poster(56, color: p.ink)),
          Text(
            '${(top.share * 100).round()}% share · ${dna.diversityTier} (${dna.diversityScore}/100)',
            style: WrappedType.body(13.5, color: p.mutedInk),
          ),
          const SizedBox(height: 14),
          WrappedGenreDnaBar(families: dna.families, height: 18),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in dna.topSubGenres.take(6))
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: p.cardSurface,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${s.name} ${(s.share * 100).round()}%',
                    style: WrappedType.heading(12.5, color: p.ink),
                  ),
                ),
            ],
          ),
          if (dna.crossovers.isNotEmpty) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.cardSurface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('SESSION CROSSOVER', style: WrappedType.kicker(p.accent)),
                  const SizedBox(height: 3),
                  Text(
                    '${dna.crossovers.first.fromGenre} ↔ ${dna.crossovers.first.toGenre}',
                    style: WrappedType.heading(18, color: p.ink),
                  ),
                  Text(
                    '${dna.crossovers.first.transitions} back-to-back genre switches',
                    style: WrappedType.body(12, color: p.mutedInk),
                  ),
                ],
              ),
            ),
          ],
        ]),
      ));
    }

    if (r.seasons != null) {
      final seasons = r.seasons!;
      final peak = seasons.buckets.fold<WrappedSeasonBucket>(
        seasons.buckets.first,
        (best, b) => b.listenedMs > best.listenedMs ? b : best,
      );
      slides.add(_MobileSlide(
        palette: WrappedPalettes.cobalt,
        previewSongId: songIdOf(peak.signatureTrack),
        previewLabel: labelOf(peak.signatureTrack),
        builder: (_, p) => _frame(p, 'CHAPTER 03 · MUSICAL SEASONS', [
          Text(
            seasons.headline ?? 'HOW YOUR SOUND EVOLVED',
            style: WrappedType.heading(22, color: p.ink),
          ),
          const SizedBox(height: 18),
          WrappedSeasonsRibbon(
            buckets: seasons.buckets,
            ink: p.ink,
            mutedInk: p.mutedInk,
            height: 140,
          ),
        ]),
      ));
    }

    if (r.circadian != null) {
      final circ = r.circadian!;
      final topDp = circ.windows.fold<WrappedDaypart>(
        circ.windows.first,
        (best, w) => w.listenedMs > best.listenedMs ? w : best,
      );
      slides.add(_MobileSlide(
        palette: WrappedPalettes.obsidian,
        previewSongId: songIdOf(topDp.signatureTrack),
        previewLabel: labelOf(topDp.signatureTrack),
        builder: (_, p) => _frame(p, 'CHAPTER 04 · 24-HOUR TASTE MAP', [
          Center(
            child: WrappedCircadianClock(
              circadian: circ,
              ink: p.ink,
              mutedInk: p.mutedInk,
              size: 174,
            ),
          ),
          const SizedBox(height: 14),
          for (final w in circ.windows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  SizedBox(
                    width: 82,
                    child: Text(w.label.toUpperCase(),
                        style: WrappedType.kicker(p.accent)),
                  ),
                  Expanded(
                    child: Text(
                      w.topGenre ?? w.topArtist ?? '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedType.heading(15, color: p.ink),
                    ),
                  ),
                  Text('${(w.share * 100).round()}%',
                      style: WrappedType.heading(13.5, color: p.mutedInk)),
                ],
              ),
            ),
        ]),
      ));
    }

    if (r.timeMachine != null) {
      final tm = r.timeMachine!;
      slides.add(_MobileSlide(
        palette: WrappedPalettes.emerald,
        previewSongId: songIdOf(fallback),
        previewLabel: labelOf(fallback),
        builder: (_, p) => _frame(p, 'CHAPTER 05 · ERA TIME MACHINE', [
          Text('YOUR MUSICAL ERA', style: WrappedType.heading(16, color: p.mutedInk)),
          Text('${tm.medianYear}',
              style: WrappedType.poster(84, color: p.accent)),
          Text(tm.eraLabel.toUpperCase(),
              style: WrappedType.heading(20, color: p.ink)),
          const SizedBox(height: 16),
          WrappedDecadeBars(
            decades: tm.decades,
            accent: p.accent,
            ink: p.ink,
            mutedInk: p.mutedInk,
          ),
        ]),
      ));
    }

    final arch = r.archetype;
    slides.add(_MobileSlide(
      palette: WrappedPalettes.byId(arch.paletteId),
      previewSongId: songIdOf(arch.featuredTrack),
      previewLabel: labelOf(arch.featuredTrack),
      builder: (ctx, p) => _frame(p, 'FINALE · YOUR ARCHETYPE', [
        Text(arch.title.toUpperCase(),
            style: WrappedType.poster(54, color: p.accent)),
        const SizedBox(height: 6),
        Text(arch.tagline, style: WrappedType.body(14, color: p.ink)),
        const SizedBox(height: 14),
        if (r.obsessions.topSongs.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.cardSurface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                wrappedTrackArtwork(r.obsessions.topSongs.first, size: 46, radius: 6),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('#1 ANTHEM', style: WrappedType.kicker(p.accent)),
                      Text(
                        r.obsessions.topSongs.first.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.heading(15, color: p.ink),
                      ),
                      Text(
                        r.obsessions.topSongs.first.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: WrappedType.body(12, color: p.mutedInk),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: FilledButton(
                onPressed: widget.onFinish,
                style: FilledButton.styleFrom(
                  backgroundColor: p.accent,
                  foregroundColor: p.onAccent,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                child: const Text('Explore Dossier'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () {
                _progress.stop();
                unawaited(showWrappedShareSheet(context: ctx, report: r));
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: p.ink,
                side: BorderSide(color: p.ink.withValues(alpha: 0.4)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              ),
              icon: const Icon(LucideIcons.share2, size: 15),
              label: const Text('Share'),
            ),
          ],
        ),
      ]),
    ));

    return slides;
  }

  Widget _frame(WrappedPalette p, String kicker, List<Widget> children) =>
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(kicker, style: WrappedType.kicker(p.accent)),
              const SizedBox(height: 10),
              ...children,
            ],
          ),
        ),
      );

  Widget _badge(WrappedPalette p, String val, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: p.cardSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(val, style: WrappedType.poster(24, color: p.ink)),
            Text(label, style: WrappedType.kicker(p.mutedInk)),
          ],
        ),
      );
}
