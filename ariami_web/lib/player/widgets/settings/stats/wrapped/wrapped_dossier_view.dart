import 'dart:async';
import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../models/player_models.dart';
import '../../../../services/audio_controller.dart';
import '../../../../services/library_controller.dart';
import '../../../../services/player_api_client.dart';
import '../../../../services/player_host.dart';
import '../../../../theme/player_theme.dart';
import '../../../artwork.dart';
import 'wrapped_charts.dart';
import 'wrapped_entry_banner.dart';
import 'wrapped_extra_games.dart';
import 'wrapped_interactive_slides.dart';
import 'wrapped_palettes.dart';
import 'wrapped_preview_audio.dart';
import 'wrapped_share_cards.dart';
import 'wrapped_share_dialog.dart';

/// Interactive Deep-Dive Dossier landed on after the Story reveal (or opened
/// directly via "Skip to Dossier").
class WrappedDossierView extends StatefulWidget {
  const WrappedDossierView({
    super.key,
    required this.report,
    required this.client,
    required this.loading,
    required this.onReplayStory,
    required this.onClose,
  });

  final WrappedReport report;
  final PlayerApiClient? client;
  final bool loading;
  final VoidCallback onReplayStory;
  final VoidCallback onClose;

  @override
  State<WrappedDossierView> createState() => _WrappedDossierViewState();
}

class _WrappedDossierViewState extends State<WrappedDossierView>
    with TickerProviderStateMixin {
  String? _selectedBucketKey;
  bool _savingPlaylist = false;
  late WrappedPalette _palette;
  late final WrappedSoundtrackDj _dj;
  late final WrappedPreviewAudio _soundtrack;
  WrappedTrackRef? _soundtrackTrack;
  late final AnimationController _bgCtrl;
  late final AnimationController _confettiCtrl;
  int _confettiSeed = 1;
  final math.Random _rng = math.Random();

  @override
  void initState() {
    super.initState();
    _palette = WrappedPalettes.byId(widget.report.archetype.paletteId);
    _dj = WrappedSoundtrackDj(widget.report);
    _soundtrack = WrappedPreviewAudio(
      client: widget.client,
      mainAudio: context.read<AudioController>(),
    );
    _bgCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    );
    _confettiCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _triggerConfetti();
      if (widget.report.isEligible) {
        _startRandomTop10Soundtrack();
        final year = widget.report.year ?? DateTime.now().year;
        unawaited(WrappedSeenState.instance.markSeen(year));
        unawaited(_autoSaveWrappedPlaylistIfNeeded(year));
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduced) {
      _bgCtrl.stop();
    } else if (!_bgCtrl.isAnimating) {
      _bgCtrl.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant WrappedDossierView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report != widget.report) {
      _selectedBucketKey = null;
      _palette = WrappedPalettes.byId(widget.report.archetype.paletteId);
    }
  }

  @override
  void dispose() {
    _soundtrack.dispose();
    _bgCtrl.dispose();
    _confettiCtrl.dispose();
    super.dispose();
  }

  void _startRandomTop10Soundtrack() {
    final top10 = widget.report.obsessions.topSongs
        .take(10)
        .where((s) => s.isPlayable)
        .toList();
    final track = top10.isNotEmpty
        ? top10[_rng.nextInt(top10.length)]
        : _dj.nextAny();
    if (track == null) return;
    setState(() => _soundtrackTrack = track);
    unawaited(_soundtrack.previewTrack(track.songId, startFromBeginning: true));
  }

  void _nextSoundtrack() {
    final top10 = widget.report.obsessions.topSongs
        .take(10)
        .where((s) => s.isPlayable && s.songId != _soundtrackTrack?.songId)
        .toList();
    final track = top10.isNotEmpty
        ? top10[_rng.nextInt(top10.length)]
        : _dj.nextAny();
    if (track == null) return;
    setState(() => _soundtrackTrack = track);
    unawaited(_soundtrack.previewTrack(track.songId, startFromBeginning: true));
  }

  bool _handedOff = false;

  void _handoffIfPlaying() {
    if (_handedOff) return;
    final active = _soundtrackTrack;
    if (active != null &&
        active.isPlayable &&
        !_soundtrack.muted &&
        _soundtrack.activeSongId != null) {
      _handedOff = true;
      final pos = _soundtrack.position;
      final track = context.read<LibraryController>().songById(active.songId);
      if (track != null) {
        unawaited(_soundtrack.previewTrack(null));
        context.read<AudioController>().playNowKeepingQueue(
              track,
              startPosition: pos > const Duration(seconds: 1) ? pos : null,
            );
      }
    }
  }

  void _closeWithHandoff() {
    _handoffIfPlaying();
    widget.onClose();
  }

  void _triggerConfetti() {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduced) return;
    setState(() => _confettiSeed++);
    _confettiCtrl.forward(from: 0);
  }

  void _playSurpriseGem() {
    final playable = _dj.allPlayable;
    if (playable.isEmpty) {
      _toast('No playable tracks found in your library.');
      return;
    }
    final pick = playable[_rng.nextInt(math.min(playable.length, 30))];
    setState(() => _soundtrackTrack = pick);
    unawaited(
      _soundtrack.previewTrack(
        pick.songId,
        startFromBeginning: true,
        unmute: true,
      ),
    );
    _triggerConfetti();
    _toast('Now spinning "${pick.title}" — ${pick.artist} (${pick.plays}×)');
  }

  List<Color> _auraColors(WrappedReport report) {
    final dna = report.genreDna;
    if (dna != null && dna.families.isNotEmpty) {
      return [
        for (final f in dna.families.take(3)) WrappedPalettes.genreColor(f.name),
      ];
    }
    return [_palette.accent, _palette.secondary, _palette.bgEnd];
  }

  PlayerColors _stageColors(WrappedPalette p) {
    final isLight = p.id == 'paper';
    return PlayerColors(
      base: p.bgStart,
      baseB: p.bgEnd,
      panel: isLight
          ? Colors.white.withValues(alpha: 0.55)
          : Colors.black.withValues(alpha: 0.28),
      surface: isLight
          ? Colors.white.withValues(alpha: 0.56)
          : Colors.black.withValues(alpha: 0.28),
      surfaceHigh: isLight
          ? Colors.black.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.08),
      surfaceHover: isLight
          ? Colors.black.withValues(alpha: 0.1)
          : Colors.white.withValues(alpha: 0.14),
      popover: p.bgStart,
      border: p.ink.withValues(alpha: 0.18),
      textPrimary: p.ink,
      textSecondary: p.mutedInk,
      band: p.bgEnd,
      fill: p.accent,
      glowA: p.accent,
      glowB: p.secondary,
      glowC: p.bgEnd,
    );
  }

  Future<void> _autoSaveWrappedPlaylistIfNeeded(int year) async {
    if (widget.report.playableTopSongIds.isEmpty) return;
    if (await WrappedSeenState.instance.isPlaylistAutoSaved(year)) return;
    if (!mounted) return;
    final saved = await _saveWrappedPlaylist(isAuto: true);
    if (saved) await WrappedSeenState.instance.markPlaylistAutoSaved(year);
  }

  Future<bool> _saveWrappedPlaylist({bool isAuto = false}) async {
    if (_savingPlaylist) return false;
    final ids = widget.report.playableTopSongIds;
    if (ids.isEmpty) {
      if (!isAuto) _toast('No playable library tracks found for this period.');
      return false;
    }
    setState(() => _savingPlaylist = true);
    try {
      final library = context.read<LibraryController>();
      final name = widget.report.playlistName;
      PlaylistSummary? existing;
      for (final p in library.playlists) {
        if (p.name.toLowerCase() == name.toLowerCase()) {
          existing = p;
          break;
        }
      }
      if (existing != null) {
        await library.restorePlaylistSongs(existing.id, ids);
        if (!isAuto) _toast('Updated "$name" (${ids.length} tracks)');
      } else {
        await library.createPlaylist(name, initialSongIds: ids);
        _toast(isAuto
            ? 'Added "$name" to your playlists · Revisit Wrapped anytime in Stats'
            : 'Saved "$name" (${ids.length} tracks)');
      }
      return true;
    } catch (e) {
      if (!isAuto) _toast('Could not save playlist: $e');
      return false;
    } finally {
      if (mounted) setState(() => _savingPlaylist = false);
    }
  }

  void _playRef(WrappedTrackRef ref) {
    if (!ref.isPlayable) return;
    final library = context.read<LibraryController>();
    final track = library.songById(ref.songId);
    if (track == null) return;
    unawaited(_soundtrack.previewTrack(null));
    unawaited(context.read<AudioController>().playTrack(track));
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final palette = _palette;
    final colors = _stageColors(palette);
    final aura = _auraColors(report);

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _handoffIfPlaying();
      },
      child: Scaffold(
        backgroundColor: palette.bgStart,
      body: Stack(
        children: [
          // Full-bleed animated celebratory Genre-Aura + Festival backdrop!
          Positioned.fill(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    palette.bgStart,
                    Color.lerp(palette.bgStart, palette.bgEnd, 0.55)!,
                    palette.bgStart,
                  ],
                ),
              ),
              child: AnimatedBuilder(
                animation: _bgCtrl,
                builder: (_, __) => CustomPaint(
                  painter: _CelebrationBackdropPainter(
                    palette: palette,
                    auraColors: aura,
                    t: _bgCtrl.value,
                  ),
                ),
              ),
            ),
          ),
          Theme(
            data: Theme.of(context).copyWith(
              textButtonTheme: TextButtonThemeData(
                style: TextButton.styleFrom(foregroundColor: palette.accent),
              ),
            ),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: _buildHeroHeader(context, report, palette),
                ),
                if (widget.loading)
                  SliverToBoxAdapter(
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      valueColor: AlwaysStoppedAnimation(palette.accent),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(32, 24, 32, 56),
                  sliver: SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1060),
                        child: !report.isEligible
                            ? _buildIneligibleCard(report, colors)
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  _buildPulseRow(report, colors),
                                  const SizedBox(height: 20),
                                  _buildHighlightsStrip(report, colors, palette),
                                  const SizedBox(height: 20),
                                  _buildGenreSection(report, colors),
                                  const SizedBox(height: 20),
                                  _buildSeasonsSection(report, colors),
                                  const SizedBox(height: 20),
                                  LayoutBuilder(
                                    builder: (context, c) {
                                      final wide = c.maxWidth >= 820;
                                      final circadian =
                                          _buildCircadianSection(report, colors);
                                      final era =
                                          _buildTimeMachineSection(report, colors);
                                      if (!wide) {
                                        return Column(
                                          children: [
                                            circadian,
                                            const SizedBox(height: 20),
                                            era,
                                          ],
                                        );
                                      }
                                      return Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(child: circadian),
                                          const SizedBox(width: 20),
                                          Expanded(child: era),
                                        ],
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 20),
                                  _buildObsessionsSection(report, colors),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Celebratory confetti burst overlay
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _confettiCtrl,
                builder: (_, __) => _confettiCtrl.value <= 0 ||
                        _confettiCtrl.value >= 1
                    ? const SizedBox.shrink()
                    : CustomPaint(
                        painter: _ConfettiBurstPainter(
                          progress: _confettiCtrl.value,
                          seed: _confettiSeed,
                          colors: [
                            palette.accent,
                            palette.secondary,
                            ...aura,
                            palette.ink,
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildHeroHeader(
    BuildContext context,
    WrappedReport report,
    WrappedPalette palette,
  ) {
    final host = maybeReadHost(context);
    final hasMacChrome = host?.hasMacWindowChrome ?? false;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            palette.bgEnd.withValues(alpha: 0.72),
            palette.bgEnd.withValues(alpha: 0.2),
            Colors.transparent,
          ],
        ),
      ),
      child: Column(
        children: [
          if (hasMacChrome)
            host?.windowDragAreaBuilder?.call(
                  const SizedBox(height: 28, width: double.infinity),
                ) ??
                const SizedBox(height: 28, width: double.infinity),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 22, 32, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1060),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(5, 4, 10, 4),
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: Image.asset(
                            'assets/Ariami_icon.png',
                            width: 18,
                            height: 18,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'ARIAMI WRAPPED ${report.year ?? DateTime.now().year}',
                          style: WrappedType.heading(12, color: palette.onAccent),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  // Interactive live festival palette switcher!
                  for (final p in WrappedPalettes.all)
                    Padding(
                      padding: const EdgeInsets.only(right: 7),
                      child: Tooltip(
                        message: p.name,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () => setState(() => _palette = p),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              width: _palette.id == p.id ? 24 : 20,
                              height: _palette.id == p.id ? 24 : 20,
                              decoration: BoxDecoration(
                                gradient: p.gradient,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _palette.id == p.id
                                      ? palette.accent
                                      : palette.ink.withValues(alpha: 0.35),
                                  width: _palette.id == p.id ? 2.5 : 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 6),
                  IconButton(
                    onPressed: _triggerConfetti,
                    tooltip: 'Celebrate!',
                    icon: Icon(Icons.celebration_rounded, color: palette.accent),
                  ),
                  IconButton(
                    onPressed: _closeWithHandoff,
                    tooltip: 'Close Wrapped',
                    icon: Icon(Icons.close_rounded, color: palette.ink),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              Text(
                '${report.periodLabel.toUpperCase()} · MUSICAL ARCHETYPE',
                style: WrappedType.kicker(palette.accent),
              ),
              const SizedBox(height: 6),
              Text(
                report.archetype.title.toUpperCase(),
                style: WrappedType.poster(58, color: palette.ink),
              ),
              const SizedBox(height: 8),
              Text(
                report.archetype.tagline,
                style: WrappedType.body(15, color: palette.mutedInk),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final trait in report.archetype.traits)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: palette.cardSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: palette.ink.withValues(alpha: 0.18),
                        ),
                      ),
                      child: Text(
                        trait,
                        style: WrappedType.heading(12.5, color: palette.ink),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (report.isEligible)
                    FilledButton.icon(
                      onPressed: widget.onReplayStory,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accent,
                        foregroundColor: palette.onAccent,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Replay Story'),
                    ),
                  if (report.isEligible)
                    OutlinedButton.icon(
                      onPressed: () => unawaited(showWrappedShareDialog(
                        context: context,
                        report: report,
                        client: widget.client,
                        initialKind: WrappedShareCardKind.topPicks,
                      )),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.ink.withValues(alpha: 0.35)),
                      ),
                      icon: const Icon(Icons.ios_share_rounded, size: 16),
                      label: const Text('Share Posters'),
                    ),
                  if (report.isEligible && report.playableTopSongIds.isNotEmpty) ...[
                    OutlinedButton.icon(
                      onPressed: _playSurpriseGem,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.ink.withValues(alpha: 0.35)),
                      ),
                      icon: const Icon(Icons.casino_rounded, size: 17),
                      label: const Text('Spin a Surprise Track'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _savingPlaylist ? null : _saveWrappedPlaylist,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.ink.withValues(alpha: 0.35)),
                      ),
                      icon: _savingPlaylist
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.playlist_add_rounded, size: 18),
                      label: Text('Save ${report.playlistName}'),
                    ),
                  ],
                  if (_soundtrackTrack != null)
                    ListenableBuilder(
                      listenable: _soundtrack,
                      builder: (_, __) => Container(
                        padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
                        decoration: BoxDecoration(
                          color: palette.cardSurface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: palette.ink.withValues(alpha: 0.22),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!_soundtrack.muted &&
                                _soundtrack.activeSongId != null)
                              WrappedEqBars(color: palette.accent, size: 13)
                            else
                              Icon(Icons.graphic_eq_rounded,
                                  size: 15, color: palette.mutedInk),
                            const SizedBox(width: 8),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 210),
                              child: Text(
                                '${_soundtrackTrack!.title} — ${_soundtrackTrack!.artist}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: WrappedType.body(12, color: palette.ink),
                              ),
                            ),
                            IconButton(
                              onPressed: _nextSoundtrack,
                              tooltip: 'Next 2026 soundtrack song',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              icon: Icon(Icons.skip_next_rounded,
                                  size: 18, color: palette.ink),
                            ),
                            IconButton(
                              onPressed: () =>
                                  unawaited(_soundtrack.toggleMute()),
                              tooltip: _soundtrack.muted
                                  ? 'Unmute soundtrack'
                                  : 'Mute soundtrack',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              icon: Icon(
                                _soundtrack.muted
                                    ? Icons.volume_off_rounded
                                    : Icons.volume_up_rounded,
                                size: 17,
                                color: palette.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
          ),
        ],
      ),
    );
  }

  Widget _buildIneligibleCard(WrappedReport report, PlayerColors colors) {
    final remaining =
        (report.minPlaysRequired - report.pulse.totalPlays).clamp(1, 999);
    return _SectionShell(
      colors: colors,
      title: 'KEEP LISTENING TO UNLOCK ${report.periodLabel.toUpperCase()}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'You have ${report.pulse.totalPlays} of ${report.minPlaysRequired} plays in this window. Listen to $remaining more tracks to unlock your full Genre & Era DNA Story.',
            style: WrappedType.body(14, color: colors.textSecondary),
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (report.pulse.totalPlays / report.minPlaysRequired)
                  .clamp(0.0, 1.0),
              minHeight: 10,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPulseRow(WrappedReport report, PlayerColors colors) {
    final p = report.pulse;
    final items = [
      ('TIME LISTENED', formatWrappedDuration(p.totalListenedMs)),
      ('PLAYS', formatWrappedNumber(p.totalPlays)),
      ('ARTISTS', formatWrappedNumber(p.uniqueArtists)),
      ('ALBUMS', formatWrappedNumber(p.uniqueAlbums)),
      ('ACTIVE DAYS', formatWrappedNumber(p.activeDays)),
      ('LONGEST STREAK', '${p.longestStreakDays}d'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (label, value) in items)
              Container(
                width: 162,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: WrappedType.kicker(colors.textSecondary)),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        value,
                        style: WrappedType.poster(34, color: colors.textPrimary),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        if (p.biggestDay != null) ...[
          const SizedBox(height: 14),
          _SectionShell(
            colors: colors,
            title: 'BIGGEST LISTENING DAY',
            child: Row(
              children: [
                if (p.biggestDay!.topTrack != null) ...[
                  Artwork(
                    client: widget.client,
                    albumId: p.biggestDay!.topTrack!.albumId,
                    songId: p.biggestDay!.topTrack!.songId,
                    size: 54,
                    borderRadius: 6,
                  ),
                  const SizedBox(width: 14),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${formatWrappedDate(p.biggestDay!.localDay)} · ${formatWrappedDuration(p.biggestDay!.listenedMs)} (${p.biggestDay!.plays} plays)',
                        style: WrappedType.heading(16, color: colors.textPrimary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (p.biggestDay!.topGenre != null)
                            'Soundtrack: ${p.biggestDay!.topGenre}',
                          if (p.biggestDay!.topArtist != null)
                            'Led by ${p.biggestDay!.topArtist}',
                        ].join(' · '),
                        style: WrappedType.body(13, color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildHighlightsStrip(
    WrappedReport report,
    PlayerColors colors,
    WrappedPalette palette,
  ) {
    final cards = <Widget>[];
    void addCard(String badge, String title, String sub, WrappedTrackRef? track) {
      cards.add(
        Expanded(
          child: MouseRegion(
            cursor: track != null && track.isPlayable
                ? SystemMouseCursors.click
                : MouseCursor.defer,
            child: GestureDetector(
              onTap: track != null && track.isPlayable
                  ? () => _playRef(track)
                  : null,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(badge, style: WrappedType.heading(11.5, color: palette.accent)),
                    const SizedBox(height: 6),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedType.heading(16, color: colors.textPrimary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedType.body(12, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (report.pulse.firstTrack != null) {
      final t = report.pulse.firstTrack!;
      addCard(
        'FIRST PLAY OF ${report.year ?? DateTime.now().year}',
        t.title,
        '${t.artist}${report.pulse.firstTrackDay != null ? ' • ${formatWrappedShortDate(report.pulse.firstTrackDay!)}' : ''}',
        t,
      );
    }
    if (report.obsessions.lateNightTrack != null) {
      final t = report.obsessions.lateNightTrack!;
      addCard(
        'AFTER-MIDNIGHT ANTHEM',
        t.title,
        '${t.artist} • ${report.obsessions.lateNightTrackPlays} late-night plays',
        t,
      );
    }
    if (report.obsessions.repeatAnthem != null &&
        report.obsessions.repeatAnthemPeakDayPlays >= 3) {
      final t = report.obsessions.repeatAnthem!;
      addCard(
        'SINGLE-DAY BINGE',
        '${report.obsessions.repeatAnthemPeakDayPlays}× in one day',
        '${t.title}${report.obsessions.repeatAnthemDay != null ? ' (${formatWrappedShortDate(report.obsessions.repeatAnthemDay!)})' : ''}',
        t,
      );
    }
    if (report.pulse.longestSessionMs >= 30 * 60 * 1000) {
      addCard(
        'LONGEST SESSION',
        formatWrappedDuration(report.pulse.longestSessionMs),
        '${report.pulse.longestSessionTracks} tracks straight${report.pulse.longestSessionDay != null ? ' on ${formatWrappedShortDate(report.pulse.longestSessionDay!)}' : ''}',
        null,
      );
    }
    if (cards.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (_, c) {
        if (c.maxWidth < 680) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                Row(children: [cards[i]]),
              ],
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              cards[i],
            ],
          ],
        );
      },
    );
  }

  Widget _buildGenreSection(WrappedReport report, PlayerColors colors) {
    final dna = report.genreDna;
    return _SectionShell(
      colors: colors,
      title: 'GENRE DNA & SESSION CROSSOVERS',
      trailing: dna == null
          ? null
          : TextButton.icon(
              onPressed: () => unawaited(showWrappedShareDialog(
                context: context,
                report: report,
                client: widget.client,
                initialKind: WrappedShareCardKind.genreDna,
              )),
              icon: const Icon(Icons.ios_share_rounded, size: 15),
              label: const Text('Share'),
            ),
      child: dna == null
          ? Text(
              'Only ${(report.genreTagCoverage * 100).round()}% of played tracks carry genre tags. Add embedded genre tags to your library files to unlock Genre DNA.',
              style: WrappedType.body(13.5, color: colors.textSecondary),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${dna.diversityTier} (${dna.diversityScore}/100) · ${dna.uniqueGenreCount} sub-genres across ${dna.families.length} families',
                        style: WrappedType.heading(16, color: colors.textPrimary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                WrappedGenreDnaBar(families: dna.families, height: 22),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final fam in dna.families.take(6))
                      Container(
                        width: 235,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colors.surfaceHigh,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: WrappedPalettes.genreColor(fam.name)
                                .withValues(alpha: 0.45),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: WrappedPalettes.genreColor(fam.name),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    fam.name,
                                    style: WrappedType.heading(
                                      15,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${(fam.share * 100).round()}%',
                                  style: WrappedType.heading(
                                    14,
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            if (fam.subGenres.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                fam.subGenres.join(' · '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: WrappedType.body(
                                  12,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
                if (dna.crossovers.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Text('SESSION GENRE CROSSOVERS',
                      style: WrappedType.kicker(colors.textSecondary)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      for (final c in dna.crossovers)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceHigh,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: colors.border),
                          ),
                          child: Text(
                            '${c.fromGenre} ↔ ${c.toGenre} · ${c.transitions} switches',
                            style: WrappedType.heading(
                              13.5,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildSeasonsSection(WrappedReport report, PlayerColors colors) {
    final seasons = report.seasons;
    if (seasons == null) return const SizedBox.shrink();
    final activeKey = _selectedBucketKey ??
        seasons.buckets
            .where((b) => b.plays > 0)
            .fold<WrappedSeasonBucket?>(
              null,
              (best, b) =>
                  best == null || b.listenedMs > best.listenedMs ? b : best,
            )
            ?.key;
    final selected = seasons.buckets
        .where((b) => b.key == activeKey)
        .firstOrNull;

    return _SectionShell(
      colors: colors,
      title: report.scope == WrappedScope.allTime
          ? 'YEAR-BY-YEAR EVOLUTION'
          : 'MUSICAL SEASONS',
      trailing: TextButton.icon(
        onPressed: () => unawaited(showWrappedShareDialog(
          context: context,
          report: report,
          client: widget.client,
          initialKind: WrappedShareCardKind.seasons,
        )),
        icon: const Icon(Icons.ios_share_rounded, size: 15),
        label: const Text('Share'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (seasons.headline != null) ...[
            Text(
              seasons.headline!,
              style: WrappedType.heading(16, color: colors.textPrimary),
            ),
            const SizedBox(height: 12),
          ],
          WrappedSeasonsRibbon(
            buckets: seasons.buckets,
            ink: colors.textPrimary,
            mutedInk: colors.textSecondary,
            selectedKey: activeKey,
            onSelect: (b) => setState(() => _selectedBucketKey = b.key),
          ),
          if (selected != null && selected.plays > 0) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.surfaceHigh,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  if (selected.signatureTrack != null) ...[
                    Artwork(
                      client: widget.client,
                      albumId: selected.signatureTrack!.albumId,
                      songId: selected.signatureTrack!.songId,
                      size: 46,
                      borderRadius: 4,
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${selected.label.toUpperCase()} · ${formatWrappedDuration(selected.listenedMs)} · ${selected.topSubGenre ?? selected.topFamily ?? 'Mixed'}',
                          style: WrappedType.heading(14, color: colors.textPrimary),
                        ),
                        if (selected.signatureTrack != null)
                          Text(
                            'Signature track: ${selected.signatureTrack!.title} — ${selected.signatureTrack!.artist}',
                            style: WrappedType.body(12.5, color: colors.textSecondary),
                          ),
                      ],
                    ),
                  ),
                  if (selected.signatureTrack?.isPlayable == true)
                    IconButton(
                      onPressed: () => _playRef(selected.signatureTrack!),
                      tooltip: 'Play signature track',
                      icon: const Icon(Icons.play_circle_fill_rounded),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCircadianSection(WrappedReport report, PlayerColors colors) {
    final circ = report.circadian;
    if (circ == null) return const SizedBox.shrink();
    return _SectionShell(
      colors: colors,
      title: 'CIRCADIAN SOUNDTRACK',
      trailing: TextButton.icon(
        onPressed: () => unawaited(showWrappedShareDialog(
          context: context,
          report: report,
          client: widget.client,
          initialKind: WrappedShareCardKind.circadian,
        )),
        icon: const Icon(Icons.ios_share_rounded, size: 15),
        label: const Text('Share'),
      ),
      child: Column(
        children: [
          WrappedCircadianClock(
            circadian: circ,
            ink: colors.textPrimary,
            mutedInk: colors.textSecondary,
            size: 186,
          ),
          const SizedBox(height: 16),
          for (final w in circ.windows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: WrappedPalettes.genreColor(w.topFamily),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 82,
                    child: Text(w.label,
                        style: WrappedType.heading(13.5, color: colors.textPrimary)),
                  ),
                  Expanded(
                    child: Text(
                      w.topGenre ?? w.topArtist ?? '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedType.body(13, color: colors.textSecondary),
                    ),
                  ),
                  Text(
                    '${(w.share * 100).round()}%',
                    style: WrappedType.heading(13, color: colors.textPrimary),
                  ),
                ],
              ),
            ),
          if (circ.weekdayTopGenre != null || circ.weekendTopGenre != null) ...[
            const SizedBox(height: 8),
            Divider(color: colors.border),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Weekdays: ${circ.weekdayTopGenre ?? '—'}',
                    style: WrappedType.body(12.5, color: colors.textSecondary),
                  ),
                ),
                Expanded(
                  child: Text(
                    'Weekends: ${circ.weekendTopGenre ?? '—'}',
                    textAlign: TextAlign.end,
                    style: WrappedType.body(12.5, color: colors.textSecondary),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTimeMachineSection(WrappedReport report, PlayerColors colors) {
    final tm = report.timeMachine;
    return _SectionShell(
      colors: colors,
      title: 'RELEASE-ERA TIME MACHINE',
      trailing: tm == null
          ? null
          : TextButton.icon(
              onPressed: () => unawaited(showWrappedShareDialog(
                context: context,
                report: report,
                client: widget.client,
                initialKind: WrappedShareCardKind.timeMachine,
              )),
              icon: const Icon(Icons.ios_share_rounded, size: 15),
              label: const Text('Share'),
            ),
      child: tm == null
          ? Text(
              'Only ${(report.yearTagCoverage * 100).round()}% of played tracks have album release years. Tag album years to unlock Time Machine.',
              style: WrappedType.body(13.5, color: colors.textSecondary),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      '${tm.medianYear}',
                      style: WrappedType.poster(54, color: colors.textPrimary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tm.eraLabel,
                            style: WrappedType.heading(
                              16,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            'Weighted median release year',
                            style: WrappedType.body(
                              12,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                WrappedDecadeBars(
                  decades: tm.decades,
                  accent: const Color(0xFFFF9233),
                  ink: colors.textPrimary,
                  mutedInk: colors.textSecondary,
                ),
                if (tm.oldestHeavyAlbum != null || tm.newestHeavyAlbum != null) ...[
                  const SizedBox(height: 14),
                  if (tm.oldestHeavyAlbum != null)
                    Text(
                      'Oldest heavy rotation: ${tm.oldestHeavyAlbum!.title} (${tm.oldestHeavyAlbum!.year})',
                      style: WrappedType.body(12.5, color: colors.textSecondary),
                    ),
                  if (tm.newestHeavyAlbum != null)
                    Text(
                      'Newest heavy rotation: ${tm.newestHeavyAlbum!.title} (${tm.newestHeavyAlbum!.year})',
                      style: WrappedType.body(12.5, color: colors.textSecondary),
                    ),
                ],
              ],
            ),
    );
  }

  Widget _buildObsessionsSection(WrappedReport report, PlayerColors colors) {
    final obs = report.obsessions;
    return _SectionShell(
      colors: colors,
      title: 'TOP OBSESSIONS & RISERS',
      trailing: TextButton.icon(
        onPressed: () => unawaited(showWrappedShareDialog(
          context: context,
          report: report,
          client: widget.client,
          initialKind: WrappedShareCardKind.topPicks,
        )),
        icon: const Icon(Icons.ios_share_rounded, size: 15),
        label: const Text('Share'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (obs.breakoutGenre != null ||
              obs.breakoutArtist != null ||
              obs.repeatAnthem != null) ...[
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (obs.breakoutGenre != null)
                  _HighlightPill(
                    colors: colors,
                    kicker: obs.breakoutGenre!.isNewDiscovery
                        ? 'NEW GENRE DISCOVERY'
                        : 'RISING GENRE',
                    value: obs.breakoutGenre!.name,
                  ),
                if (obs.breakoutArtist != null)
                  _HighlightPill(
                    colors: colors,
                    kicker: obs.breakoutArtist!.isNewDiscovery
                        ? 'BREAKOUT ARTIST'
                        : 'RISING ARTIST',
                    value: obs.breakoutArtist!.name,
                  ),
                if (obs.repeatAnthem != null)
                  _HighlightPill(
                    colors: colors,
                    kicker: 'ON-REPEAT BINGE (${obs.repeatAnthemPeakDayPlays}× IN 1 DAY)',
                    value: '${obs.repeatAnthem!.title} — ${obs.repeatAnthem!.artist}',
                  ),
              ],
            ),
            const SizedBox(height: 18),
          ],
          Text('TOP TRACKS', style: WrappedType.kicker(colors.textSecondary)),
          const SizedBox(height: 10),
          for (var i = 0; i < obs.topSongs.take(10).length; i++)
            _trackRow(i + 1, obs.topSongs[i], colors),
        ],
      ),
    );
  }

  Widget _trackRow(int rank, WrappedTrackRef song, PlayerColors colors) {
    return InkWell(
      onTap: song.isPlayable ? () => _playRef(song) : null,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '$rank',
                style: WrappedType.poster(20, color: colors.textSecondary),
              ),
            ),
            Artwork(
              client: widget.client,
              albumId: song.albumId,
              songId: song.songId,
              size: 40,
              borderRadius: 4,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedType.heading(14.5, color: colors.textPrimary),
                  ),
                  Text(
                    [
                      song.artist,
                      if (song.genre != null) song.genre!,
                      if (song.year != null) '${song.year}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: WrappedType.body(12, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Text(
              '${song.plays} plays · ${formatWrappedDuration(song.listenedMs)}',
              style: WrappedType.body(12.5, color: colors.textSecondary),
            ),
            if (song.isPlayable) ...[
              const SizedBox(width: 8),
              Icon(Icons.play_arrow_rounded, size: 18, color: colors.textSecondary),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionShell extends StatelessWidget {
  const _SectionShell({
    required this.colors,
    required this.title,
    required this.child,
    this.trailing,
  });

  final PlayerColors colors;
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: WrappedType.kicker(colors.textSecondary)),
              const Spacer(),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _HighlightPill extends StatelessWidget {
  const _HighlightPill({
    required this.colors,
    required this.kicker,
    required this.value,
  });

  final PlayerColors colors;
  final String kicker;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceHigh,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(kicker, style: WrappedType.kicker(colors.textSecondary)),
          const SizedBox(height: 3),
          Text(value, style: WrappedType.heading(15, color: colors.textPrimary)),
        ],
      ),
    );
  }
}

class _CelebrationBackdropPainter extends CustomPainter {
  _CelebrationBackdropPainter({
    required this.palette,
    required this.auraColors,
    required this.t,
  });

  final WrappedPalette palette;
  final List<Color> auraColors;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = t * math.pi * 2;
    final c1 = auraColors.isNotEmpty ? auraColors[0] : palette.accent;
    final c2 = auraColors.length > 1 ? auraColors[1] : palette.secondary;
    final c3 = auraColors.length > 2 ? auraColors[2] : palette.bgEnd;

    void orb(Offset center, double r, Color color, double alpha) {
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [color.withValues(alpha: alpha), Colors.transparent],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }

    orb(
      Offset(
        size.width * (0.14 + 0.06 * math.cos(phase)),
        size.height * (0.28 + 0.05 * math.sin(phase)),
      ),
      size.shortestSide * 0.56,
      c1,
      0.24,
    );
    orb(
      Offset(
        size.width * (0.86 + 0.05 * math.sin(phase)),
        size.height * (0.56 + 0.06 * math.cos(phase)),
      ),
      size.shortestSide * 0.6,
      c2,
      0.22,
    );
    orb(
      Offset(
        size.width * (0.45 + 0.07 * math.cos(phase + 1.5)),
        size.height * (0.88 + 0.04 * math.sin(phase)),
      ),
      size.shortestSide * 0.55,
      c3,
      0.22,
    );

    // Subtle concentric vinyl rings
    final ring = Paint()
      ..color = palette.ink.withValues(alpha: 0.04)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final vinylCenter = Offset(size.width * 0.9, size.height * 0.14);
    for (var r = 120.0; r <= 480.0; r += 48.0) {
      canvas.drawCircle(vinylCenter, r, ring);
    }
  }

  @override
  bool shouldRepaint(covariant _CelebrationBackdropPainter old) =>
      old.t != t || old.palette.id != palette.id;
}

class _ConfettiBurstPainter extends CustomPainter {
  _ConfettiBurstPainter({
    required this.progress,
    required this.seed,
    required this.colors,
  });

  final double progress;
  final int seed;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(seed);
    final fade = (1.0 - Curves.easeIn.transform(progress)).clamp(0.0, 1.0);
    for (var i = 0; i < 64; i++) {
      final startX = size.width * (0.1 + rng.nextDouble() * 0.8);
      final drift = (rng.nextDouble() - 0.5) * 180;
      final speed = 0.6 + rng.nextDouble() * 0.9;
      final x = startX + drift * progress;
      final y = -20 + (size.height * 0.85) * progress * speed;
      final rot = rng.nextDouble() * math.pi * 2 + progress * 9 * (i.isEven ? 1 : -1);
      final w = 6.0 + rng.nextDouble() * 6.0;
      final h = 4.0 + rng.nextDouble() * 4.0;
      final color = colors[i % colors.length].withValues(alpha: fade * 0.9);

      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(rot);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: w, height: h),
          const Radius.circular(2),
        ),
        Paint()..color = color,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiBurstPainter old) =>
      old.progress != progress || old.seed != seed;
}
