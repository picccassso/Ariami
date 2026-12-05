part of '../api_models.dart';

class PlaylistModel {
  final String id;
  final String name;
  final String? description;
  final String? customImagePath;
  final List<String> songIds;
  final Map<String, String> songAlbumIds;
  final Map<String, String> songTitles;
  final Map<String, String> songArtists;
  final Map<String, int> songDurations;
  final DateTime createdAt;
  final DateTime modifiedAt;

  PlaylistModel({
    required this.id,
    required this.name,
    this.description,
    this.customImagePath,
    required this.songIds,
    this.songAlbumIds = const {},
    this.songTitles = const {},
    this.songArtists = const {},
    this.songDurations = const {},
    required this.createdAt,
    required this.modifiedAt,
  });

  int get songCount => songIds.length;

  factory PlaylistModel.fromJson(Map<String, dynamic> json) {
    Map<String, String> fixedMap(String key) =>
        (json[key] as Map<String, dynamic>? ?? const {})
            .map((k, v) => MapEntry(k, _fixString(v.toString())));

    return PlaylistModel(
      id: json['id'] as String,
      name: _fixString(json['name'] as String),
      description: EncodingUtils.fixEncoding(json['description'] as String?),
      customImagePath: json['customImagePath'] as String?,
      songIds: _stringList(json['songIds']),
      songAlbumIds: (json['songAlbumIds'] as Map<String, dynamic>? ?? const {})
          .map((k, v) => MapEntry(k, v as String)),
      songTitles: fixedMap('songTitles'),
      songArtists: fixedMap('songArtists'),
      songDurations:
          (json['songDurations'] as Map<String, dynamic>? ?? const {})
              .map((k, v) => MapEntry(k, v as int)),
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : DateTime.now(),
      modifiedAt: json['modifiedAt'] != null
          ? DateTime.parse(json['modifiedAt'] as String)
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'customImagePath': customImagePath,
        'songIds': songIds,
        'songAlbumIds': songAlbumIds,
        'songTitles': songTitles,
        'songArtists': songArtists,
        'songDurations': songDurations,
        'createdAt': createdAt.toIso8601String(),
        'modifiedAt': modifiedAt.toIso8601String(),
      };

  PlaylistModel copyWith({
    String? id,
    String? name,
    String? description,
    String? customImagePath,
    bool clearCustomImagePath = false,
    List<String>? songIds,
    Map<String, String>? songAlbumIds,
    Map<String, String>? songTitles,
    Map<String, String>? songArtists,
    Map<String, int>? songDurations,
    DateTime? createdAt,
    DateTime? modifiedAt,
  }) =>
      PlaylistModel(
        id: id ?? this.id,
        name: name ?? this.name,
        description: description ?? this.description,
        customImagePath: clearCustomImagePath
            ? null
            : (customImagePath ?? this.customImagePath),
        songIds: songIds ?? this.songIds,
        songAlbumIds: songAlbumIds ?? this.songAlbumIds,
        songTitles: songTitles ?? this.songTitles,
        songArtists: songArtists ?? this.songArtists,
        songDurations: songDurations ?? this.songDurations,
        createdAt: createdAt ?? this.createdAt,
        modifiedAt: modifiedAt ?? this.modifiedAt,
      );
}

class ServerPlaylist {
  final String id;
  final String name;
  final List<String> songIds;
  final int songCount;

  ServerPlaylist({
    required this.id,
    required this.name,
    required this.songIds,
    required this.songCount,
  });

  factory ServerPlaylist.fromJson(Map<String, dynamic> json) => ServerPlaylist(
        id: json['id'] as String,
        name: _fixString(json['name'] as String),
        songIds: _stringList(json['songIds']),
        songCount: json['songCount'] as int? ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'songIds': songIds,
        'songCount': songCount,
      };
}

class ServerPlaylistEdit {
  final String playlistId;
  final String? name;
  final List<String> songIds;
  final List<String> baseSnapshot;

  ServerPlaylistEdit({
    required this.playlistId,
    required this.name,
    required this.songIds,
    required this.baseSnapshot,
  });

  factory ServerPlaylistEdit.fromJson(Map<String, dynamic> json) {
    final rawName = json['name'] as String?;
    return ServerPlaylistEdit(
      playlistId: json['playlistId'] as String,
      name: rawName == null ? null : EncodingUtils.fixEncoding(rawName),
      songIds: _stringList(json['songIds']),
      baseSnapshot: _stringList(json['baseSnapshot']),
    );
  }

  Map<String, dynamic> toJson() => {
        'playlistId': playlistId,
        'name': name,
        'songIds': songIds,
        'baseSnapshot': baseSnapshot,
      };
}

class ServerPlaylistImage {
  final String playlistId;
  final String contentType;
  final int updatedAt;

  const ServerPlaylistImage({
    required this.playlistId,
    required this.contentType,
    required this.updatedAt,
  });

  static ServerPlaylistImage? fromJson(Map<String, dynamic> json) {
    final playlistId = json['playlistId'];
    final updatedAt = json['updatedAt'];
    if (playlistId is! String || updatedAt is! num) return null;
    return ServerPlaylistImage(
      playlistId: playlistId,
      contentType: json['contentType'] as String? ?? 'image/jpeg',
      updatedAt: updatedAt.toInt(),
    );
  }
}
