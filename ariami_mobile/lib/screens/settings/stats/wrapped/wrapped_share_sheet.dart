import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../widgets/share_image_exporter.dart';
import 'wrapped_palettes.dart';
import 'wrapped_share_cards.dart';
import 'wrapped_ui.dart';

Future<void> showWrappedShareSheet({
  required BuildContext context,
  required WrappedReport report,
  WrappedShareCardKind initialKind = WrappedShareCardKind.topPicks,
}) =>
    showAriamiSheet<void>(
      context: context,
      child: _WrappedShareSheetBody(report: report, initialKind: initialKind),
    );

class _WrappedShareSheetBody extends StatefulWidget {
  const _WrappedShareSheetBody({required this.report, required this.initialKind});

  final WrappedReport report;
  final WrappedShareCardKind initialKind;

  @override
  State<_WrappedShareSheetBody> createState() => _WrappedShareSheetBodyState();
}

class _WrappedShareSheetBodyState extends State<_WrappedShareSheetBody> {
  final _boundaryKey = GlobalKey();
  late WrappedShareCardKind _kind;
  late WrappedPalette _palette;
  bool _storyFormat = true;
  bool _busy = false;

  List<WrappedShareCardKind> get _kinds => [
        WrappedShareCardKind.topPicks,
        if (widget.report.obsessions.topArtists.isNotEmpty) WrappedShareCardKind.festival,
        if (widget.report.obsessions.topSongs.isNotEmpty) WrappedShareCardKind.receipt,
        WrappedShareCardKind.archetype,
        if (widget.report.genreDna != null) WrappedShareCardKind.genreDna,
        if (widget.report.seasons != null) WrappedShareCardKind.seasons,
        if (widget.report.circadian != null) WrappedShareCardKind.circadian,
        if (widget.report.timeMachine != null) WrappedShareCardKind.timeMachine,
      ];

  @override
  void initState() {
    super.initState();
    _kind = _kinds.contains(widget.initialKind) ? widget.initialKind : _kinds.first;
    _palette = WrappedPalettes.byId(widget.report.archetype.paletteId);
  }

  Future<void> _export({required bool save}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final token = widget.report.periodLabel.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    try {
      await exportBoundaryPng(
        context: context,
        boundaryKey: _boundaryKey,
        fileName: 'ariami_wrapped_${token}_${_kind.name}${_storyFormat ? '_story' : ''}.png',
        save: save,
        savedMessage: 'Saved Wrapped poster',
        failurePrefix: save ? 'Save failed' : 'Share failed',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AriamiSheetHeader(
          title: 'Share Wrapped Cards',
          subtitle: 'Pick a chapter card & festival palette',
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final k in _kinds)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(k.label),
                    selected: _kind == k,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              wrappedPaletteDots(
                selected: _palette,
                onSelect: (p) => setState(() => _palette = p),
                selectedBorder: cs.onSurface,
                unselectedBorder: cs.outlineVariant,
              ),
              const Spacer(),
              ChoiceChip(
                label: Text(_storyFormat ? 'Story 9:16' : 'Poster'),
                selected: _storyFormat,
                visualDensity: VisualDensity.compact,
                onSelected: (v) => setState(() => _storyFormat = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Flexible(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: RepaintBoundary(
                  key: _boundaryKey,
                  child: WrappedShareCard(
                    report: widget.report,
                    kind: _kind,
                    palette: _palette,
                    storyFormat: _storyFormat,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _export(save: true),
                  icon: const Icon(LucideIcons.download, size: 16),
                  label: const Text('Save PNG'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : () => _export(save: false),
                  icon: const Icon(LucideIcons.share2, size: 16),
                  label: const Text('Share'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
