import 'dart:async';
import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../models/api_models.dart';
import '../../../../models/song.dart';
import '../../../../services/playback_manager.dart';
import '../../../../services/playlist_service.dart';
import 'wrapped_charts.dart';
import 'wrapped_extra_games.dart';
import 'wrapped_interactive_slides.dart';
import 'wrapped_palettes.dart';
import 'wrapped_preview_audio.dart';
import 'wrapped_share_cards.dart';
import 'wrapped_share_sheet.dart';

class WrappedDossierView extends StatefulWidget {
  const WrappedDossierView({
    super.key,
    required this.report,
    required this.loading,
    required this.onReplayStory,
    required this.onClose,
  });

  final WrappedReport report;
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
  final WrappedPreviewAudio _soundtrack = WrappedPreviewAudio();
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
      if (widget.report.isEligible) _startRandomTop10Soundtrack();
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
      final song = Song(
        id: active.songId,
        title: active.title,
        artist: active.artist,
        album: active.album,
        albumId: active.albumId,
        genre: active.genre,
        year: active.year,
        duration: Duration.zero,
        filePath: '',
        fileSize: 0,
        modifiedTime: DateTime.now(),
      );
      unawaited(_soundtrack.previewTrack(null));
      unawaited(PlaybackManager().playNowKeepingQueue(
        song,
        startPosition: pos > const Duration(seconds: 1) ? pos : null,
      ));
    }
  }

  void _closeWithHandoff() {
    _handoffIfPlaying();
    widget.onClose();
  }

  void _triggerConfetti() {
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduced) return;
    HapticFeedback.lightImpact();
    setState(() => _confettiSeed++);
    _confettiCtrl.forward(from: 0);
  }

  void _playSurpriseGem() {
    final playable = _dj.allPlayable;
    if (playable.isEmpty) {
      _toast('No playable tracks found.');
      return;
    }
    final pick = playable[_rng.nextInt(math.min(playable.length, 30))];
    setState(() => _soundtrackTrack = pick);
    if (_soundtrack.muted) unawaited(_soundtrack.toggleMute());
    unawaited(_soundtrack.previewTrack(pick.songId, startFromBeginning: true));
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

  ColorScheme _stageScheme(WrappedPalette p) {
    final isLight = p.id == 'paper';
    return (isLight ? const ColorScheme.light() : const ColorScheme.dark())
        .copyWith(
      surface: p.bgStart,
      surfaceContainerHigh: isLight
          ? Colors.white.withValues(alpha: 0.56)
          : Colors.black.withValues(alpha: 0.30),
      surfaceContainerHighest: isLight
          ? Colors.black.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.09),
      onSurface: p.ink,
      onSurfaceVariant: p.mutedInk,
      primary: p.accent,
      onPrimary: p.onAccent,
      outlineVariant: p.ink.withValues(alpha: 0.18),
    );
  }

  Future<void> _saveWrappedPlaylist() async {
    if (_savingPlaylist) return;
    final ids = widget.report.playableTopSongIds;
    if (ids.isEmpty) {
      _toast('No playable library tracks found for this period.');
      return;
    }
    setState(() => _savingPlaylist = true);
    try {
      final service = PlaylistService();
      await service.loadPlaylists();
      final name = widget.report.playlistName;
      PlaylistModel? existing;
      for (final p in service.playlists) {
        if (p.name.toLowerCase() == name.toLowerCase()) {
          existing = p;
          break;
        }
      }
      if (existing != null) {
        await service.restorePlaylistSongs(existing.id, ids);
        _toast('Updated "$name" (${ids.length} tracks)');
      } else {
        final created = await service.createPlaylist(
          name: name,
          description: 'Generated by Ariami Wrapped (${widget.report.periodLabel})',
        );
        await service.restorePlaylistSongs(created.id, ids);
        _toast('Saved "$name" (${ids.length} tracks)');
      }
    } catch (e) {
      _toast('Could not save playlist: $e');
    } finally {
      if (mounted) setState(() => _savingPlaylist = false);
    }
  }

  void _playRef(WrappedTrackRef ref) {
    if (!ref.isPlayable) return;
    unawaited(_soundtrack.previewTrack(null));
    final song = Song(
      id: ref.songId,
      title: ref.title,
      artist: ref.artist,
      album: ref.album,
      albumId: ref.albumId,
      genre: ref.genre,
      year: ref.year,
      duration: Duration.zero,
      filePath: '',
      fileSize: 0,
      modifiedTime: DateTime.now(),
    );
    unawaited(PlaybackManager().playSong(song));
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
    final cs = _stageScheme(palette);
    final aura = _auraColors(report);

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _handoffIfPlaying();
      },
      child: Scaffold(
        backgroundColor: palette.bgStart,
      body: Stack(
        children: [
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
                    Color.lerp(palette.bgStart, palette.bgEnd, 0.52)!,
                    palette.bgStart,
                  ],
                ),
              ),
              child: AnimatedBuilder(
                animation: _bgCtrl,
                builder: (_, __) => CustomPaint(
                  painter: _MobileCelebrationPainter(
                    palette: palette,
                    auraColors: aura,
                    t: _bgCtrl.value,
                  ),
                ),
              ),
            ),
          ),
          CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _buildHero(report, palette)),
              if (widget.loading)
                SliverToBoxAdapter(
                  child: LinearProgressIndicator(
                    minHeight: 3,
                    valueColor: AlwaysStoppedAnimation(palette.accent),
                  ),
                ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 44),
                sliver: SliverList(
                  delegate: SliverChildListDelegate(
                    !report.isEligible
                        ? [_buildIneligible(report, cs)]
                        : [
                            _buildPulseGrid(report, cs),
                            const SizedBox(height: 16),
                            _buildGenreSection(report, cs),
                            const SizedBox(height: 16),
                            if (report.seasons != null) ...[
                              _buildSeasonsSection(report, cs),
                              const SizedBox(height: 16),
                            ],
                            if (report.circadian != null) ...[
                              _buildCircadianSection(report, cs),
                              const SizedBox(height: 16),
                            ],
                            _buildTimeMachineSection(report, cs),
                            const SizedBox(height: 16),
                            _buildObsessionsSection(report, cs),
                          ],
                  ),
                ),
              ),
            ],
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _confettiCtrl,
                builder: (_, __) => _confettiCtrl.value <= 0 ||
                        _confettiCtrl.value >= 1
                    ? const SizedBox.shrink()
                    : CustomPaint(
                        painter: _MobileConfettiPainter(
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

  Widget _buildHero(WrappedReport report, WrappedPalette palette) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            palette.bgEnd.withValues(alpha: 0.7),
            palette.bgEnd.withValues(alpha: 0.18),
            Colors.transparent,
          ],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 14, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(4, 3, 9, 3),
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
                            width: 16,
                            height: 16,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'ARIAMI WRAPPED ${report.year ?? DateTime.now().year}',
                          style: WrappedType.heading(11, color: palette.onAccent),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: _triggerConfetti,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.celebration_rounded,
                        size: 20, color: palette.accent),
                  ),
                  IconButton(
                    onPressed: _closeWithHandoff,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close_rounded, color: palette.ink),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Live mobile palette theme switcher!
              Row(
                children: [
                  for (final p in WrappedPalettes.all)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _palette = p);
                        },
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
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '${report.periodLabel.toUpperCase()} · ARCHETYPE',
                style: WrappedType.kicker(palette.accent),
              ),
              const SizedBox(height: 4),
              Text(
                report.archetype.title.toUpperCase(),
                style: WrappedType.poster(48, color: palette.ink),
              ),
              const SizedBox(height: 6),
              Text(
                report.archetype.tagline,
                style: WrappedType.body(14, color: palette.mutedInk),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in report.archetype.traits)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: palette.cardSurface,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        t,
                        style: WrappedType.heading(12, color: palette.ink),
                      ),
                    ),
                ],
              ),
              if (report.isEligible) ...[
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: widget.onReplayStory,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accent,
                        foregroundColor: palette.onAccent,
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Replay Story'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => unawaited(showWrappedShareSheet(
                        context: context,
                        report: report,
                      )),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.ink.withValues(alpha: 0.4)),
                      ),
                      icon: const Icon(LucideIcons.share2, size: 15),
                      label: const Text('Share'),
                    ),
                    if (report.playableTopSongIds.isNotEmpty) ...[
                      OutlinedButton.icon(
                        onPressed: _playSurpriseGem,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: palette.ink,
                          side: BorderSide(
                            color: palette.ink.withValues(alpha: 0.4),
                          ),
                        ),
                        icon: const Icon(Icons.casino_rounded, size: 16),
                        label: const Text('Surprise Track'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _savingPlaylist ? null : _saveWrappedPlaylist,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: palette.ink,
                          side: BorderSide(
                            color: palette.ink.withValues(alpha: 0.4),
                          ),
                        ),
                        icon: _savingPlaylist
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.playlist_add_rounded, size: 17),
                        label: const Text('Save Playlist'),
                      ),
                    ],
                  ],
                ),
                if (_soundtrackTrack != null) ...[
                  const SizedBox(height: 12),
                  ListenableBuilder(
                    listenable: _soundtrack,
                    builder: (_, __) => Container(
                      padding: const EdgeInsets.fromLTRB(11, 4, 6, 4),
                      decoration: BoxDecoration(
                        color: palette.cardSurface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: palette.ink.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Row(
                        children: [
                          if (!_soundtrack.muted &&
                              _soundtrack.activeSongId != null)
                            WrappedEqBars(color: palette.accent, size: 13)
                          else
                            Icon(Icons.graphic_eq_rounded,
                                size: 15, color: palette.mutedInk),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${_soundtrackTrack!.title} — ${_soundtrackTrack!.artist}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: WrappedType.body(12, color: palette.ink),
                            ),
                          ),
                          IconButton(
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              _nextSoundtrack();
                            },
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 30,
                              minHeight: 30,
                            ),
                            icon: Icon(Icons.skip_next_rounded,
                                size: 18, color: palette.ink),
                          ),
                          IconButton(
                            onPressed: () =>
                                unawaited(_soundtrack.toggleMute()),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 30,
                              minHeight: 30,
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
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIneligible(WrappedReport report, ColorScheme cs) {
    final remaining =
        (report.minPlaysRequired - report.pulse.totalPlays).clamp(1, 999);
    return _Card(
      cs: cs,
      title: 'KEEP LISTENING',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${report.pulse.totalPlays} of ${report.minPlaysRequired} plays in ${report.periodLabel}. Play $remaining more tracks to unlock your full Genre & Era DNA.',
            style: WrappedType.body(13.5, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (report.pulse.totalPlays / report.minPlaysRequired)
                  .clamp(0.0, 1.0),
              minHeight: 8,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPulseGrid(WrappedReport report, ColorScheme cs) {
    final p = report.pulse;
    final items = [
      ('TIME', formatWrappedDuration(p.totalListenedMs)),
      ('PLAYS', '${p.totalPlays}'),
      ('ARTISTS', '${p.uniqueArtists}'),
      ('STREAK', '${p.longestStreakDays}d'),
    ];
    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(items[i].$1,
                          style: WrappedType.kicker(cs.onSurfaceVariant)),
                      const SizedBox(height: 4),
                      Text(items[i].$2,
                          style: WrappedType.poster(28, color: cs.onSurface)),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        if (p.biggestDay != null) ...[
          const SizedBox(height: 12),
          _Card(
            cs: cs,
            title: 'BIGGEST DAY',
            child: Row(
              children: [
                if (p.biggestDay!.topTrack != null) ...[
                  wrappedTrackArtwork(p.biggestDay!.topTrack!, size: 48, radius: 6),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${formatWrappedDate(p.biggestDay!.localDay)} · ${formatWrappedDuration(p.biggestDay!.listenedMs)}',
                        style: WrappedType.heading(15, color: cs.onSurface),
                      ),
                      if (p.biggestDay!.topGenre != null)
                        Text(
                          'Led by ${p.biggestDay!.topGenre}',
                          style: WrappedType.body(12.5, color: cs.onSurfaceVariant),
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

  Widget _buildGenreSection(WrappedReport report, ColorScheme cs) {
    final dna = report.genreDna;
    return _Card(
      cs: cs,
      title: 'GENRE DNA & CROSSOVERS',
      onShare: dna == null
          ? null
          : () => unawaited(showWrappedShareSheet(
                context: context,
                report: report,
                initialKind: WrappedShareCardKind.genreDna,
              )),
      child: dna == null
          ? Text(
              'Only ${(report.genreTagCoverage * 100).round()}% of played tracks carry genre tags. Add genre tags to unlock Genre DNA.',
              style: WrappedType.body(13, color: cs.onSurfaceVariant),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${dna.diversityTier} (${dna.diversityScore}/100) · ${dna.uniqueGenreCount} sub-genres',
                  style: WrappedType.heading(15, color: cs.onSurface),
                ),
                const SizedBox(height: 10),
                WrappedGenreDnaBar(families: dna.families, height: 18),
                const SizedBox(height: 12),
                for (final fam in dna.families.take(5))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: WrappedPalettes.genreColor(fam.name),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(fam.name,
                                  style: WrappedType.heading(14.5, color: cs.onSurface)),
                              if (fam.subGenres.isNotEmpty)
                                Text(
                                  fam.subGenres.join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: WrappedType.body(
                                    11.5,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text('${(fam.share * 100).round()}%',
                            style: WrappedType.heading(14, color: cs.onSurface)),
                      ],
                    ),
                  ),
                if (dna.crossovers.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text('SESSION CROSSOVERS',
                      style: WrappedType.kicker(cs.onSurfaceVariant)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in dna.crossovers.take(3))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${c.fromGenre} ↔ ${c.toGenre} (${c.transitions}×)',
                            style: WrappedType.heading(12.5, color: cs.onSurface),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildSeasonsSection(WrappedReport report, ColorScheme cs) {
    final seasons = report.seasons!;
    final activeKey = _selectedBucketKey ??
        seasons.buckets
            .where((b) => b.plays > 0)
            .fold<WrappedSeasonBucket?>(
              null,
              (best, b) =>
                  best == null || b.listenedMs > best.listenedMs ? b : best,
            )
            ?.key;
    final selected = seasons.buckets.where((b) => b.key == activeKey).firstOrNull;

    return _Card(
      cs: cs,
      title: report.scope == WrappedScope.allTime
          ? 'YEAR-BY-YEAR EVOLUTION'
          : 'MUSICAL SEASONS',
      onShare: () => unawaited(showWrappedShareSheet(
        context: context,
        report: report,
        initialKind: WrappedShareCardKind.seasons,
      )),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (seasons.headline != null) ...[
            Text(seasons.headline!,
                style: WrappedType.heading(15, color: cs.onSurface)),
            const SizedBox(height: 10),
          ],
          WrappedSeasonsRibbon(
            buckets: seasons.buckets,
            ink: cs.onSurface,
            mutedInk: cs.onSurfaceVariant,
            selectedKey: activeKey,
            onSelect: (b) => setState(() => _selectedBucketKey = b.key),
          ),
          if (selected != null && selected.plays > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  if (selected.signatureTrack != null) ...[
                    wrappedTrackArtwork(selected.signatureTrack!, size: 42),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${selected.label} · ${selected.topSubGenre ?? selected.topFamily ?? 'Mixed'}',
                          style: WrappedType.heading(14, color: cs.onSurface),
                        ),
                        if (selected.signatureTrack != null)
                          Text(
                            '${selected.signatureTrack!.title} — ${selected.signatureTrack!.artist}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WrappedType.body(12, color: cs.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  if (selected.signatureTrack?.isPlayable == true)
                    IconButton(
                      onPressed: () => _playRef(selected.signatureTrack!),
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

  Widget _buildCircadianSection(WrappedReport report, ColorScheme cs) {
    final circ = report.circadian!;
    return _Card(
      cs: cs,
      title: 'CIRCADIAN SOUNDTRACK',
      onShare: () => unawaited(showWrappedShareSheet(
        context: context,
        report: report,
        initialKind: WrappedShareCardKind.circadian,
      )),
      child: Column(
        children: [
          WrappedCircadianClock(
            circadian: circ,
            ink: cs.onSurface,
            mutedInk: cs.onSurfaceVariant,
          ),
          const SizedBox(height: 14),
          for (final w in circ.windows)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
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
                    width: 78,
                    child: Text(w.label,
                        style: WrappedType.heading(13, color: cs.onSurface)),
                  ),
                  Expanded(
                    child: Text(
                      w.topGenre ?? w.topArtist ?? '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: WrappedType.body(12.5, color: cs.onSurfaceVariant),
                    ),
                  ),
                  Text('${(w.share * 100).round()}%',
                      style: WrappedType.heading(13, color: cs.onSurface)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTimeMachineSection(WrappedReport report, ColorScheme cs) {
    final tm = report.timeMachine;
    return _Card(
      cs: cs,
      title: 'RELEASE-ERA TIME MACHINE',
      onShare: tm == null
          ? null
          : () => unawaited(showWrappedShareSheet(
                context: context,
                report: report,
                initialKind: WrappedShareCardKind.timeMachine,
              )),
      child: tm == null
          ? Text(
              'Only ${(report.yearTagCoverage * 100).round()}% of played tracks have album release years.',
              style: WrappedType.body(13, color: cs.onSurfaceVariant),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('${tm.medianYear}',
                        style: WrappedType.poster(48, color: cs.onSurface)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(tm.eraLabel,
                          style: WrappedType.heading(16, color: cs.onSurface)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                WrappedDecadeBars(
                  decades: tm.decades,
                  accent: const Color(0xFFFF9233),
                  ink: cs.onSurface,
                  mutedInk: cs.onSurfaceVariant,
                ),
              ],
            ),
    );
  }

  Widget _buildObsessionsSection(WrappedReport report, ColorScheme cs) {
    final obs = report.obsessions;
    return _Card(
      cs: cs,
      title: 'TOP TRACKS & RISERS',
      onShare: () => unawaited(showWrappedShareSheet(
        context: context,
        report: report,
        initialKind: WrappedShareCardKind.topPicks,
      )),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (obs.breakoutGenre != null || obs.breakoutArtist != null) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (obs.breakoutGenre != null)
                  Chip(
                    label: Text(
                      '${obs.breakoutGenre!.isNewDiscovery ? 'New Genre' : 'Rising Genre'}: ${obs.breakoutGenre!.name}',
                    ),
                  ),
                if (obs.breakoutArtist != null)
                  Chip(
                    label: Text(
                      '${obs.breakoutArtist!.isNewDiscovery ? 'Breakout' : 'Rising'}: ${obs.breakoutArtist!.name}',
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          for (var i = 0; i < obs.topSongs.take(10).length; i++)
            InkWell(
              onTap: obs.topSongs[i].isPlayable
                  ? () => _playRef(obs.topSongs[i])
                  : null,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text('${i + 1}',
                          style: WrappedType.poster(18, color: cs.onSurfaceVariant)),
                    ),
                    wrappedTrackArtwork(obs.topSongs[i], size: 38),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            obs.topSongs[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WrappedType.heading(14, color: cs.onSurface),
                          ),
                          Text(
                            obs.topSongs[i].artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: WrappedType.body(11.5, color: cs.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    Text('${obs.topSongs[i].plays}×',
                        style: WrappedType.heading(13, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({
    required this.cs,
    required this.title,
    required this.child,
    this.onShare,
  });

  final ColorScheme cs;
  final String title;
  final Widget child;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: WrappedType.kicker(cs.onSurfaceVariant)),
              const Spacer(),
              if (onShare != null)
                IconButton(
                  onPressed: onShare,
                  icon: Icon(LucideIcons.share2, size: 16, color: cs.primary),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _MobileCelebrationPainter extends CustomPainter {
  _MobileCelebrationPainter({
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
      size.shortestSide * 0.65,
      c1,
      0.22,
    );
    orb(
      Offset(
        size.width * (0.86 + 0.05 * math.sin(phase)),
        size.height * (0.58 + 0.06 * math.cos(phase)),
      ),
      size.shortestSide * 0.65,
      c2,
      0.2,
    );
    orb(
      Offset(
        size.width * (0.45 + 0.07 * math.cos(phase + 1.5)),
        size.height * (0.88 + 0.04 * math.sin(phase)),
      ),
      size.shortestSide * 0.6,
      c3,
      0.2,
    );
  }

  @override
  bool shouldRepaint(covariant _MobileCelebrationPainter old) =>
      old.t != t || old.palette.id != palette.id;
}

class _MobileConfettiPainter extends CustomPainter {
  _MobileConfettiPainter({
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
    for (var i = 0; i < 48; i++) {
      final startX = size.width * (0.08 + rng.nextDouble() * 0.84);
      final drift = (rng.nextDouble() - 0.5) * 140;
      final speed = 0.6 + rng.nextDouble() * 0.9;
      final x = startX + drift * progress;
      final y = -20 + (size.height * 0.85) * progress * speed;
      final rot = rng.nextDouble() * math.pi * 2 + progress * 9 * (i.isEven ? 1 : -1);
      final w = 5.5 + rng.nextDouble() * 5.0;
      final h = 3.5 + rng.nextDouble() * 3.5;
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
  bool shouldRepaint(covariant _MobileConfettiPainter old) =>
      old.progress != progress || old.seed != seed;
}
