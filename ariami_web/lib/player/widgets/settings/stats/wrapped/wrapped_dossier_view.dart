import 'dart:async';

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../models/player_models.dart';
import '../../../../services/audio_controller.dart';
import '../../../../services/library_controller.dart';
import '../../../../services/player_api_client.dart';
import '../../../../theme/player_theme.dart';
import '../../../artwork.dart';
import 'wrapped_charts.dart';
import 'wrapped_palettes.dart';
import 'wrapped_share_cards.dart';
import 'wrapped_share_dialog.dart';

/// Interactive Deep-Dive Dossier landed on after the Story reveal (or opened
/// directly via "Skip to Dossier").
class WrappedDossierView extends StatefulWidget {
  const WrappedDossierView({
    super.key,
    required this.report,
    required this.yearsSummary,
    required this.client,
    required this.loading,
    required this.onSelectPeriod,
    required this.onToggleIncludeImported,
    required this.onReplayStory,
    required this.onClose,
  });

  final WrappedReport report;
  final WrappedYearsSummary yearsSummary;
  final PlayerApiClient? client;
  final bool loading;
  final void Function(WrappedScope scope, int? year) onSelectPeriod;
  final ValueChanged<bool> onToggleIncludeImported;
  final VoidCallback onReplayStory;
  final VoidCallback onClose;

  @override
  State<WrappedDossierView> createState() => _WrappedDossierViewState();
}

class _WrappedDossierViewState extends State<WrappedDossierView> {
  String? _selectedBucketKey;
  bool _savingPlaylist = false;

  @override
  void didUpdateWidget(covariant WrappedDossierView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.report != widget.report) {
      _selectedBucketKey = null;
    }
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
        _toast('Updated "$name" (${ids.length} tracks)');
      } else {
        await library.createPlaylist(name, initialSongIds: ids);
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
    final library = context.read<LibraryController>();
    final track = library.songById(ref.songId);
    if (track == null) return;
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
    final palette = WrappedPalettes.byId(report.archetype.paletteId);
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.base,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: _buildHeroHeader(context, report, palette),
          ),
          if (widget.loading)
            const SliverToBoxAdapter(
              child: LinearProgressIndicator(minHeight: 3),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(32, 24, 32, 48),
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
                            _buildGenreSection(report, colors),
                            const SizedBox(height: 20),
                            _buildSeasonsSection(report, colors),
                            const SizedBox(height: 20),
                            LayoutBuilder(
                              builder: (context, c) {
                                final wide = c.maxWidth >= 820;
                                final circadian = _buildCircadianSection(report, colors);
                                final era = _buildTimeMachineSection(report, colors);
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
    );
  }

  Widget _buildHeroHeader(
    BuildContext context,
    WrappedReport report,
    WrappedPalette palette,
  ) {
    return Container(
      decoration: BoxDecoration(gradient: palette.gradient),
      padding: const EdgeInsets.fromLTRB(32, 22, 32, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1060),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: palette.accent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      'ARIAMI WRAPPED',
                      style: WrappedType.heading(12, color: palette.onAccent),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final yr in widget.yearsSummary.availableYears)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: _PeriodChip(
                                label: '$yr',
                                selected: report.scope == WrappedScope.year &&
                                    report.year == yr,
                                palette: palette,
                                onTap: () => widget.onSelectPeriod(
                                  WrappedScope.year,
                                  yr,
                                ),
                              ),
                            ),
                          _PeriodChip(
                            label: 'All-Time DNA',
                            selected: report.scope == WrappedScope.allTime,
                            palette: palette,
                            onTap: () => widget.onSelectPeriod(
                              WrappedScope.allTime,
                              null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (report.hasSpotifyImport) ...[
                    const SizedBox(width: 8),
                    _PeriodChip(
                      label: report.includeImported
                          ? 'All History'
                          : 'Ariami Only',
                      selected: !report.includeImported,
                      palette: palette,
                      onTap: () =>
                          widget.onToggleIncludeImported(!report.includeImported),
                    ),
                  ],
                  const SizedBox(width: 10),
                  IconButton(
                    onPressed: widget.onClose,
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
                      )),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.ink.withValues(alpha: 0.35)),
                      ),
                      icon: const Icon(Icons.ios_share_rounded, size: 16),
                      label: const Text('Share Cards'),
                    ),
                  if (report.isEligible && report.playableTopSongIds.isNotEmpty)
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
              ),
            ],
          ),
        ),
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
      ('PLAYS', '${p.totalPlays}'),
      ('ARTISTS', '${p.uniqueArtists}'),
      ('ALBUMS', '${p.uniqueAlbums}'),
      ('ACTIVE DAYS', '${p.activeDays}'),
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
                    Text(
                      value,
                      style: WrappedType.poster(34, color: colors.textPrimary),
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

class _PeriodChip extends StatelessWidget {
  const _PeriodChip({
    required this.label,
    required this.selected,
    required this.palette,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final WrappedPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? palette.ink : palette.cardSurface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: palette.ink.withValues(alpha: 0.28)),
          ),
          child: Text(
            label,
            style: WrappedType.heading(
              12.5,
              color: selected ? palette.bgStart : palette.ink,
            ),
          ),
        ),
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
