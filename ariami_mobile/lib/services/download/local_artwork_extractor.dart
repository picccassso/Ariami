import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';
import 'package:dart_tags/dart_tags.dart';

class LocalArtworkExtractor {
  LocalArtworkExtractor._();

  static final _tagProcessor = TagProcessor();
  static const _optimizedFormats = {'mp3', 'm4a', 'mp4', 'flac'};
  static const _pictureKeys = ['picture', 'APIC', 'PIC', 'METADATA_BLOCK_PICTURE'];

  static Future<List<int>?> extractArtwork(String filePath) async {
    try {
      final file = File(filePath);
      final extension = filePath.split('.').last.toLowerCase();
      final tags = _optimizedFormats.contains(extension)
          ? await _readTagsOptimized(file, (await file.stat()).size)
          : await _tagProcessor.getTagsFromByteArray(file.readAsBytes());
      return _extractArtworkFromTags(tags);
    } catch (_) {
      return null;
    }
  }

  static Future<List<Tag>> _readTagsOptimized(File file, int fileSize) async {
    try {
      final raf = await file.open(mode: FileMode.read);
      Uint8List allBytes;
      try {
        final header = await raf.read(10);
        if (header.length < 10) {
          return await _tagProcessor.getTagsFromByteArray(file.readAsBytes());
        }

        final hasId3v2 =
            header[0] == 0x49 && header[1] == 0x44 && header[2] == 0x33;
        final tagSize = hasId3v2
            ? 10 +
                (((header[6] & 0x7F) << 21) |
                    ((header[7] & 0x7F) << 14) |
                    ((header[8] & 0x7F) << 7) |
                    (header[9] & 0x7F))
            : min(65536, fileSize);

        await raf.setPosition(0);
        final tagBytes = await raf.read(tagSize);

        Uint8List? id3v1;
        if (fileSize > 128) {
          await raf.setPosition(fileSize - 128);
          final tail = await raf.read(128);
          if (tail.length == 128 &&
              tail[0] == 0x54 &&
              tail[1] == 0x41 &&
              tail[2] == 0x47) {
            id3v1 = tail;
          }
        }

        allBytes = id3v1 != null
            ? (Uint8List(tagBytes.length + id3v1.length)
              ..setAll(0, tagBytes)
              ..setAll(tagBytes.length, id3v1))
            : tagBytes;
      } finally {
        await raf.close();
      }
      return await _tagProcessor.getTagsFromByteArray(Future.value(allBytes));
    } catch (_) {
      return await _tagProcessor.getTagsFromByteArray(file.readAsBytes());
    }
  }

  static List<int>? _extractArtworkFromTags(List<Tag> tags) {
    for (final tag in tags) {
      for (final key in _pictureKeys) {
        if (!tag.tags.containsKey(key)) continue;
        final picture = tag.tags[key];
        if (picture is List) return List<int>.from(picture);
        if (picture is Map && picture.isNotEmpty) {
          final imageData = picture.values.first;
          if (imageData is List) return List<int>.from(imageData);
          try {
            final data = (imageData as dynamic).imageData;
            if (data is List) return List<int>.from(data);
          } catch (_) {}
        }
      }
    }
    return null;
  }
}
