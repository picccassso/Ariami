import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../widgets/common/mini_player_aware_bottom_sheet.dart';
import 'wrapped_palettes.dart';
import 'wrapped_share_cards.dart';

Future<void> showWrappedShareSheet({
  required BuildContext context,
  required WrappedReport report,
  WrappedShareCardKind initialKind = WrappedShareCardKind.topPicks,
}) {
  return showAriamiSheet<void>(
    context: context,
    child: _WrappedShareSheetBody(report: report, initialKind: initialKind),
  );
}

class _WrappedShareSheetBody extends StatefulWidget {
  const _WrappedShareSheetBody({
    required this.report,
    required this.initialKind,
  });

  final WrappedReport report;
  final WrappedShareCardKind initialKind;

  @override
  State<_WrappedShareSheetBody> createState() => _WrappedShareSheetBodyState();
}

class _WrappedShareSheetBodyState extends State<_WrappedShareSheetBody> {
  static const MethodChannel _filePickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );

  final GlobalKey _boundaryKey = GlobalKey();
  late WrappedShareCardKind _kind;
  late WrappedPalette _palette;
  bool _storyFormat = true;
  bool _busy = false;

  List<WrappedShareCardKind> get _kinds => [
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
    _kind = _kinds.contains(widget.initialKind) ? widget.initialKind : _kinds.first;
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

  Future<void> _saveImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await _capturePng();
      if (bytes == null) return;
      final savedPath = await _filePickerChannel.invokeMethod<String>('save', {
        'fileName': _filename(),
        'fileType': FileType.custom.name,
        'initialDirectory': null,
        'allowedExtensions': ['png'],
        'bytes': bytes,
      });
      if (!mounted) return;
      if (savedPath != null) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        Navigator.of(context).pop();
        messenger?.showSnackBar(
          const SnackBar(content: Text('Saved Wrapped poster')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text('Save failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _shareImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await _capturePng();
      if (bytes == null) return;
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/${_filename()}');
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      final origin =
          box != null ? box.localToGlobal(Offset.zero) & box.size : null;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          sharePositionOrigin: origin,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text('Share failed: $e')));
      }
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
              for (final p in WrappedPalettes.all)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => setState(() => _palette = p),
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        gradient: p.gradient,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _palette.id == p.id
                              ? cs.onSurface
                              : cs.outlineVariant,
                          width: _palette.id == p.id ? 2.5 : 1,
                        ),
                      ),
                    ),
                  ),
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
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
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
                  onPressed: _busy ? null : _saveImage,
                  icon: const Icon(LucideIcons.download, size: 16),
                  label: const Text('Save PNG'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _shareImage,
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
