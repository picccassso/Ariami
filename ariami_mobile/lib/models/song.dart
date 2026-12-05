import 'package:ariami_core/utils/encoding_utils.dart';

class Song {
  final String id;
  final String title;
  final String artist;
  final String? album;
  final String? albumId;
  final String? albumArtist;
  final int? trackNumber;
  final int? discNumber;
  final int? year;
  final String? genre;
  final Duration duration;
  final String filePath;
  final int fileSize;
  final DateTime modifiedTime;
  final bool hasLyrics;
  final bool isInstrumental;

  const Song({
    required this.id,
    required this.title,
    required this.artist,
    this.album,
    this.albumId,
    this.albumArtist,
    this.trackNumber,
    this.discNumber,
    this.year,
    this.genre,
    required this.duration,
    required this.filePath,
    required this.fileSize,
    required this.modifiedTime,
    this.hasLyrics = false,
    this.isInstrumental = false,
  });

  factory Song.fromJson(Map<String, dynamic> json) => Song(
        id: json['id'] as String,
        title: EncodingUtils.fixEncoding(json['title'] as String) ??
            json['title'] as String,
        artist: EncodingUtils.fixEncoding(json['artist'] as String) ??
            json['artist'] as String,
        album: EncodingUtils.fixEncoding(json['album'] as String?),
        albumId: json['albumId'] as String?,
        albumArtist: EncodingUtils.fixEncoding(json['albumArtist'] as String?),
        trackNumber: json['trackNumber'] as int?,
        discNumber: json['discNumber'] as int?,
        year: json['year'] as int?,
        genre: EncodingUtils.fixEncoding(json['genre'] as String?),
        duration: Duration(seconds: json['duration'] as int),
        filePath: json['filePath'] as String,
        fileSize: json['fileSize'] as int,
        modifiedTime: DateTime.parse(json['modifiedTime'] as String),
        hasLyrics: json['hasLyrics'] as bool? ?? false,
        isInstrumental: json['isInstrumental'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'album': album,
        'albumId': albumId,
        'albumArtist': albumArtist,
        'trackNumber': trackNumber,
        'discNumber': discNumber,
        'year': year,
        'genre': genre,
        'duration': duration.inSeconds,
        'filePath': filePath,
        'fileSize': fileSize,
        'modifiedTime': modifiedTime.toIso8601String(),
        'hasLyrics': hasLyrics,
        'isInstrumental': isInstrumental,
      };

  Song copyWith({
    String? id,
    String? title,
    String? artist,
    String? album,
    String? albumId,
    String? albumArtist,
    int? trackNumber,
    int? discNumber,
    int? year,
    String? genre,
    Duration? duration,
    String? filePath,
    int? fileSize,
    DateTime? modifiedTime,
    bool? hasLyrics,
    bool? isInstrumental,
  }) =>
      Song(
        id: id ?? this.id,
        title: title ?? this.title,
        artist: artist ?? this.artist,
        album: album ?? this.album,
        albumId: albumId ?? this.albumId,
        albumArtist: albumArtist ?? this.albumArtist,
        trackNumber: trackNumber ?? this.trackNumber,
        discNumber: discNumber ?? this.discNumber,
        year: year ?? this.year,
        genre: genre ?? this.genre,
        duration: duration ?? this.duration,
        filePath: filePath ?? this.filePath,
        fileSize: fileSize ?? this.fileSize,
        modifiedTime: modifiedTime ?? this.modifiedTime,
        hasLyrics: hasLyrics ?? this.hasLyrics,
        isInstrumental: isInstrumental ?? this.isInstrumental,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Song && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
