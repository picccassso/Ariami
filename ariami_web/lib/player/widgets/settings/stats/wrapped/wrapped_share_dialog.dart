import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../services/player_api_client.dart';
import '../../../../services/player_host.dart';
import '../../../../theme/player_theme.dart';
import 'wrapped_palettes.dart';
import 'wrapped_share_cards.dart';

Future<void> showWrappedShareDialog({
  required BuildContext context,
  required WrappedReport report,
  required PlayerApiClient? client,
  WrappedShareCardKind initialKind = WrappedShareCardKind.topPicks,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final handler = maybeReadHost(context)?.statsShareHandler;
  final themeData = Theme.of(context);
  return showDialog<void>(
    context: context,
    builder: (_) => Theme(
      data: themeData,
      child: _WrappedShareDialog(
        report: report,
        client: client,
        initialKind: initialKind,
        messenger: messenger,
        shareHandler: handler,
      ),
    ),
  );
}

class _WrappedShareDialog extends StatefulWidget {
  const _WrappedShareDialog({
    required this.report,
    required this.client,
    required this.initialKind,
    this.messenger,
    this.shareHandler,
  });

  final WrappedReport report;
  final PlayerApiClient? client;
  final WrappedShareCardKind initialKind;
  final ScaffoldMessengerState? messenger;
  final StatsShareHandler? shareHandler;

  @override
  State<_WrappedShareDialog> createState() => _WrappedShareDialogState();
}

class _WrappedShareDialogState extends State<_WrappedShareDialog> {
  final GlobalKey _boundaryKey = GlobalKey();
  final GlobalKey _shareBtnKey = GlobalKey();
  late WrappedShareCardKind _kind;
  late WrappedPalette _palette;
  bool _storyFormat = false;
  bool _busy = false;

  List<WrappedShareCardKind> get _availableKinds => [
        WrappedShareCardKind.topPicks,
        if (widget.report.obsessions.topArtists.isNotEmpty)
          WrappedShareCardKind.festival,
        if (widget.report.obsessions.topSongs.isNotEmpty)
          WrappedShareCardKind.receipt,
        WrappedShareCardKind.archetype,
        if (widget.report.genreDna != null) WrappedShareCardKind.genreDna,
        if (widget.report.seasons != null) WrappedShareCardKind.seasons,
        if (widget.report.circadian != null) WrappedShareCardKind.circadian,
        if (widget.report.timeMachine != null) WrappedShareCardKind.timeMachine,
      ];

  @override
  void initState() {
    super.initState();
    final kinds = _availableKinds;
    _kind = kinds.contains(widget.initialKind) ? widget.initialKind : kinds.first;
    _palette = WrappedPalettes.byId(widget.report.archetype.paletteId);
  }

  String _filename() {
    final token = widget.report.periodLabel
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final suffix = _storyFormat ? '_story' : '';
    return 'ariami_wrapped_${token}_${_kind.name}$suffix.png';
  }

  Future<Uint8List?> _capturePng() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return null;
    final boundary = _boundaryKey.currentContext?.findRenderObject()
        as RenderRepaintBoundary?;
    if (boundary == null || !boundary.hasSize) return null;
    final image = await boundary.toImage(pixelRatio: 3.0);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return bytes?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    (widget.messenger ?? ScaffoldMessenger.maybeOf(context))
        ?.showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _runAction(Future<void> Function(Uint8List png) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await _capturePng();
      if (png == null) {
        _toast('Could not render poster image');
        return;
      }
      await action(png);
    } catch (e) {
      _toast('Export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final handler = widget.shareHandler;
    final screenH = MediaQuery.sizeOf(context).height;
    final maxH = (screenH * 0.90).clamp(520.0, 840.0);

    return Dialog(
      backgroundColor: colors.popover,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PlayerTheme.panelRadius),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                children: [
                  Text(
                    'Share Wrapped Cards',
                    style: PlayerTheme.heading(18, color: colors.textPrimary),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final k in _availableKinds)
                      ChoiceChip(
                        label: Text(k.label),
                        selected: _kind == k,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onSelected: (_) => setState(() => _kind = k),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Text('Palette:', style: TextStyle(fontSize: 12, color: colors.textSecondary)),
                  const SizedBox(width: 8),
                  for (final p in WrappedPalettes.all)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Tooltip(
                        message: p.name,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () => setState(() => _palette = p),
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                gradient: p.gradient,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _palette.id == p.id ? colors.textPrimary : colors.border,
                                  width: _palette.id == p.id ? 2.5 : 1,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  const Spacer(),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Poster')),
                      ButtonSegment(value: true, label: Text('Story 9:16')),
                    ],
                    selected: {_storyFormat},
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 11.5),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onSelectionChanged: (v) =>
                        setState(() => _storyFormat = v.first),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            // Fit the entire Poster or 9:16 Story cleanly inside the dialog
            // while keeping RepaintBoundary at full native export resolution.
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: RepaintBoundary(
                      key: _boundaryKey,
                      child: WrappedShareCard(
                        report: widget.report,
                        kind: _kind,
                        palette: _palette,
                        client: widget.client,
                        storyFormat: _storyFormat,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
              child: Row(
                children: [
                  if (handler?.supportsCopy ?? false)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _runAction((png) async {
                                  final ok = await handler!.copyPng(png);
                                  _toast(ok ? 'Copied poster to clipboard' : 'Copy failed');
                                }),
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Copy'),
                      ),
                    ),
                  if ((handler?.supportsCopy ?? false) &&
                      (handler?.supportsSave ?? false))
                    const SizedBox(width: 8),
                  if (handler?.supportsSave ?? false)
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _runAction((png) async {
                                  final saved = await handler!.savePng(png, _filename());
                                  if (saved) _toast('Saved ${_filename()}');
                                }),
                        icon: const Icon(Icons.download_rounded, size: 16),
                        label: const Text('Save PNG'),
                      ),
                    ),
                  if ((handler?.supportsShare ?? false)) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        key: _shareBtnKey,
                        onPressed: _busy
                            ? null
                            : () => _runAction((png) async {
                                  final box = (_shareBtnKey.currentContext
                                          ?.findRenderObject() ??
                                      context.findRenderObject()) as RenderBox?;
                                  final origin = box == null
                                      ? null
                                      : box.localToGlobal(Offset.zero) & box.size;
                                  await handler!.sharePng(
                                    png,
                                    _filename(),
                                    sharePositionOrigin: origin,
                                  );
                                }),
                        icon: const Icon(Icons.ios_share_rounded, size: 16),
                        label: const Text('Share'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
