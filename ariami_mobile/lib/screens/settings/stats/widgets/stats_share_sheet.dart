import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../../../services/api/connection_service.dart';
import '../../../../services/cache/cache_manager.dart';
import '../../../../utils/constants.dart';
import '../../../../utils/dynamic_theme_seed.dart';
import '../../../../widgets/common/mini_player_aware_bottom_sheet.dart';
import 'share_image_exporter.dart';
import 'stats_period_selector.dart';
import 'stats_share_card.dart';

Future<void> showStatsShareSheet({
  required BuildContext context,
  required StatsShareSnapshot snapshot,
  required int initialTabIndex,
}) =>
    showAriamiSheet<void>(
      context: context,
      child: _StatsShareSheetBody(snapshot: snapshot, initialTabIndex: initialTabIndex),
    );

class _StatsShareSheetBody extends StatefulWidget {
  const _StatsShareSheetBody({required this.snapshot, required this.initialTabIndex});

  final StatsShareSnapshot snapshot;
  final int initialTabIndex;

  @override
  State<_StatsShareSheetBody> createState() => _StatsShareSheetBodyState();
}

class _StatsShareSheetBodyState extends State<_StatsShareSheetBody> {
  static const _modes = [
    (StatsShareMode.tracks, 'Tracks'),
    (StatsShareMode.artists, 'Artists'),
    (StatsShareMode.albums, 'Albums'),
    (StatsShareMode.combined, 'All'),
  ];

  final _boundaryKey = GlobalKey();
  late StatsShareMode _mode;
  int _limit = 5;
  StatsShareThemeMode _themeMode = StatsShareThemeMode.cover;
  PlayerColors? _coverColors;
  String? _resolvedCoverKey;
  int _paletteSeq = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final preferred = switch (widget.initialTabIndex) {
      1 => StatsShareMode.artists,
      2 => StatsShareMode.albums,
      _ => StatsShareMode.tracks,
    };
    _mode = widget.snapshot.hasDataFor(preferred)
        ? preferred
        : StatsShareMode.values.firstWhere(widget.snapshot.hasDataFor, orElse: () => StatsShareMode.combined);
    unawaited(_resolveCoverPalette());
  }

  Future<void> _resolveCoverPalette() async {
    final identity = widget.snapshot.primaryArtworkFor(_mode);
    final coverKey = identity == null ? null : '${identity.cacheId}|${identity.artworkUrl}';
    if (coverKey == _resolvedCoverKey) return;
    _resolvedCoverKey = coverKey;
    final seq = ++_paletteSeq;
    if (identity == null) {
      if (mounted) setState(() => _coverColors = null);
      return;
    }

    PlayerColors? extracted;
    try {
      ImageProvider? provider;
      final cachedPath = await CacheManager()
          .getArtworkPathWithFallback('${identity.cacheId}_thumb', identity.cacheId);
      if (cachedPath != null && await File(cachedPath).exists()) {
        provider = FileImage(File(cachedPath));
      } else if (identity.artworkUrl != null && ConnectionService().isConnected) {
        final url = ConnectionService().resolveServerUrl(identity.artworkUrl);
        if (url != null && url.isNotEmpty) {
          provider = NetworkImage(url, headers: ConnectionService().authHeaders);
        }
      }
      if (provider != null) {
        final palette = await PaletteGenerator.fromImageProvider(
            provider, size: const Size(120, 120), maximumColorCount: 16);
        final swatches = palette.paletteColors
            .map((s) => (color: s.color, population: s.population))
            .toList();
        final seed = selectDynamicThemeSeed(swatches) ?? palette.dominantColor?.color;
        if (seed != null) {
          extracted = PlayerColors.fromSeed(seed, ambient: selectAmbientColors(swatches, seed));
        }
      }
    } catch (_) {}

    if (mounted && seq == _paletteSeq) setState(() => _coverColors = extracted);
  }

  Future<void> _export({required bool save}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final token = widget.snapshot.range.token
        .replaceAll(':', '_')
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    try {
      await exportBoundaryPng(
        context: context,
        boundaryKey: _boundaryKey,
        fileName: 'ariami_stats_${token}_${_mode.name}.png',
        save: save,
        savedMessage: 'Saved stats image',
        renderErrorMessage: 'Could not render stats image',
        failurePrefix: save ? 'Failed to save image' : 'Failed to share image',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const actionPad = EdgeInsets.symmetric(vertical: 12);
    final colors = switch (_themeMode) {
      StatsShareThemeMode.cover => _coverColors ?? PlayerColors.dark,
      StatsShareThemeMode.dark => PlayerColors.dark,
      StatsShareThemeMode.light => PlayerColors.light,
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AriamiSheetHeader(
          title: 'Export stats card',
          subtitle: 'Tap card to switch theme',
          trailing: _mode == StatsShareMode.combined
              ? null
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _limit = _limit == 5 ? 10 : 5),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                      border: Border.all(color: context.colors.border),
                    ),
                    child: Text('Top $_limit',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600, color: cs.onSurface, fontFeatures: AppTheme.tabular)),
                  ),
                ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  for (final (mode, label) in _modes)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: StatsSegmentChip(
                          label: label,
                          selected: _mode == mode,
                          enabled: widget.snapshot.hasDataFor(mode),
                          onTap: () {
                            setState(() => _mode = mode);
                            unawaited(_resolveCoverPalette());
                          },
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              GestureDetector(
                onTap: () => setState(() {
                  _themeMode = StatsShareThemeMode
                      .values[(_themeMode.index + 1) % StatsShareThemeMode.values.length];
                }),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: RepaintBoundary(
                      key: _boundaryKey,
                      child: StatsShareCard(
                        snapshot: widget.snapshot,
                        mode: _mode,
                        limit: _mode == StatsShareMode.combined ? 5 : _limit,
                        colors: colors,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          padding: actionPad, side: BorderSide(color: context.colors.border)),
                      onPressed: _busy ? null : () => _export(save: true),
                      icon: const Icon(LucideIcons.download, size: 17),
                      label: const Text('Save image'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          padding: actionPad, backgroundColor: cs.primary, foregroundColor: cs.onPrimary),
                      onPressed: _busy ? null : () => _export(save: false),
                      icon: const Icon(LucideIcons.share2, size: 17),
                      label: const Text('Share'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
