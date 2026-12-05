import 'dart:typed_data';

const _jpegSig = [0xFF, 0xD8, 0xFF];
const _pngSig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
const _riffSig = [0x52, 0x49, 0x46, 0x46];
const _webpSig = [0x57, 0x45, 0x42, 0x50];

bool _matches(Uint8List bytes, List<int> sig, [int offset = 0]) {
  if (bytes.length < offset + sig.length) return false;
  for (var i = 0; i < sig.length; i++) {
    if (bytes[offset + i] != sig[i]) return false;
  }
  return true;
}

bool hasPngSignature(Uint8List bytes) => _matches(bytes, _pngSig);

String? detectImageContentType(
  Uint8List bytes,
  String? fileName, {
  bool jpegPngOnly = false,
}) {
  if (_matches(bytes, _jpegSig)) return 'image/jpeg';
  if (_matches(bytes, jpegPngOnly ? _pngSig : _pngSig.sublist(0, 4))) {
    return 'image/png';
  }
  if (!jpegPngOnly &&
      _matches(bytes, _riffSig) &&
      _matches(bytes, _webpSig, 8)) {
    return 'image/webp';
  }
  final lower = fileName?.toLowerCase() ?? '';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.png')) return 'image/png';
  if (!jpegPngOnly && lower.endsWith('.webp')) return 'image/webp';
  return null;
}
