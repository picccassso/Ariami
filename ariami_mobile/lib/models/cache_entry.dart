library;

import 'package:ariami_core/utils/format.dart';

enum CacheType { artwork, song }

class CacheEntry {
  final String id;
  final CacheType type;
  final String path;
  final int size;
  final DateTime lastAccessed;
  final DateTime createdAt;
  final String? etag;

  CacheEntry({
    required this.id,
    required this.type,
    required this.path,
    required this.size,
    required this.lastAccessed,
    DateTime? createdAt,
    this.etag,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.toString(),
        'path': path,
        'size': size,
        'lastAccessed': lastAccessed.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'etag': etag,
      };

  factory CacheEntry.fromJson(Map<String, dynamic> json) => CacheEntry(
        id: json['id'] as String,
        type: CacheType.values.firstWhere(
          (t) => t.toString() == json['type'],
          orElse: () => CacheType.artwork,
        ),
        path: json['path'] as String,
        size: json['size'] as int,
        lastAccessed: DateTime.parse(json['lastAccessed'] as String),
        createdAt: json['createdAt'] != null
            ? DateTime.parse(json['createdAt'] as String)
            : DateTime.now(),
        etag: json['etag'] as String?,
      );

  CacheEntry copyWith({
    String? id,
    CacheType? type,
    String? path,
    int? size,
    DateTime? lastAccessed,
    DateTime? createdAt,
    String? etag,
  }) =>
      CacheEntry(
        id: id ?? this.id,
        type: type ?? this.type,
        path: path ?? this.path,
        size: size ?? this.size,
        lastAccessed: lastAccessed ?? this.lastAccessed,
        createdAt: createdAt ?? this.createdAt,
        etag: etag ?? this.etag,
      );

  String getFormattedSize() => formatBytes(size);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CacheEntry && other.id == id && other.type == type;

  @override
  int get hashCode => Object.hash(id, type);
}
