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

  Widget _sectionLabel(String text, PlayerColors colors, {String? trailing}) =>
      Row(
        children: [
          Text(
            text,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4,
              color: colors.textSecondary,
            ),
          ),
          if (trailing != null) ...[
            const Spacer(),
            Text(
              trailing,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: colors.textPrimary.withValues(alpha: 0.78),
              ),
            ),
          ],
        ],
      );

  Widget _buildKindGrid(PlayerColors colors) {
    final kinds = _availableKinds;
    final rows = <Widget>[];
    for (var i = 0; i < kinds.length; i += 2) {
      final left = kinds[i];
      final right = i + 1 < kinds.length ? kinds[i + 1] : null;
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 6));
      rows.add(
        Row(
          children: [
            Expanded(child: _kindTile(left, colors)),
            const SizedBox(width: 6),
            Expanded(
              child: right != null
                  ? _kindTile(right, colors)
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _kindTile(WrappedShareCardKind kind, PlayerColors colors) {
    final selected = _kind == kind;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => setState(() => _kind = kind),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? colors.textPrimary
                : colors.surfaceHigh.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? colors.textPrimary : colors.border,
            ),
          ),
          child: Text(
            kind.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? colors.popover : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPaletteRow(PlayerColors colors) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (final p in WrappedPalettes.all)
            Tooltip(
              message: p.name,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => setState(() => _palette = p),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 28,
                    height: 28,
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _palette.id == p.id
                            ? colors.textPrimary
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: p.gradient,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: colors.border.withValues(alpha: 0.6),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );

  Widget _buildFormatToggle() => SizedBox(
        width: double.infinity,
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Poster')),
            ButtonSegment(value: true, label: Text('Story 9:16')),
          ],
          selected: {_storyFormat},
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          ),
          onSelectionChanged: (v) => setState(() => _storyFormat = v.first),
        ),
      );

  Widget _buildPreviewStage(PlayerColors colors, {bool showClose = false}) =>
      Stack(
        children: [
          Positioned.fill(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              decoration: BoxDecoration(
                color: colors.base,
                gradient: RadialGradient(
                  center: Alignment.center,
                  radius: 0.95,
                  colors: [
                    _palette.bgEnd.withValues(alpha: 0.24),
                    colors.base,
                  ],
                ),
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                28,
                showClose ? 44 : 20,
                28,
                showClose ? 28 : 20,
              ),
              child: FittedBox(
                fit: BoxFit.contain,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(_storyFormat ? 22 : 16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 36,
                        offset: const Offset(0, 18),
                      ),
                    ],
                  ),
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
          if (showClose)
            Positioned(
              top: 10,
              right: 10,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                tooltip: 'Close',
                style: IconButton.styleFrom(
                  backgroundColor: colors.popover.withValues(alpha: 0.65),
                  foregroundColor: colors.textPrimary,
                ),
                icon: const Icon(Icons.close_rounded, size: 19),
              ),
            ),
        ],
      );

  Widget _buildActions({required bool stacked}) {
    final handler = widget.shareHandler;
    final canSave = handler?.supportsSave ?? false;
    final canCopy = handler?.supportsCopy ?? false;
    final canShare = handler?.supportsShare ?? false;

    final saveBtn = canSave
        ? FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _runAction((png) async {
                      final saved = await handler!.savePng(png, _filename());
                      if (saved) _toast('Saved ${_filename()}');
                    }),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            icon: const Icon(Icons.download_rounded, size: 16),
            label: const Text('Save PNG'),
          )
        : null;

    final copyBtn = canCopy
        ? OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () => _runAction((png) async {
                      final ok = await handler!.copyPng(png);
                      _toast(ok ? 'Copied poster to clipboard' : 'Copy failed');
                    }),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 11),
            ),
            icon: const Icon(Icons.copy_rounded, size: 15),
            label: const Text('Copy'),
          )
        : null;

    final shareBtn = canShare
        ? FilledButton.tonalIcon(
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
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 11),
            ),
            icon: const Icon(Icons.ios_share_rounded, size: 15),
            label: const Text('Share'),
          )
        : null;

    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (saveBtn != null) saveBtn,
          if (copyBtn != null || shareBtn != null) ...[
            if (saveBtn != null) const SizedBox(height: 8),
            Row(
              children: [
                if (copyBtn != null) Expanded(child: copyBtn),
                if (copyBtn != null && shareBtn != null)
                  const SizedBox(width: 8),
                if (shareBtn != null) Expanded(child: shareBtn),
              ],
            ),
          ],
        ],
      );
    }

    return Row(
      children: [
        if (copyBtn != null) Expanded(child: copyBtn),
        if (copyBtn != null && saveBtn != null) const SizedBox(width: 8),
        if (saveBtn != null) Expanded(child: saveBtn),
        if (shareBtn != null) ...[
          if (copyBtn != null || saveBtn != null) const SizedBox(width: 8),
          Expanded(child: shareBtn),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 780;
    final maxH = (size.height * 0.88).clamp(520.0, 760.0);

    return Dialog(
      backgroundColor: colors.popover,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PlayerTheme.panelRadius),
        side: BorderSide(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: wide
          ? ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 920, maxHeight: maxH),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 316,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Share Wrapped Cards',
                                style: PlayerTheme.heading(
                                  18,
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Pick a chapter, palette & format',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, color: colors.border),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _sectionLabel('CARD', colors),
                                const SizedBox(height: 8),
                                _buildKindGrid(colors),
                                const SizedBox(height: 18),
                                _sectionLabel(
                                  'PALETTE',
                                  colors,
                                  trailing: _palette.name,
                                ),
                                const SizedBox(height: 10),
                                _buildPaletteRow(colors),
                                const SizedBox(height: 18),
                                _sectionLabel('FORMAT', colors),
                                const SizedBox(height: 8),
                                _buildFormatToggle(),
                              ],
                            ),
                          ),
                        ),
                        Divider(height: 1, color: colors.border),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
                          child: _buildActions(stacked: true),
                        ),
                      ],
                    ),
                  ),
                  VerticalDivider(width: 1, color: colors.border),
                  Expanded(
                    child: _buildPreviewStage(colors, showClose: true),
                  ),
                ],
              ),
            )
          : ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 520, maxHeight: maxH),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
                    child: Row(
                      children: [
                        Text(
                          'Share Wrapped Cards',
                          style: PlayerTheme.heading(
                            17,
                            color: colors.textPrimary,
                          ),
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
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: _buildKindGrid(colors),
                  ),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: Row(
                      children: [
                        Expanded(child: _buildPaletteRow(colors)),
                        const SizedBox(width: 12),
                        SizedBox(width: 158, child: _buildFormatToggle()),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Flexible(child: _buildPreviewStage(colors)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                    child: _buildActions(stacked: false),
                  ),
                ],
              ),
            ),
    );
  }
}
