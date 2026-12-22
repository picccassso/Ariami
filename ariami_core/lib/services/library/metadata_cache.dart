import 'dart:convert';
import 'dart:io';
import 'package:ariami_core/models/song_metadata.dart';
import '../../utils/atomic_file_write.dart';
import 'lyrics_extractor.dart';

class CachedMetadataEntry {
  /// File modification time (milliseconds since epoch)
  final int mtime;

  final int size;

  final SongMetadata metadata;

  /// Cached partial hash for duplicate detection (optional, computed lazily)
  final String? partialHash;

  /// Cached sidecar lyrics modification time (optional, null if no sidecar)
  final int? lyricsSidecarMtime;

  const CachedMetadataEntry({
    required this.mtime,
    required this.size,
    required this.metadata,
    this.partialHash,
    this.lyricsSidecarMtime,
  });

  factory CachedMetadataEntry.fromJson(Map<String, dynamic> json) {
    return CachedMetadataEntry(
      mtime: json['mtime'] as int,
      size: json['size'] as int,
      metadata: SongMetadata.fromJson(json['metadata'] as Map<String, dynamic>),
      partialHash: json['partialHash'] as String?,
      lyricsSidecarMtime: json['lyricsSidecarMtime'] as int?,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'mtime': mtime,
      'size': size,
      'metadata': metadata.toJson(),
      if (partialHash != null) 'partialHash': partialHash,
      if (lyricsSidecarMtime != null) 'lyricsSidecarMtime': lyricsSidecarMtime,
    };
  }
}

/// Persistent metadata cache for fast re-scans
///
/// Stores extracted metadata on disk so subsequent scans can skip
/// unchanged files. Uses file mtime and size for validation.
class MetadataCache {
  /// Cache schema version - bump to invalidate all caches on breaking changes
  /// v2: Added partialHash field for duplicate detection caching
  /// v3: Tag text is now sanitized at extraction (sanitizeTagText); invalidate
  ///     caches written before the fix so NUL terminators and other invisible
  ///     characters are stripped on the forced re-extraction.
  /// v4: Mojibake repair is now truncation-tolerant (repairLatin1Mojibake);
  ///     invalidate caches written before the fix so UTF-8 text mangled by
  ///     fixed-width ID3v1 fields (e.g. "Ð¢Ð°ÑÑÑÐ½Ð°" -> "Татьяна") is
  ///     re-extracted correctly.
  /// v5: Non-MP3 formats now fall back to ffprobe container tags when ID3
  ///     parsing yields nothing; invalidate caches so FLAC/M4A/OGG files
  ///     extracted with filename-only metadata get their real tags.
  /// v6: Prefer valid ID3v2 Unicode over lossy ID3v1 compatibility text and
  ///     recover missing ID3v2 artwork; re-extract unchanged affected files.
  /// v7: Deterministic source precedence, stricter field validation, bounded
  ///     tag parsing, and cross-format artwork fallback require re-extraction.
  /// v8: Added hasLyrics field and lyrics sidecar mtime tracking for invalidation.
  /// v9: Added searchable lyrics text for local lyric search indexing.
  static const int schemaVersion = 9;

  /// Maximum number of entries (sanity limit ~50MB)
  static const int maxEntries = 100000;

  final String cachePath;

  final Map<String, CachedMetadataEntry> _entries = {};

  bool _isDirty = false;
  bool _isLoaded = false;

  MetadataCache(this.cachePath);

  int get length => _entries.length;

  /// Releases in-memory cache entries after saving so the server does not keep
  /// a duplicate copy of the entire library metadata alongside [LibraryStructure].
  void unload() {
    _entries.clear();
    _isDirty = false;
    _isLoaded = false;
  }

  Future<void> ensureLoaded() async {
    if (_isLoaded) return;
    await load();
  }

  /// Load cache from disk
  ///
  /// Returns true if cache was loaded successfully, false if cache
  /// doesn't exist, is corrupted, or has wrong version.
  Future<bool> load() async {
    try {
      final file = File(cachePath);
      if (!await file.exists()) {
        print('[MetadataCache] No cache file found at $cachePath');
        return false;
      }

      final contents = await file.readAsString();
      final json = jsonDecode(contents) as Map<String, dynamic>;

      final version = json['version'] as int?;
      if (version != schemaVersion) {
        print(
            '[MetadataCache] Cache version mismatch (got $version, expected $schemaVersion) - invalidating');
        await clear();
        return false;
      }

      final entriesJson = json['entries'] as Map<String, dynamic>?;
      if (entriesJson == null) {
        print('[MetadataCache] No entries in cache file; quarantining');
        await _quarantineCacheBestEffort();
        _entries.clear();
        _isDirty = false;
        _isLoaded = false;
        return false;
      }

      _entries.clear();
      for (final entry in entriesJson.entries) {
        try {
          _entries[entry.key] = CachedMetadataEntry.fromJson(
            entry.value as Map<String, dynamic>,
          );
        } catch (e) {
          print('[MetadataCache] Skipping corrupted entry: ${entry.key}');
        }
      }

      _isDirty = false;
      _isLoaded = true;
      print('[MetadataCache] Loaded ${_entries.length} entries from cache');
      return true;
    } catch (e) {
      print('[MetadataCache] Failed to load cache ($e); quarantining');
      await _quarantineCacheBestEffort();
      _entries.clear();
      _isDirty = false;
      _isLoaded = false;
      return false;
    }
  }

  Future<void> _quarantineCacheBestEffort() async {
    try {
      await quarantineFile(cachePath);
    } catch (e) {
      print('[MetadataCache] Failed to quarantine corrupt cache: $e');
    }
  }

  Future<bool> save() async {
    if (!_isDirty) {
      print('[MetadataCache] Cache not dirty, skipping save');
      return true;
    }

    try {
      final json = {
        'version': schemaVersion,
        'savedAt': DateTime.now().toIso8601String(),
        'entries': _entries.map((key, value) => MapEntry(key, value.toJson())),
      };

      final file = File(cachePath);

      final parent = file.parent;
      if (!await parent.exists()) {
        await parent.create(recursive: true);
      }

      await writeFileAtomically(file.path, jsonEncode(json), flush: true);
      _isDirty = false;
      print('[MetadataCache] Saved ${_entries.length} entries to cache');
      return true;
    } catch (e) {
      print('[MetadataCache] Failed to save cache: $e');
      return false;
    }
  }

  /// Get cached metadata for a file if still valid
  ///
  /// Returns the cached metadata if:
  /// 1. Entry exists in cache
  /// 2. File mtime matches cached mtime
  /// 3. File size matches cached size
  /// 4. Sidecar lyrics mtime matches cached sidecar mtime
  ///
  /// Returns null if cache miss or validation fails.
  Future<SongMetadata?> get(String filePath) async {
    final entry = _entries[filePath];
    if (entry == null) return null;

    try {
      final file = File(filePath);
      final stat = await file.stat();

      final currentMtime = stat.modified.millisecondsSinceEpoch;
      final currentSize = stat.size;
      final currentSidecarMtime = LyricsExtractor.getSidecarMtime(filePath);

      if (currentMtime == entry.mtime &&
          currentSize == entry.size &&
          currentSidecarMtime == entry.lyricsSidecarMtime) {
        return entry.metadata;
      }

      _entries.remove(filePath);
      _isDirty = true;
      return null;
    } catch (e) {
      _entries.remove(filePath);
      _isDirty = true;
      return null;
    }
  }

  /// Check if a file has valid cached metadata without returning it
  ///
  /// Faster than get() when you only need to check validity.
  Future<bool> isValid(String filePath) async {
    final entry = _entries[filePath];
    if (entry == null) return false;

    try {
      final file = File(filePath);
      final stat = await file.stat();

      return stat.modified.millisecondsSinceEpoch == entry.mtime &&
          stat.size == entry.size &&
          LyricsExtractor.getSidecarMtime(filePath) == entry.lyricsSidecarMtime;
    } catch (e) {
      return false;
    }
  }

  /// Store metadata in cache
  ///
  /// Automatically captures current file mtime, size, and sidecar mtime.
  Future<void> put(String filePath, SongMetadata metadata) async {
    try {
      final file = File(filePath);
      final stat = await file.stat();

      _entries[filePath] = CachedMetadataEntry(
        mtime: stat.modified.millisecondsSinceEpoch,
        size: stat.size,
        metadata: metadata,
        lyricsSidecarMtime: LyricsExtractor.getSidecarMtime(filePath),
      );
      _isDirty = true;

      _enforceLimit();
    } catch (e) {
      print('[MetadataCache] Failed to cache $filePath: $e');
    }
  }

  void putWithStats(
      String filePath,
      SongMetadata metadata,
      int mtime,
      int size, {
      int? lyricsSidecarMtime,
  }) {
    _entries[filePath] = CachedMetadataEntry(
      mtime: mtime,
      size: size,
      metadata: metadata,
      lyricsSidecarMtime: lyricsSidecarMtime ?? LyricsExtractor.getSidecarMtime(filePath),
    );
    _isDirty = true;
    _isLoaded = true;
    _enforceLimit();
  }

  /// Update or insert metadata while preserving partialHash when possible
  ///
  /// Uses provided mtime/size when available, falls back to existing entry,
  /// and finally stats the file if needed.
  Future<void> upsert(
    String filePath,
    SongMetadata metadata, {
    int? mtime,
    int? size,
    int? lyricsSidecarMtime,
  }) async {
    try {
      final existing = _entries[filePath];
      int resolvedMtime;
      int resolvedSize;

      if (mtime != null && size != null) {
        resolvedMtime = mtime;
        resolvedSize = size;
      } else if (existing != null) {
        resolvedMtime = mtime ?? existing.mtime;
        resolvedSize = size ?? existing.size;
      } else {
        final stat = await File(filePath).stat();
        resolvedMtime = stat.modified.millisecondsSinceEpoch;
        resolvedSize = stat.size;
      }

      _entries[filePath] = CachedMetadataEntry(
        mtime: resolvedMtime,
        size: resolvedSize,
        metadata: metadata,
        partialHash: existing?.partialHash,
        lyricsSidecarMtime: lyricsSidecarMtime ??
            existing?.lyricsSidecarMtime ??
            LyricsExtractor.getSidecarMtime(filePath),
      );
      _isDirty = true;
      _enforceLimit();
    } catch (e) {
      print('[MetadataCache] Failed to update $filePath: $e');
    }
  }

  void remove(String filePath) {
    if (_entries.remove(filePath) != null) {
      _isDirty = true;
    }
  }

  Future<void> clear() async {
    _entries.clear();
    _isDirty = true;

    try {
      final file = File(cachePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      print('[MetadataCache] Failed to delete cache file: $e');
    }
  }

  /// Export cache data for passing to isolate (serializable format)
  Map<String, Map<String, dynamic>> exportForIsolate() {
    final data = <String, Map<String, dynamic>>{};
    for (final entry in _entries.entries) {
      data[entry.key] = {
        'mtime': entry.value.mtime,
        'size': entry.value.size,
        'metadata': entry.value.metadata.toJson(),
        if (entry.value.partialHash != null)
          'partialHash': entry.value.partialHash,
        if (entry.value.lyricsSidecarMtime != null)
          'lyricsSidecarMtime': entry.value.lyricsSidecarMtime,
      };
    }
    return data;
  }

  void importFromIsolate(Map<String, Map<String, dynamic>> data) {
    _entries.clear();
    for (final entry in data.entries) {
      _entries[entry.key] = CachedMetadataEntry(
        mtime: entry.value['mtime'] as int,
        size: entry.value['size'] as int,
        metadata: SongMetadata.fromJson(
            entry.value['metadata'] as Map<String, dynamic>),
        partialHash: entry.value['partialHash'] as String?,
        lyricsSidecarMtime: entry.value['lyricsSidecarMtime'] as int?,
      );
    }
    _isDirty = true;
    _isLoaded = true;
    _enforceLimit();
  }

  void _enforceLimit() {
    if (_entries.length <= maxEntries) return;

    final keysToRemove =
        _entries.keys.take(_entries.length - maxEntries).toList();

    for (final key in keysToRemove) {
      _entries.remove(key);
    }

    print(
        '[MetadataCache] Enforced limit: removed ${keysToRemove.length} oldest entries');
  }
}
