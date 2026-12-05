import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

class BlurredCover extends StatefulWidget {
  const BlurredCover(this.cover, {super.key});

  final ImageProvider cover;

  @override
  State<BlurredCover> createState() => _BlurredCoverState();
}

class _BlurredCoverState extends State<BlurredCover> {
  static const _size = 48;
  static const _sigma = _size / 16;

  ImageStream? _stream;
  late final _listener = ImageStreamListener(_bake, onError: (_, __) {});
  ui.Image? _image;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(BlurredCover old) {
    super.didUpdateWidget(old);
    if (old.cover != widget.cover) _resolve();
  }

  void _resolve() {
    final stream = ResizeImage(widget.cover, height: _size)
        .resolve(createLocalImageConfiguration(context));
    if (stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream..addListener(_listener);
  }

  void _bake(ImageInfo info, bool _) {
    final recorder = ui.PictureRecorder();
    final cover = info.image;
    final side = math.min(cover.width, cover.height).toDouble();
    Canvas(recorder).drawImageRect(
      cover,
      Rect.fromCenter(
        center: Offset(cover.width / 2, cover.height / 2),
        width: side,
        height: side,
      ),
      const Rect.fromLTWH(0, 0, _size + 0.0, _size + 0.0),
      Paint()
        ..color = const Color(0x99000000)
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: _sigma,
          sigmaY: _sigma,
          tileMode: TileMode.clamp,
        ),
    );
    info.dispose();
    final picture = recorder.endRecording();
    final image = picture.toImageSync(_size, _size);
    picture.dispose();
    if (!mounted) return image.dispose();
    setState(() {
      _image?.dispose();
      _image = image;
    });
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawImage(
        image: _image,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
}
