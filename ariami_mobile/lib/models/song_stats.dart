class SongStats {
  final String songId;
  final int playCount;
  final Duration totalTime;
  final DateTime? firstPlayed;
  final DateTime? lastPlayed;
  final String? songTitle;
  final String? songArtist;
  final String? albumId;
  final String? album;
  final String? albumArtist;

  const SongStats({
    required this.songId,
    required this.playCount,
    required this.totalTime,
    this.firstPlayed,
    this.lastPlayed,
    this.songTitle,
    this.songArtist,
    this.albumId,
    this.album,
    this.albumArtist,
  });

  String get formattedTime {
    final hours = totalTime.inHours;
    final minutes = totalTime.inMinutes % 60;
    return hours > 0 ? '${hours}h ${minutes}m' : '${minutes}m';
  }

  factory SongStats.fromJson(Map<String, dynamic> json) => SongStats(
        songId: json['songId'] as String,
        playCount: json['playCount'] as int? ?? 0,
        totalTime: Duration(seconds: json['totalSeconds'] as int? ?? 0),
        firstPlayed: json['firstPlayed'] != null
            ? DateTime.parse(json['firstPlayed'] as String)
            : null,
        lastPlayed: json['lastPlayed'] != null
            ? DateTime.parse(json['lastPlayed'] as String)
            : null,
        songTitle: json['songTitle'] as String?,
        songArtist: json['songArtist'] as String?,
        albumId: json['albumId'] as String?,
        album: json['album'] as String?,
        albumArtist: json['albumArtist'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'songId': songId,
        'playCount': playCount,
        'totalSeconds': totalTime.inSeconds,
        'firstPlayed': firstPlayed?.toIso8601String(),
        'lastPlayed': lastPlayed?.toIso8601String(),
        'songTitle': songTitle,
        'songArtist': songArtist,
        'albumId': albumId,
        'album': album,
        'albumArtist': albumArtist,
      };

  SongStats copyWith({
    String? songId,
    int? playCount,
    Duration? totalTime,
    DateTime? firstPlayed,
    DateTime? lastPlayed,
    String? songTitle,
    String? songArtist,
    String? albumId,
    String? album,
    String? albumArtist,
  }) =>
      SongStats(
        songId: songId ?? this.songId,
        playCount: playCount ?? this.playCount,
        totalTime: totalTime ?? this.totalTime,
        firstPlayed: firstPlayed ?? this.firstPlayed,
        lastPlayed: lastPlayed ?? this.lastPlayed,
        songTitle: songTitle ?? this.songTitle,
        songArtist: songArtist ?? this.songArtist,
        albumId: albumId ?? this.albumId,
        album: album ?? this.album,
        albumArtist: albumArtist ?? this.albumArtist,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is SongStats && other.songId == songId;

  @override
  int get hashCode => songId.hashCode;
}
