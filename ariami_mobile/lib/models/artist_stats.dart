class ArtistStats {
  final String artistName;
  final int playCount;
  final Duration totalTime;
  final DateTime? firstPlayed;
  final DateTime? lastPlayed;
  final String? randomAlbumId;
  final String? randomSongId;
  final int uniqueSongsCount;

  const ArtistStats({
    required this.artistName,
    required this.playCount,
    required this.totalTime,
    this.firstPlayed,
    this.lastPlayed,
    this.randomAlbumId,
    this.randomSongId,
    required this.uniqueSongsCount,
  });

  String get formattedTime {
    final hours = totalTime.inHours;
    final minutes = totalTime.inMinutes % 60;
    return hours > 0 ? '${hours}h ${minutes}m' : '${minutes}m';
  }

  ArtistStats copyWith({
    String? artistName,
    int? playCount,
    Duration? totalTime,
    DateTime? firstPlayed,
    DateTime? lastPlayed,
    String? randomAlbumId,
    String? randomSongId,
    int? uniqueSongsCount,
  }) =>
      ArtistStats(
        artistName: artistName ?? this.artistName,
        playCount: playCount ?? this.playCount,
        totalTime: totalTime ?? this.totalTime,
        firstPlayed: firstPlayed ?? this.firstPlayed,
        lastPlayed: lastPlayed ?? this.lastPlayed,
        randomAlbumId: randomAlbumId ?? this.randomAlbumId,
        randomSongId: randomSongId ?? this.randomSongId,
        uniqueSongsCount: uniqueSongsCount ?? this.uniqueSongsCount,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ArtistStats && other.artistName == artistName;

  @override
  int get hashCode => artistName.hashCode;
}
