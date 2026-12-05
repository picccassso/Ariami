import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

const _filePickerChannel = MethodChannel(
  'miguelruivo.flutter.plugins.filepicker',
  StandardMethodCodec(),
);

Future<Uint8List?> captureBoundaryPng(GlobalKey key, {double pixelRatio = 3.0}) async {
  await WidgetsBinding.instance.endOfFrame;
  final boundary = key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null || !boundary.hasSize) return null;
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  try {
    return (await image.toByteData(format: ui.ImageByteFormat.png))
        ?.buffer
        .asUint8List();
  } finally {
    image.dispose();
  }
}

Future<void> exportBoundaryPng({
  required BuildContext context,
  required GlobalKey boundaryKey,
  required String fileName,
  required bool save,
  String? savedMessage,
  String? renderErrorMessage,
  String failurePrefix = 'Failed to export image',
}) async {
  try {
    final bytes = await captureBoundaryPng(boundaryKey);
    if (!context.mounted) return;
    if (bytes == null) {
      if (renderErrorMessage != null) _snack(context, renderErrorMessage);
      return;
    }
    if (save) {
      final savedPath = await _filePickerChannel.invokeMethod<String>('save', {
        'fileName': fileName,
        'fileType': FileType.custom.name,
        'initialDirectory': null,
        'allowedExtensions': ['png'],
        'bytes': bytes,
      });
      if (!context.mounted || savedPath == null) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      if (savedMessage != null) {
        messenger?.showSnackBar(SnackBar(content: Text(savedMessage)));
      }
    } else {
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsBytes(bytes, flush: true);
      if (!context.mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          sharePositionOrigin:
              box != null ? box.localToGlobal(Offset.zero) & box.size : null,
        ),
      );
    }
  } catch (e) {
    if (context.mounted) _snack(context, '$failurePrefix: $e');
  }
}

void _snack(BuildContext context, String message) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
