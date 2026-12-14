import 'dart:async';
import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../services/playback_manager.dart';
import '../../../../services/playlist_service.dart';
import 'wrapped_charts.dart';
import 'wrapped_entry_banner.dart';
import 'wrapped_extra_games.dart';
import 'wrapped_interactive_slides.dart';
import 'wrapped_palettes.dart';
import 'wrapped_preview_audio.dart';
import 'wrapped_share_cards.dart';
import 'wrapped_share_sheet.dart';
import 'wrapped_ui.dart';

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
    with SingleTickerProviderStateMixin {
  String? _selectedBucketKey;
  bool _savingPlaylist = false;
  bool _handedOff = false;
  late WrappedPalette _palette;
  late final WrappedSoundtrackDj _dj;
  final _soundtrack = WrappedPreviewAudio();
  WrappedTrackRef? _soundtrackTrack;
  late final AnimationController _confettiCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  );
  int _confettiSeed = 1;
  final _rng = math.Random();

  @override
  void initState() {
    super.initState();
    _palette = WrappedPalettes.byId(widget.report.archetype.paletteId);
    _dj = WrappedSoundtrackDj(widget.report);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _triggerConfetti();
      if (widget.report.isEligible) {
        _pickTop10Soundtrack();
        final year = widget.report.year ?? DateTime.now().year;
        unawaited(WrappedSeenState.instance.markSeen(year));
        unawaited(_autoSaveWrappedPlaylistIfNeeded(year));
      }
    });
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
    _confettiCtrl.dispose();
    super.dispose();
  }

  void _pickTop10Soundtrack({bool excludeCurrent = false}) {
    final top10 = widget.report.obsessions.topSongs
        .take(10)
        .where((s) => s.isPlayable && (!excludeCurrent || s.songId != _soundtrackTrack?.songId))
        .toList();
    final track = top10.isNotEmpty ? top10[_rng.nextInt(top10.length)] : _dj.nextAny();
    if (track == null) return;
    setState(() => _soundtrackTrack = track);
    unawaited(_soundtrack.previewTrack(track.songId, startFromBeginning: true));
  }

  void _handoffIfPlaying() {
    if (_handedOff) return;
    final active = _soundtrackTrack;
    if (active != null && active.isPlayable && !_soundtrack.muted && _soundtrack.activeSongId != null) {
      _handedOff = true;
      final pos = _soundtrack.position;
      unawaited(_soundtrack.previewTrack(null));
      unawaited(PlaybackManager().playNowKeepingQueue(
        wrappedTrackToSong(active),
        startPosition: pos > const Duration(seconds: 1) ? pos : null,
      ));
    }
  }

  void _triggerConfetti() {
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) return;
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
    unawaited(_soundtrack.previewTrack(pick.songId, startFromBeginning: true, unmute: true));
    _triggerConfetti();
    _toast('Now spinning "${pick.title}" — ${pick.artist} (${pick.plays}×)');
  }

  ColorScheme _stageScheme(WrappedPalette p) {
    final isLight = p.id == 'paper';
    return (isLight ? const ColorScheme.light() : const ColorScheme.dark()).copyWith(
      surface: p.bgStart,
      surfaceContainerHigh: isLight ? Colors.white.withValues(alpha: 0.56) : Colors.black.withValues(alpha: 0.30),
      surfaceContainerHighest: isLight ? Colors.black.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.09),
      onSurface: p.ink,
      onSurfaceVariant: p.mutedInk,
      primary: p.accent,
      onPrimary: p.onAccent,
      outlineVariant: p.ink.withValues(alpha: 0.18),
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
    final playable = widget.report.obsessions.topSongs
        .where((s) => s.isPlayable && s.songId.isNotEmpty)
        .toList();
    if (playable.isEmpty) {
      if (!isAuto) _toast('No playable library tracks found for this period.');
      return false;
    }
    final ids = [for (final s in playable) s.songId];
    final songAlbumIds = {
      for (final s in playable)
        if (s.albumId != null && s.albumId!.isNotEmpty) s.songId: s.albumId!,
    };
    final songTitles = {for (final s in playable) s.songId: s.title};
    final songArtists = {for (final s in playable) s.songId: s.artist};
    setState(() => _savingPlaylist = true);
    try {
      final service = PlaylistService();
      await service.loadPlaylists();
      final name = widget.report.playlistName;
      final existing =
          service.playlists.where((p) => p.name.toLowerCase() == name.toLowerCase()).firstOrNull;
      final target = existing ??
          await service.createPlaylist(
            name: name,
            description: 'Generated by Ariami Wrapped (${widget.report.periodLabel})',
          );
      await service.restorePlaylistSongs(
        target.id,
        ids,
        songAlbumIds: songAlbumIds,
        songTitles: songTitles,
        songArtists: songArtists,
      );
      if (!isAuto) {
        _toast('${existing != null ? 'Updated' : 'Saved'} "$name" (${ids.length} tracks)');
      } else if (existing == null) {
        _toast('Added "$name" to your playlists · Revisit Wrapped anytime in Stats');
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
    unawaited(_soundtrack.previewTrack(null));
    unawaited(PlaybackManager().playSong(wrappedTrackToSong(ref)));
  }

  void _openShare([WrappedShareCardKind kind = WrappedShareCardKind.topPicks]) => unawaited(
      showWrappedShareSheet(context: context, report: widget.report, initialKind: kind));

  void _toast(String msg) {
    if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _card(ColorScheme cs, String title, Widget child, {VoidCallback? onShare}) => wrappedBox(
        color: cs.surfaceContainerHigh,
        padding: const EdgeInsets.all(16),
        radius: 12,
        borderColor: cs.outlineVariant,
        child: wrappedCol([
          Row(
            children: [
              Text(title, style: WrappedType.kicker(cs.onSurfaceVariant)),
              const Spacer(),
              if (onShare != null)
                wrappedIconBtn(LucideIcons.share2, onShare, color: cs.primary, size: 16),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final palette = _palette;
    final cs = _stageScheme(palette);
    final aura = wrappedAuraColors(report, palette);

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _handoffIfPlaying();
      },
      child: Scaffold(
        backgroundColor: palette.bgStart,
        body: Stack(
          children: [
            Positioned.fill(
              child: WrappedAmbientBackdrop(
                palette: palette,
                auraColors: aura,
                celebrationMode: true,
                child: const SizedBox.expand(),
              ),
            ),
            CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: _buildHero(report, palette)),
                if (widget.loading)
                  SliverToBoxAdapter(
                    child: LinearProgressIndicator(
                        minHeight: 3, valueColor: AlwaysStoppedAnimation(palette.accent)),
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
                  builder: (_, __) => _confettiCtrl.value <= 0 || _confettiCtrl.value >= 1
                      ? const SizedBox.shrink()
                      : CustomPaint(
                          painter: _MobileConfettiPainter(
                            progress: _confettiCtrl.value,
                            seed: _confettiSeed,
                            colors: [palette.accent, palette.secondary, ...aura, palette.ink],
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

  Widget _buildHero(WrappedReport report, WrappedPalette p) {
    final outlineStyle = OutlinedButton.styleFrom(
      foregroundColor: p.ink,
      side: BorderSide(color: p.ink.withValues(alpha: 0.4)),
    );

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.bgEnd.withValues(alpha: 0.7), p.bgEnd.withValues(alpha: 0.18), Colors.transparent],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 14, 18),
          child: wrappedCol([
            Row(
              children: [
                wrappedBrandTag('ARIAMI WRAPPED ${report.year ?? DateTime.now().year}', p, fontSize: 11),
                const Spacer(),
                wrappedIconBtn(Icons.celebration_rounded, _triggerConfetti, color: p.accent, size: 20),
                wrappedIconBtn(Icons.close_rounded, () {
                  _handoffIfPlaying();
                  widget.onClose();
                }, color: p.ink),
              ],
            ),
            const SizedBox(height: 10),
            wrappedPaletteDots(
              selected: _palette,
              onSelect: (next) => setState(() => _palette = next),
              selectedBorder: p.accent,
              unselectedBorder: p.ink.withValues(alpha: 0.35),
              baseSize: 20,
              selectedSize: 24,
            ),
            const SizedBox(height: 14),
            wrappedArchetypeHeader(
              report.archetype,
              p,
              kicker: Text('${report.periodLabel.toUpperCase()} · ARCHETYPE',
                  style: WrappedType.kicker(p.accent)),
              titleSize: 48,
              bodySize: 14,
              traitFontSize: 12,
              traitBorder: false,
            ),
            if (report.isEligible) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: widget.onReplayStory,
                    style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: p.onAccent),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('Replay Story'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _openShare,
                    style: outlineStyle,
                    icon: const Icon(LucideIcons.share2, size: 15),
                    label: const Text('Share'),
                  ),
                  if (report.playableTopSongIds.isNotEmpty) ...[
                    OutlinedButton.icon(
                      onPressed: _playSurpriseGem,
                      style: outlineStyle,
                      icon: const Icon(Icons.casino_rounded, size: 16),
                      label: const Text('Surprise Track'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _savingPlaylist ? null : _saveWrappedPlaylist,
                      style: outlineStyle,
                      icon: _savingPlaylist
                          ? const SizedBox(
                              width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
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
                  builder: (_, __) => wrappedBox(
                    color: p.cardSurface,
                    radius: 999,
                    padding: const EdgeInsets.fromLTRB(11, 4, 6, 4),
                    borderColor: p.ink.withValues(alpha: 0.22),
                    child: Row(
                      children: [
                        if (!_soundtrack.muted && _soundtrack.activeSongId != null)
                          WrappedEqBars(color: p.accent, size: 13)
                        else
                          Icon(Icons.graphic_eq_rounded, size: 15, color: p.mutedInk),
                        const SizedBox(width: 8),
                        Expanded(
                          child: wrappedEllipsis(
                            '${_soundtrackTrack!.title} — ${_soundtrackTrack!.artist}',
                            WrappedType.body(12, color: p.ink),
                          ),
                        ),
                        wrappedIconBtn(Icons.skip_next_rounded, () {
                          HapticFeedback.selectionClick();
                          _pickTop10Soundtrack(excludeCurrent: true);
                        }, color: p.ink, size: 18, tight: true),
                        wrappedIconBtn(
                          _soundtrack.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                          () => unawaited(_soundtrack.toggleMute()),
                          color: p.accent,
                          size: 17,
                          tight: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ]),
        ),
      ),
    );
  }

  Widget _buildIneligible(WrappedReport report, ColorScheme cs) {
    final remaining = (report.minPlaysRequired - report.pulse.totalPlays).clamp(1, 999);
    return _card(
      cs,
      'KEEP LISTENING',
      wrappedCol([
        Text(
          '${report.pulse.totalPlays} of ${report.minPlaysRequired} plays in ${report.periodLabel}. Play $remaining more tracks to unlock your full Genre & Era DNA.',
          style: WrappedType.body(13.5, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (report.pulse.totalPlays / report.minPlaysRequired).clamp(0.0, 1.0),
            minHeight: 8,
          ),
        ),
      ]),
    );
  }

  Widget _buildPulseGrid(WrappedReport report, ColorScheme cs) {
    final p = report.pulse;
    final items = [
      ('TIME', formatWrappedDuration(p.totalListenedMs)),
      ('PLAYS', formatWrappedNumber(p.totalPlays)),
      ('ARTISTS', formatWrappedNumber(p.uniqueArtists)),
      ('STREAK', '${p.longestStreakDays}d'),
    ];
    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: wrappedBox(
                  color: cs.surfaceContainerHigh,
                  fullWidth: false,
                  child: wrappedCol([
                    Text(items[i].$1, style: WrappedType.kicker(cs.onSurfaceVariant)),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(items[i].$2, style: WrappedType.poster(28, color: cs.onSurface)),
                    ),
                  ]),
                ),
              ),
            ],
          ],
        ),
        if (p.biggestDay != null) ...[
          const SizedBox(height: 12),
          _card(
            cs,
            'BIGGEST DAY',
            Row(
              children: [
                if (p.biggestDay!.topTrack != null) ...[
                  wrappedTrackArtwork(p.biggestDay!.topTrack!, size: 48, radius: 6),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: wrappedCol([
                    Text(
                      '${formatWrappedDate(p.biggestDay!.localDay)} · ${formatWrappedDuration(p.biggestDay!.listenedMs)}',
                      style: WrappedType.heading(15, color: cs.onSurface),
                    ),
                    if (p.biggestDay!.topGenre != null)
                      Text('Led by ${p.biggestDay!.topGenre}',
                          style: WrappedType.body(12.5, color: cs.onSurfaceVariant)),
                  ]),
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
    return _card(
      cs,
      'GENRE DNA & CROSSOVERS',
      dna == null
          ? Text(
              'Only ${(report.genreTagCoverage * 100).round()}% of played tracks carry genre tags. Add genre tags to unlock Genre DNA.',
              style: WrappedType.body(13, color: cs.onSurfaceVariant),
            )
          : wrappedCol([
              Text('${dna.diversityTier} (${dna.diversityScore}/100) · ${dna.uniqueGenreCount} sub-genres',
                  style: WrappedType.heading(15, color: cs.onSurface)),
              const SizedBox(height: 10),
              WrappedGenreDnaBar(families: dna.families, height: 18),
              const SizedBox(height: 12),
              for (final fam in dna.families.take(5))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      wrappedDot(WrappedPalettes.genreColor(fam.name), size: 9),
                      const SizedBox(width: 8),
                      Expanded(
                        child: wrappedCol([
                          Text(fam.name, style: WrappedType.heading(14.5, color: cs.onSurface)),
                          if (fam.subGenres.isNotEmpty)
                            wrappedEllipsis(fam.subGenres.join(' · '),
                                WrappedType.body(11.5, color: cs.onSurfaceVariant)),
                        ]),
                      ),
                      Text('${(fam.share * 100).round()}%',
                          style: WrappedType.heading(14, color: cs.onSurface)),
                    ],
                  ),
                ),
              if (dna.crossovers.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('SESSION CROSSOVERS', style: WrappedType.kicker(cs.onSurfaceVariant)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in dna.crossovers.take(3))
                      wrappedBox(
                        color: cs.surfaceContainerHighest,
                        fullWidth: false,
                        radius: 8,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Text('${c.fromGenre} ↔ ${c.toGenre} (${c.transitions}×)',
                            style: WrappedType.heading(12.5, color: cs.onSurface)),
                      ),
                  ],
                ),
              ],
            ]),
      onShare: dna == null ? null : () => _openShare(WrappedShareCardKind.genreDna),
    );
  }

  Widget _buildSeasonsSection(WrappedReport report, ColorScheme cs) {
    final seasons = report.seasons!;
    final activeKey = _selectedBucketKey ??
        seasons.buckets
            .where((b) => b.plays > 0)
            .fold<WrappedSeasonBucket?>(
              null,
              (best, b) => best == null || b.listenedMs > best.listenedMs ? b : best,
            )
            ?.key;
    final selected = seasons.buckets.where((b) => b.key == activeKey).firstOrNull;

    return _card(
      cs,
      report.scope == WrappedScope.allTime ? 'YEAR-BY-YEAR EVOLUTION' : 'MUSICAL SEASONS',
      wrappedCol([
        if (seasons.headline != null) ...[
          Text(seasons.headline!, style: WrappedType.heading(15, color: cs.onSurface)),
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
          wrappedBox(
            color: cs.surfaceContainerHighest,
            padding: const EdgeInsets.all(10),
            radius: 8,
            child: Row(
              children: [
                if (selected.signatureTrack != null) ...[
                  wrappedTrackArtwork(selected.signatureTrack!, size: 42),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: wrappedCol([
                    Text('${selected.label} · ${selected.topSubGenre ?? selected.topFamily ?? 'Mixed'}',
                        style: WrappedType.heading(14, color: cs.onSurface)),
                    if (selected.signatureTrack != null)
                      wrappedEllipsis(
                        '${selected.signatureTrack!.title} — ${selected.signatureTrack!.artist}',
                        WrappedType.body(12, color: cs.onSurfaceVariant),
                      ),
                  ]),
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
      ]),
      onShare: () => _openShare(WrappedShareCardKind.seasons),
    );
  }

  Widget _buildCircadianSection(WrappedReport report, ColorScheme cs) => _card(
        cs,
        'CIRCADIAN SOUNDTRACK',
        Column(
          children: [
            WrappedCircadianClock(
                circadian: report.circadian!, ink: cs.onSurface, mutedInk: cs.onSurfaceVariant),
            const SizedBox(height: 14),
            wrappedCircadianRows(
              report.circadian!.windows,
              labelColor: cs.onSurface,
              valueColor: cs.onSurfaceVariant,
              pctColor: cs.onSurface,
              showDot: true,
              bodyValueStyle: true,
            ),
          ],
        ),
        onShare: () => _openShare(WrappedShareCardKind.circadian),
      );

  Widget _buildTimeMachineSection(WrappedReport report, ColorScheme cs) {
    final tm = report.timeMachine;
    return _card(
      cs,
      'RELEASE-ERA TIME MACHINE',
      tm == null
          ? Text(
              'Only ${(report.yearTagCoverage * 100).round()}% of played tracks have album release years.',
              style: WrappedType.body(13, color: cs.onSurfaceVariant),
            )
          : wrappedTimeMachineBlock(
              tm,
              yearColor: cs.onSurface,
              eraColor: cs.onSurface,
              accent: const Color(0xFFFF9233),
              ink: cs.onSurface,
              mutedInk: cs.onSurfaceVariant,
            ),
      onShare: tm == null ? null : () => _openShare(WrappedShareCardKind.timeMachine),
    );
  }

  Widget _buildObsessionsSection(WrappedReport report, ColorScheme cs) {
    final obs = report.obsessions;
    final topSongs = obs.topSongs.take(10).toList();
    return _card(
      cs,
      'TOP TRACKS & RISERS',
      wrappedCol([
        if (obs.breakoutGenre != null || obs.breakoutArtist != null) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (obs.breakoutGenre != null)
                Chip(label: Text('${obs.breakoutGenre!.isNewDiscovery ? 'New Genre' : 'Rising Genre'}: ${obs.breakoutGenre!.name}')),
              if (obs.breakoutArtist != null)
                Chip(label: Text('${obs.breakoutArtist!.isNewDiscovery ? 'Breakout' : 'Rising'}: ${obs.breakoutArtist!.name}')),
            ],
          ),
          const SizedBox(height: 10),
        ],
        for (var i = 0; i < topSongs.length; i++)
          InkWell(
            onTap: topSongs[i].isPlayable ? () => _playRef(topSongs[i]) : null,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: wrappedTrackRow(
                topSongs[i],
                titleColor: cs.onSurface,
                subtitleColor: cs.onSurfaceVariant,
                artSize: 38,
                artRadius: 4,
                leading: SizedBox(
                  width: 24,
                  child: Text('${i + 1}', style: WrappedType.poster(18, color: cs.onSurfaceVariant)),
                ),
                trailing: Text('${topSongs[i].plays}×',
                    style: WrappedType.heading(13, color: cs.onSurfaceVariant)),
              ),
            ),
          ),
      ]),
      onShare: () => _openShare(WrappedShareCardKind.topPicks),
    );
  }
}

class _MobileConfettiPainter extends CustomPainter {
  _MobileConfettiPainter({required this.progress, required this.seed, required this.colors});

  final double progress;
  final int seed;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(seed);
    final fade = (1.0 - Curves.easeIn.transform(progress)).clamp(0.0, 1.0);
    for (var i = 0; i < 48; i++) {
      final x = size.width * (0.08 + rng.nextDouble() * 0.84) + (rng.nextDouble() - 0.5) * 140 * progress;
      final y = -20 + size.height * 0.85 * progress * (0.6 + rng.nextDouble() * 0.9);
      final rot = rng.nextDouble() * math.pi * 2 + progress * 9 * (i.isEven ? 1 : -1);
      final w = 5.5 + rng.nextDouble() * 5.0;
      final h = 3.5 + rng.nextDouble() * 3.5;

      canvas
        ..save()
        ..translate(x, y)
        ..rotate(rot)
        ..drawRRect(
          RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: h), const Radius.circular(2)),
          Paint()..color = colors[i % colors.length].withValues(alpha: fade * 0.9),
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(covariant _MobileConfettiPainter old) =>
      old.progress != progress || old.seed != seed;
}
