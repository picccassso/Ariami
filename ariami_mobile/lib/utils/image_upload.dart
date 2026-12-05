import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

const int maxImageUploadBytes = 5 * 1024 * 1024;

Future<Uint8List> downscaleIfOversized(
  Uint8List bytes, {
  int maxBytes = maxImageUploadBytes,
  List<int> edges = const [1200, 800],
}) async {
  if (bytes.lengthInBytes <= maxBytes) return bytes;
  try {
    final descriptor = await ui.ImageDescriptor.encoded(
      await ui.ImmutableBuffer.fromUint8List(bytes),
    );
    final landscape = descriptor.width >= descriptor.height;
    final longest = max(descriptor.width, descriptor.height);
    for (final edge in edges) {
      final target = min(edge, longest);
      final codec = await descriptor.instantiateCodec(
        targetWidth: landscape ? target : null,
        targetHeight: landscape ? null : target,
      );
      final image = (await codec.getNextFrame()).image;
      final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      codec.dispose();
      if (encoded != null && encoded.lengthInBytes <= maxBytes) {
        return encoded.buffer.asUint8List();
      }
    }
  } catch (_) {}
  return bytes;
}
