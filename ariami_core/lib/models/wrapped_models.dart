library;

enum WrappedScope {
  year('year'),
  allTime('all_time');

  const WrappedScope(this.wire);
  final String wire;

  static WrappedScope fromWire(String? raw) =>
      raw == allTime.wire ? allTime : year;
}

class WrappedYearsSummary {
  const WrappedYearsSummary({
    required this.availableYears,
    required this.currentYear,
    required this.currentYearPlays,
    required this.allTimePlays,
    required this.hasSpotifyImport,
    this.playsByYear = const {},
    this.minPlaysThreshold = 15,
  });

  final List<int> availableYears;
  final int currentYear;
  final int currentYearPlays;
  final int allTimePlays;
  final bool hasSpotifyImport;
  final Map<int, int> playsByYear;
  final int minPlaysThreshold;

  int playsForYear(int year) {
    final exact = playsByYear[year];
    if (exact != null) return exact;
    if (year == currentYear) return currentYearPlays;
    return availableYears.contains(year) ? minPlaysThreshold : 0;
  }

  bool get hasAnyEligible =>
      availableYears.isNotEmpty &&
      (currentYearPlays >= minPlaysThreshold || allTimePlays >= minPlaysThreshold);

  Map<String, dynamic> toJson() => {
        'availableYears': availableYears,
        'currentYear': currentYear,
        'currentYearPlays': currentYearPlays,
        'allTimePlays': allTimePlays,
        'hasSpotifyImport': hasSpotifyImport,
        'playsByYear': {
          for (final entry in playsByYear.entries) '${entry.key}': entry.value,
        },
        'minPlaysThreshold': minPlaysThreshold,
      };

  factory WrappedYearsSummary.fromJson(Map<String, dynamic> json) {
    final rawPlaysByYear = json['playsByYear'];
    final playsByYear = <int, int>{};
    if (rawPlaysByYear is Map) {
      for (final entry in rawPlaysByYear.entries) {
        final yr = int.tryParse(entry.key.toString());
        final plays = (entry.value as num?)?.toInt();
        if (yr != null && plays != null) playsByYear[yr] = plays;
      }
    }
    return WrappedYearsSummary(
      availableYears: (json['availableYears'] as List<dynamic>? ?? const [])
          .whereType<num>()
          .map((n) => n.toInt())
          .toList(),
      currentYear: (json['currentYear'] as num?)?.toInt() ?? DateTime.now().year,
      currentYearPlays: (json['currentYearPlays'] as num?)?.toInt() ?? 0,
      allTimePlays: (json['allTimePlays'] as num?)?.toInt() ?? 0,
      hasSpotifyImport: json['hasSpotifyImport'] == true,
      playsByYear: playsByYear,
      minPlaysThreshold: (json['minPlaysThreshold'] as num?)?.toInt() ?? 15,
    );
  }
}

class WrappedTrackRef {
  const WrappedTrackRef({
    required this.songId,
    required this.title,
    required this.artist,
    this.albumId,
    this.album,
    this.genre,
    this.year,
    this.plays = 0,
    this.listenedMs = 0,
    this.peakMonth,
    this.isPlayable = true,
  });

  final String songId;
  final String title;
  final String artist;
  final String? albumId;
  final String? album;
  final String? genre;
  final int? year;
  final int plays;
  final int listenedMs;
  final int? peakMonth;
  final bool isPlayable;

  Map<String, dynamic> toJson() => {
        'songId': songId,
        'title': title,
        'artist': artist,
        if (albumId != null) 'albumId': albumId,
        if (album != null) 'album': album,
        if (genre != null) 'genre': genre,
        if (year != null) 'year': year,
        'plays': plays,
        'listenedMs': listenedMs,
        if (peakMonth != null) 'peakMonth': peakMonth,
        'isPlayable': isPlayable,
      };

  factory WrappedTrackRef.fromJson(Map<String, dynamic> json) => WrappedTrackRef(
        songId: json['songId'] as String? ?? '',
        title: json['title'] as String? ?? 'Unknown Track',
        artist: json['artist'] as String? ?? 'Unknown Artist',
        albumId: json['albumId'] as String?,
        album: json['album'] as String?,
        genre: json['genre'] as String?,
        year: (json['year'] as num?)?.toInt(),
        plays: (json['plays'] as num?)?.toInt() ?? 0,
        listenedMs: (json['listenedMs'] as num?)?.toInt() ?? 0,
        peakMonth: (json['peakMonth'] as num?)?.toInt(),
        isPlayable: json['isPlayable'] != false,
      );
}

class WrappedArtistStat {
  const WrappedArtistStat({
    required this.name,
    required this.plays,
    required this.listenedMs,
    required this.share,
    this.peakMonth,
    this.topGenre,
    this.sampleAlbumId,
    this.sampleSongId,
    this.topTrackTitle,
  });

  final String name;
  final int plays;
  final int listenedMs;
  final double share;
  final int? peakMonth;
  final String? topGenre;
  final String? sampleAlbumId;
  final String? sampleSongId;
  final String? topTrackTitle;

  Map<String, dynamic> toJson() => {
        'name': name,
        'plays': plays,
        'listenedMs': listenedMs,
        'share': share,
        if (peakMonth != null) 'peakMonth': peakMonth,
        if (topGenre != null) 'topGenre': topGenre,
        if (sampleAlbumId != null) 'sampleAlbumId': sampleAlbumId,
        if (sampleSongId != null) 'sampleSongId': sampleSongId,
        if (topTrackTitle != null) 'topTrackTitle': topTrackTitle,
      };

  factory WrappedArtistStat.fromJson(Map<String, dynamic> json) =>
      WrappedArtistStat(
        name: json['name'] as String? ?? 'Unknown Artist',
        plays: (json['plays'] as num?)?.toInt() ?? 0,
        listenedMs: (json['listenedMs'] as num?)?.toInt() ?? 0,
        share: (json['share'] as num?)?.toDouble() ?? 0,
        peakMonth: (json['peakMonth'] as num?)?.toInt(),
        topGenre: json['topGenre'] as String?,
        sampleAlbumId: json['sampleAlbumId'] as String?,
        sampleSongId: json['sampleSongId'] as String?,
        topTrackTitle: json['topTrackTitle'] as String?,
      );
}

class WrappedAlbumStat {
  const WrappedAlbumStat({
    required this.title,
    required this.artist,
    this.albumId,
    this.year,
    this.topGenre,
    required this.plays,
    required this.listenedMs,
    this.distinctTracksPlayed = 0,
    this.totalAlbumTracks = 0,
  });

  final String title;
  final String artist;
  final String? albumId;
  final int? year;
  final String? topGenre;
  final int plays;
  final int listenedMs;
  final int distinctTracksPlayed;
  final int totalAlbumTracks;

  double get completionRatio =>
      totalAlbumTracks > 0 ? (distinctTracksPlayed / totalAlbumTracks).clamp(0.0, 1.0) : 0.0;

  bool get isFrontToBack => totalAlbumTracks >= 4 && completionRatio >= 0.75;

  Map<String, dynamic> toJson() => {
        'title': title,
        'artist': artist,
        if (albumId != null) 'albumId': albumId,
        if (year != null) 'year': year,
        if (topGenre != null) 'topGenre': topGenre,
        'plays': plays,
        'listenedMs': listenedMs,
        'distinctTracksPlayed': distinctTracksPlayed,
        'totalAlbumTracks': totalAlbumTracks,
      };

  factory WrappedAlbumStat.fromJson(Map<String, dynamic> json) =>
      WrappedAlbumStat(
        title: json['title'] as String? ?? 'Unknown Album',
        artist: json['artist'] as String? ?? 'Unknown Artist',
        albumId: json['albumId'] as String?,
        year: (json['year'] as num?)?.toInt(),
        topGenre: json['topGenre'] as String?,
        plays: (json['plays'] as num?)?.toInt() ?? 0,
        listenedMs: (json['listenedMs'] as num?)?.toInt() ?? 0,
        distinctTracksPlayed: (json['distinctTracksPlayed'] as num?)?.toInt() ?? 0,
        totalAlbumTracks: (json['totalAlbumTracks'] as num?)?.toInt() ?? 0,
      );
}

class WrappedBiggestDay {
  const WrappedBiggestDay({
    required this.localDay,
    required this.listenedMs,
    required this.plays,
    this.topGenre,
    this.topArtist,
    this.topTrack,
  });

  final String localDay;
  final int listenedMs;
  final int plays;
  final String? topGenre;
  final String? topArtist;
  final WrappedTrackRef? topTrack;

  Map<String, dynamic> toJson() => {
        'localDay': localDay,
        'listenedMs': listenedMs,
        'plays': plays,
        if (topGenre != null) 'topGenre': topGenre,
        if (topArtist != null) 'topArtist': topArtist,
        if (topTrack != null) 'topTrack': topTrack!.toJson(),
      };

  factory WrappedBiggestDay.fromJson(Map<String, dynamic> json) =>
      WrappedBiggestDay(
        localDay: json['localDay'] as String? ?? '',
        listenedMs: (json['listenedMs'] as num?)?.toInt() ?? 0,
        plays: (json['plays'] as num?)?.toInt() ?? 0,
        topGenre: json['topGenre'] as String?,
        topArtist: json['topArtist'] as String?,
        topTrack: json['topTrack'] is Map<String, dynamic>
            ? WrappedTrackRef.fromJson(json['topTrack'] as Map<String, dynamic>)
            : null,
      );
}

class WrappedPulse {
  const WrappedPulse({
    required this.totalListenedMs,
    required this.totalPlays,
    required this.uniqueSongs,
    required this.uniqueArtists,
    required this.uniqueAlbums,
    required this.activeDays,
    required this.longestStreakDays,
    this.biggestDay,
    this.sourceShares = const {},
    this.clientShares = const {},
    this.weekdayMs = const [],
    this.longestSessionMs = 0,
    this.longestSessionTracks = 0,
    this.longestSessionDay,
    this.firstTrack,
    this.firstTrackDay,
  });

  final int totalListenedMs;
  final int totalPlays;
  final int uniqueSongs;
  final int uniqueArtists;
  final int uniqueAlbums;
  final int activeDays;
  final int longestStreakDays;
  final WrappedBiggestDay? biggestDay;
  final Map<String, double> sourceShares;
  final Map<String, double> clientShares;
  final List<int> weekdayMs;
  final int longestSessionMs;
  final int longestSessionTracks;
  final String? longestSessionDay;
  final WrappedTrackRef? firstTrack;
  final String? firstTrackDay;

  Map<String, dynamic> toJson() => {
        'totalListenedMs': totalListenedMs,
        'totalPlays': totalPlays,
        'uniqueSongs': uniqueSongs,
        'uniqueArtists': uniqueArtists,
        'uniqueAlbums': uniqueAlbums,
        'activeDays': activeDays,
        'longestStreakDays': longestStreakDays,
        if (biggestDay != null) 'biggestDay': biggestDay!.toJson(),
        'sourceShares': sourceShares,
        'clientShares': clientShares,
        if (weekdayMs.isNotEmpty) 'weekdayMs': weekdayMs,
        if (longestSessionMs > 0) 'longestSessionMs': longestSessionMs,
        if (longestSessionTracks > 0)
          'longestSessionTracks': longestSessionTracks,
        if (longestSessionDay != null) 'longestSessionDay': longestSessionDay,
        if (firstTrack != null) 'firstTrack': firstTrack!.toJson(),
        if (firstTrackDay != null) 'firstTrackDay': firstTrackDay,
      };

  factory WrappedPulse.fromJson(Map<String, dynamic> json) => WrappedPulse(
        totalListenedMs: (json['totalListenedMs'] as num?)?.toInt() ?? 0,
        totalPlays: (json['totalPlays'] as num?)?.toInt() ?? 0,
        uniqueSongs: (json['uniqueSongs'] as num?)?.toInt() ?? 0,
        uniqueArtists: (json['uniqueArtists'] as num?)?.toInt() ?? 0,
        uniqueAlbums: (json['uniqueAlbums'] as num?)?.toInt() ?? 0,
        activeDays: (json['activeDays'] as num?)?.toInt() ?? 0,
        longestStreakDays: (json['longestStreakDays'] as num?)?.toInt() ?? 0,
        biggestDay: json['biggestDay'] is Map<String, dynamic>
            ? WrappedBiggestDay.fromJson(
                json['biggestDay'] as Map<String, dynamic>)
            : null,
        sourceShares: _doubleMap(json['sourceShares']),
        clientShares: _doubleMap(json['clientShares']),
        weekdayMs: (json['weekdayMs'] as List<dynamic>? ?? const [])
            .whereType<num>()
            .map((n) => n.toInt())
            .toList(),
        longestSessionMs: (json['longestSessionMs'] as num?)?.toInt() ?? 0,
        longestSessionTracks:
            (json['longestSessionTracks'] as num?)?.toInt() ?? 0,
        longestSessionDay: json['longestSessionDay'] as String?,
        firstTrack: json['firstTrack'] is Map<String, dynamic>
            ? WrappedTrackRef.fromJson(
                json['firstTrack'] as Map<String, dynamic>)
            : null,
        firstTrackDay: json['firstTrackDay'] as String?,
      );
}

class WrappedGenreSlice {
  const WrappedGenreSlice({
    required this.name,
    required this.family,
    required this.listenedMs,
    required this.plays,
    required this.share,
    this.topArtist,
    this.featuredTrack,
  });

  final String name;
  final String family;
  final int listenedMs;
  final int plays;
  final double share;
  final String? topArtist;
  final WrappedTrackRef? featuredTrack;

  Map<String, dynamic> toJson() => {
        'name': name,
        'family': family,
        'listenedMs': listenedMs,
        'plays': plays,
        'share': share,
        if (topArtist != null) 'topArtist': topArtist,
        if (featuredTrack != null) 'featuredTrack': featuredTrack!.toJson(),
      };

  factory WrappedGenreSlice.fromJson(Map<String, dynamic> json) =>
      WrappedGenreSlice(
        name: json['name'] as String? ?? '',
        family: json['family'] as String? ?? '',
        listenedMs: (json['listenedMs'] as num?)?.toInt() ?? 0,
        plays: (json['plays'] as num?)?.toInt() ?? 0,
        share: (json['share'] as num?)?.toDouble() ?? 0,
        topArtist: json['topArtist'] as String?,
        featuredTrack: json['featuredTrack'] is Map<String, dynamic>
            ? WrappedTrackRef.fromJson(
                json['featuredTrack'] as Map<String, dynamic>)
            : null,
      );
}

class WrappedGenreFamily {
  const WrappedGenreFamily({
    required this.name,
    required this.paletteId,
    required this.listenedMs,
    required this.plays,
    required this.share,
    this.subGenres = const [],
    this.topArtist,
    this.featuredTrack,
  });

  final String name;
  final String paletteId;
  final int listenedMs;
  final int plays;
  final double share;
  final List<String> subGenres;
  final String? topArtist;
  final WrappedTrackRef? featuredTrack;

  Map<String, dynamic> toJson() => {
        'name': name,
        'paletteId': paletteId,
        'listenedMs': listenedMs,
        'plays': plays,
        'share': share,
        'subGenres': subGenres,
        if (topArtist != null) 'topArtist': topArtist,
        if (featuredTrack != null) 'featuredTrack': featuredTrack!.toJson(),
      };

  factory WrappedGenreFamily.fromJson(Map<String, dynamic> json) =>
      WrappedGenreFamily(
        name: json['name'] as String? ?? '',
        paletteId: json['paletteId'] as String? ?? 'vermilion',
        listenedMs: (json['listenedMs'] as num?)?.toInt() ?? 0,
        plays: (json['plays'] as num?)?.toInt() ?? 0,
        share: (json['share'] as num?)?.toDouble() ?? 0,
        subGenres: (json['subGenres'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
        topArtist: json['topArtist'] as String?,
        featuredTrack: json['featuredTrack'] is Map<String, dynamic>
            ? WrappedTrackRef.fromJson(
                json['featuredTrack'] as Map<String, dynamic>)
            : null,
      );
}

class WrappedGenreCrossover {
  const WrappedGenreCrossover({
    required this.fromGenre,
    required this.toGenre,
    required this.transitions,
    this.bridgeArtists = const [],
  });

  final String fromGenre;
  final String toGenre;
  final int transitions;
  final List<String> bridgeArtists;

  Map<String, dynamic> toJson() => {
        'fromGenre': fromGenre,
        'toGenre': toGenre,
        'transitions': transitions,
        'bridgeArtists': bridgeArtists,
      };

  factory WrappedGenreCrossover.fromJson(Map<String, dynamic> json) =>
      WrappedGenreCrossover(
        fromGenre: json['fromGenre'] as String? ?? '',
        toGenre: json['toGenre'] as String? ?? '',
        transitions: (json['transitions'] as num?)?.toInt() ?? 0,
        bridgeArtists: (json['bridgeArtists'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
      );
}

class WrappedGenreDna {
  const WrappedGenreDna({
    required this.families,
    required this.topSubGenres,
    required this.diversityScore,
    required this.diversityTier,
    required this.uniqueGenreCount,
    this.crossovers = const [],
  });

  final List<WrappedGenreFamily> families;
  final List<WrappedGenreSlice> topSubGenres;
  final int diversityScore;
  final String diversityTier;
  final int uniqueGenreCount;
  final List<WrappedGenreCrossover> crossovers;

  Map<String, dynamic> toJson() => {
        'families': families.map((f) => f.toJson()).toList(),
        'topSubGenres': topSubGenres.map((s) => s.toJson()).toList(),
        'diversityScore': diversityScore,
        'diversityTier': diversityTier,
        'uniqueGenreCount': uniqueGenreCount,
        'crossovers': crossovers.map((c) => c.toJson()).toList(),
      };

  factory WrappedGenreDna.fromJson(Map<String, dynamic> json) =>
      WrappedGenreDna(
        families: (json['families'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WrappedGenreFamily.fromJson)
            .toList(),
        topSubGenres: (json['topSubGenres'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WrappedGenreSlice.fromJson)
            .toList(),
        diversityScore: (json['diversityScore'] as num?)?.toInt() ?? 0,
        diversityTier: json['diversityTier'] as String? ?? 'Explorer',
        uniqueGenreCount: (json['uniqueGenreCount'] as num?)?.toInt() ?? 0,
        crossovers: (json['crossovers'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WrappedGenreCrossover.fromJson)
            .toList(),
      );
}

class WrappedSeasonBucket {
  const WrappedSeasonBucket({
    required this.key,
    required this.label,
    required this.listenedMs,
    required this.plays,
    this.topFamily,
    this.topSubGenre,
    this.topArtist,
    this.signatureTrack,
  });

  final String key;
  final String label;
  final int listenedMs;
  final int plays;
  final String? topFamily;
  final String? topSubGenre;
  final String? topArtist;
  final WrappedTrackRef? signatureTrack;

  Map<String, dynamic> toJson() => {
        'key': key,
        'label': label,
        'listenedMs': listenedMs,
        'plays': plays,
        if (topFamily != null) 'topFamily': topFamily,
        if (topSubGenre != null) 'topSubGenre': topSubGenre,
        if (topArtist != null) 'topArtist': topArtist,
        if (signatureTrack != null) 'signatureTrack': signatureTrack!.toJson(),
      };

  factory WrappedSeasonBucket.fromJson(Map<String, dynamic> json) =>
      WrappedSeasonBucket(
        key: json['key'] as String? ?? '',
        label: json['label'] as String? ?? '',
        listenedMs: (json['listenedMs'] as num?)?.toInt() ?? 0,
        plays: (json['plays'] as num?)?.toInt() ?? 0,
        topFamily: json['topFamily'] as String?,
        topSubGenre: json['topSubGenre'] as String?,
        topArtist: json['topArtist'] as String?,
        signatureTrack: json['signatureTrack'] is Map<String, dynamic>
            ? WrappedTrackRef.fromJson(
                json['signatureTrack'] as Map<String, dynamic>)
            : null,
      );
}

class WrappedSeasons {
  const WrappedSeasons({
    required this.buckets,
    this.seasons = const [],
    this.headline,
  });

  final List<WrappedSeasonBucket> buckets;
  final List<WrappedSeasonBucket> seasons;
  final String? headline;

  Map<String, dynamic> toJson() => {
        'buckets': buckets.map((b) => b.toJson()).toList(),
        'seasons': seasons.map((s) => s.toJson()).toList(),
        if (headline != null) 'headline': headline,
      };

  factory WrappedSeasons.fromJson(Map<String, dynamic> json) => WrappedSeasons(
        buckets: (json['buckets'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WrappedSeasonBucket.fromJson)
            .toList(),
        seasons: (json['seasons'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WrappedSeasonBucket.fromJson)
            .toList(),
        headline: json['headline'] as String?,
      );
}

class WrappedDaypart {
  const WrappedDaypart({
    required this.id,
    required this.label,
    required this.hoursLabel,
    required this.listenedMs,
    required this.share,
    this.topFamily,
    this.topGenre,
    this.topArtist,
    this.signatureTrack,
  });

  final String id;
  final String label;
  final String hoursLabel;
  final int listenedMs;
  final double share;
  final String? topFamily;
  final String? topGenre;
  final String? topArtist;
  final WrappedTrackRef? signatureTrack;

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'hoursLabel': hoursLabel,
        'listenedMs': listenedMs,
        'share': share,
        if (topFamily != null) 'topFamily': topFamily,
        if (topGenre != null) 'topGenre': topGenre,
        if (topArtist != null) 'topArtist': topArtist,
        if (signatureTrack != null) 'signatureTrack': signatureTrack!.toJson(),
      };

  factory WrappedDaypart.fromJson(Map<String, dynamic> json) => WrappedDaypart(
        id: json['id'] as String? ?? '',
        label: json['label'] as String? ?? '',
        hoursLabel: json['hoursLabel'] as String? ?? '',
        listenedMs: (json['listenedMs'] as num?)?.toInt() ?? 0,
        share: (json['share'] as num?)?.toDouble() ?? 0,
        topFamily: json['topFamily'] as String?,
        topGenre: json['topGenre'] as String?,
        topArtist: json['topArtist'] as String?,
        signatureTrack: json['signatureTrack'] is Map<String, dynamic>
            ? WrappedTrackRef.fromJson(
                json['signatureTrack'] as Map<String, dynamic>)
            : null,
      );
}

class WrappedCircadian {
  const WrappedCircadian({
    required this.hourlyMs,
    required this.peakHour,
    required this.windows,
    this.weekdayTopGenre,
    this.weekendTopGenre,
    this.weekdayAvgDailyMs = 0,
    this.weekendAvgDailyMs = 0,
  });

  final List<int> hourlyMs;
  final int peakHour;
  final List<WrappedDaypart> windows;
  final String? weekdayTopGenre;
  final String? weekendTopGenre;
  final int weekdayAvgDailyMs;
  final int weekendAvgDailyMs;

  Map<String, dynamic> toJson() => {
        'hourlyMs': hourlyMs,
        'peakHour': peakHour,
        'windows': windows.map((w) => w.toJson()).toList(),
        if (weekdayTopGenre != null) 'weekdayTopGenre': weekdayTopGenre,
        if (weekendTopGenre != null) 'weekendTopGenre': weekendTopGenre,
        'weekdayAvgDailyMs': weekdayAvgDailyMs,
        'weekendAvgDailyMs': weekendAvgDailyMs,
      };

  factory WrappedCircadian.fromJson(Map<String, dynamic> json) =>
      WrappedCircadian(
        hourlyMs: (json['hourlyMs'] as List<dynamic>? ?? const [])
            .whereType<num>()
            .map((n) => n.toInt())
            .toList(),
        peakHour: (json['peakHour'] as num?)?.toInt() ?? 0,
        windows: (json['windows'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WrappedDaypart.fromJson)
            .toList(),
        weekdayTopGenre: json['weekdayTopGenre'] as String?,
        weekendTopGenre: json['weekendTopGenre'] as String?,
        weekdayAvgDailyMs: (json['weekdayAvgDailyMs'] as num?)?.toInt() ?? 0,
        weekendAvgDailyMs: (json['weekendAvgDailyMs'] as num?)?.toInt() ?? 0,
      );
}

class WrappedDecadeBucket {
  const WrappedDecadeBucket({
    required this.decade,
    required this.label,
    required this.listenedMs,
    required this.plays,
    required this.share,
    this.definingAlbum,
  });

  final int decade;
  final String label;
  final int listenedMs;
  final int plays;
  final double share;
  final WrappedAlbumStat? definingAlbum;

  Map<String, dynamic> toJson() => {
        'decade': decade,
        'label': label,
        'listenedMs': listenedMs,
        'plays': plays,
        'share': share,
        if (definingAlbum != null) 'definingAlbum': definingAlbum!.toJson(),
      };

  factory WrappedDecadeBucket.fromJson(Map<String, dynamic> json) =>
      WrappedDecadeBucket(
        decade: (json['decade'] as num?)?.toInt() ?? 2020,
        label: json['label'] as String? ?? '2020s',
        listenedMs: (json['listenedMs'] as num?)?.toInt() ?? 0,
        plays: (json['plays'] as num?)?.toInt() ?? 0,
        share: (json['share'] as num?)?.toDouble() ?? 0,
        definingAlbum: json['definingAlbum'] is Map<String, dynamic>
            ? WrappedAlbumStat.fromJson(
                json['definingAlbum'] as Map<String, dynamic>)
            : null,
      );
}

class WrappedTimeMachine {
  const WrappedTimeMachine({
    required this.medianYear,
    required this.averageYear,
    required this.eraLabel,
    required this.decades,
    this.oldestHeavyAlbum,
    this.newestHeavyAlbum,
  });

  final int medianYear;
  final int averageYear;
  final String eraLabel;
  final List<WrappedDecadeBucket> decades;
  final WrappedAlbumStat? oldestHeavyAlbum;
  final WrappedAlbumStat? newestHeavyAlbum;

  Map<String, dynamic> toJson() => {
        'medianYear': medianYear,
        'averageYear': averageYear,
        'eraLabel': eraLabel,
        'decades': decades.map((d) => d.toJson()).toList(),
        if (oldestHeavyAlbum != null)
          'oldestHeavyAlbum': oldestHeavyAlbum!.toJson(),
        if (newestHeavyAlbum != null)
          'newestHeavyAlbum': newestHeavyAlbum!.toJson(),
      };

  factory WrappedTimeMachine.fromJson(Map<String, dynamic> json) =>
      WrappedTimeMachine(
        medianYear: (json['medianYear'] as num?)?.toInt() ?? 2020,
        averageYear: (json['averageYear'] as num?)?.toInt() ?? 2020,
        eraLabel: json['eraLabel'] as String? ?? 'Modern Era',
        decades: (json['decades'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WrappedDecadeBucket.fromJson)
            .toList(),
        oldestHeavyAlbum: json['oldestHeavyAlbum'] is Map<String, dynamic>
            ? WrappedAlbumStat.fromJson(
                json['oldestHeavyAlbum'] as Map<String, dynamic>)
            : null,
        newestHeavyAlbum: json['newestHeavyAlbum'] is Map<String, dynamic>
            ? WrappedAlbumStat.fromJson(
                json['newestHeavyAlbum'] as Map<String, dynamic>)
            : null,
      );
}

class WrappedBreakout {
  const WrappedBreakout({
    required this.name,
    required this.currentMs,
    required this.previousMs,
    required this.deltaMs,
    this.isNewDiscovery = false,
  });

  final String name;
  final int currentMs;
  final int previousMs;
  final int deltaMs;
  final bool isNewDiscovery;

  Map<String, dynamic> toJson() => {
        'name': name,
        'currentMs': currentMs,
        'previousMs': previousMs,
        'deltaMs': deltaMs,
        'isNewDiscovery': isNewDiscovery,
      };

  factory WrappedBreakout.fromJson(Map<String, dynamic> json) =>
      WrappedBreakout(
        name: json['name'] as String? ?? '',
        currentMs: (json['currentMs'] as num?)?.toInt() ?? 0,
        previousMs: (json['previousMs'] as num?)?.toInt() ?? 0,
        deltaMs: (json['deltaMs'] as num?)?.toInt() ?? 0,
        isNewDiscovery: json['isNewDiscovery'] == true,
      );
}

class WrappedObsessions {
  const WrappedObsessions({
    required this.topSongs,
    required this.topArtists,
    required this.topAlbums,
    this.repeatAnthem,
    this.repeatAnthemPeakDayPlays = 0,
    this.repeatAnthemDay,
    this.lateNightTrack,
    this.lateNightTrackPlays = 0,
    this.top5ArtistsShare = 0,
    this.breakoutGenre,
    this.breakoutArtist,
    this.albumPuristShare = 0,
  });

  final List<WrappedTrackRef> topSongs;
  final List<WrappedArtistStat> topArtists;
  final List<WrappedAlbumStat> topAlbums;
  final WrappedTrackRef? repeatAnthem;
  final int repeatAnthemPeakDayPlays;
  final String? repeatAnthemDay;
  final WrappedTrackRef? lateNightTrack;
  final int lateNightTrackPlays;
  final double top5ArtistsShare;
  final WrappedBreakout? breakoutGenre;
  final WrappedBreakout? breakoutArtist;
  final double albumPuristShare;

  Map<String, dynamic> toJson() => {
        'topSongs': topSongs.map((s) => s.toJson()).toList(),
        'topArtists': topArtists.map((a) => a.toJson()).toList(),
        'topAlbums': topAlbums.map((a) => a.toJson()).toList(),
        if (repeatAnthem != null) 'repeatAnthem': repeatAnthem!.toJson(),
        'repeatAnthemPeakDayPlays': repeatAnthemPeakDayPlays,
        if (repeatAnthemDay != null) 'repeatAnthemDay': repeatAnthemDay,
        if (lateNightTrack != null) 'lateNightTrack': lateNightTrack!.toJson(),
        if (lateNightTrackPlays > 0) 'lateNightTrackPlays': lateNightTrackPlays,
        if (top5ArtistsShare > 0) 'top5ArtistsShare': top5ArtistsShare,
        if (breakoutGenre != null) 'breakoutGenre': breakoutGenre!.toJson(),
        if (breakoutArtist != null) 'breakoutArtist': breakoutArtist!.toJson(),
        'albumPuristShare': albumPuristShare,
      };

  factory WrappedObsessions.fromJson(Map<String, dynamic> json) =>
      WrappedObsessions(
        topSongs: (json['topSongs'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WrappedTrackRef.fromJson)
            .toList(),
        topArtists: (json['topArtists'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WrappedArtistStat.fromJson)
            .toList(),
        topAlbums: (json['topAlbums'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WrappedAlbumStat.fromJson)
            .toList(),
        repeatAnthem: json['repeatAnthem'] is Map<String, dynamic>
            ? WrappedTrackRef.fromJson(
                json['repeatAnthem'] as Map<String, dynamic>)
            : null,
        repeatAnthemPeakDayPlays:
            (json['repeatAnthemPeakDayPlays'] as num?)?.toInt() ?? 0,
        repeatAnthemDay: json['repeatAnthemDay'] as String?,
        lateNightTrack: json['lateNightTrack'] is Map<String, dynamic>
            ? WrappedTrackRef.fromJson(
                json['lateNightTrack'] as Map<String, dynamic>)
            : null,
        lateNightTrackPlays:
            (json['lateNightTrackPlays'] as num?)?.toInt() ?? 0,
        top5ArtistsShare: (json['top5ArtistsShare'] as num?)?.toDouble() ?? 0,
        breakoutGenre: json['breakoutGenre'] is Map<String, dynamic>
            ? WrappedBreakout.fromJson(
                json['breakoutGenre'] as Map<String, dynamic>)
            : null,
        breakoutArtist: json['breakoutArtist'] is Map<String, dynamic>
            ? WrappedBreakout.fromJson(
                json['breakoutArtist'] as Map<String, dynamic>)
            : null,
        albumPuristShare: (json['albumPuristShare'] as num?)?.toDouble() ?? 0,
      );
}

class WrappedArchetype {
  const WrappedArchetype({
    required this.title,
    required this.tagline,
    required this.paletteId,
    required this.traits,
    this.featuredTrack,
  });

  final String title;
  final String tagline;
  final String paletteId;
  final List<String> traits;
  final WrappedTrackRef? featuredTrack;

  Map<String, dynamic> toJson() => {
        'title': title,
        'tagline': tagline,
        'paletteId': paletteId,
        'traits': traits,
        if (featuredTrack != null) 'featuredTrack': featuredTrack!.toJson(),
      };

  factory WrappedArchetype.fromJson(Map<String, dynamic> json) =>
      WrappedArchetype(
        title: json['title'] as String? ?? 'Music Devotee',
        tagline: json['tagline'] as String? ?? '',
        paletteId: json['paletteId'] as String? ?? 'vermilion',
        traits: (json['traits'] as List<dynamic>? ?? const [])
            .whereType<String>()
            .toList(),
        featuredTrack: json['featuredTrack'] is Map<String, dynamic>
            ? WrappedTrackRef.fromJson(
                json['featuredTrack'] as Map<String, dynamic>)
            : null,
      );
}

class WrappedReport {
  const WrappedReport({
    required this.scope,
    this.year,
    required this.includeImported,
    required this.hasSpotifyImport,
    required this.generatedAtMs,
    required this.isEligible,
    this.minPlaysRequired = 15,
    this.genreTagCoverage = 0,
    this.yearTagCoverage = 0,
    required this.pulse,
    this.genreDna,
    this.seasons,
    this.circadian,
    this.timeMachine,
    required this.obsessions,
    required this.archetype,
  });

  final WrappedScope scope;
  final int? year;
  final bool includeImported;
  final bool hasSpotifyImport;
  final int generatedAtMs;
  final bool isEligible;
  final int minPlaysRequired;
  final double genreTagCoverage;
  final double yearTagCoverage;
  final WrappedPulse pulse;
  final WrappedGenreDna? genreDna;
  final WrappedSeasons? seasons;
  final WrappedCircadian? circadian;
  final WrappedTimeMachine? timeMachine;
  final WrappedObsessions obsessions;
  final WrappedArchetype archetype;

  String get periodLabel =>
      scope == WrappedScope.allTime ? 'All-Time DNA' : '${year ?? DateTime.now().year}';

  String get playlistName => scope == WrappedScope.allTime
      ? 'Ariami All-Time DNA'
      : 'Ariami Wrapped ${year ?? DateTime.now().year}';

  List<String> get playableTopSongIds => obsessions.topSongs
      .where((song) => song.isPlayable && song.songId.isNotEmpty)
      .map((song) => song.songId)
      .toList();

  Map<String, dynamic> toJson() => {
        'scope': scope.wire,
        if (year != null) 'year': year,
        'includeImported': includeImported,
        'hasSpotifyImport': hasSpotifyImport,
        'generatedAtMs': generatedAtMs,
        'isEligible': isEligible,
        'minPlaysRequired': minPlaysRequired,
        'genreTagCoverage': genreTagCoverage,
        'yearTagCoverage': yearTagCoverage,
        'pulse': pulse.toJson(),
        if (genreDna != null) 'genreDna': genreDna!.toJson(),
        if (seasons != null) 'seasons': seasons!.toJson(),
        if (circadian != null) 'circadian': circadian!.toJson(),
        if (timeMachine != null) 'timeMachine': timeMachine!.toJson(),
        'obsessions': obsessions.toJson(),
        'archetype': archetype.toJson(),
      };

  factory WrappedReport.fromJson(Map<String, dynamic> json) => WrappedReport(
        scope: WrappedScope.fromWire(json['scope'] as String?),
        year: (json['year'] as num?)?.toInt(),
        includeImported: json['includeImported'] != false,
        hasSpotifyImport: json['hasSpotifyImport'] == true,
        generatedAtMs: (json['generatedAtMs'] as num?)?.toInt() ?? 0,
        isEligible: json['isEligible'] == true,
        minPlaysRequired: (json['minPlaysRequired'] as num?)?.toInt() ?? 15,
        genreTagCoverage: (json['genreTagCoverage'] as num?)?.toDouble() ?? 0,
        yearTagCoverage: (json['yearTagCoverage'] as num?)?.toDouble() ?? 0,
        pulse: WrappedPulse.fromJson(
            (json['pulse'] as Map<String, dynamic>?) ?? const {}),
        genreDna: json['genreDna'] is Map<String, dynamic>
            ? WrappedGenreDna.fromJson(json['genreDna'] as Map<String, dynamic>)
            : null,
        seasons: json['seasons'] is Map<String, dynamic>
            ? WrappedSeasons.fromJson(json['seasons'] as Map<String, dynamic>)
            : null,
        circadian: json['circadian'] is Map<String, dynamic>
            ? WrappedCircadian.fromJson(
                json['circadian'] as Map<String, dynamic>)
            : null,
        timeMachine: json['timeMachine'] is Map<String, dynamic>
            ? WrappedTimeMachine.fromJson(
                json['timeMachine'] as Map<String, dynamic>)
            : null,
        obsessions: WrappedObsessions.fromJson(
            (json['obsessions'] as Map<String, dynamic>?) ?? const {}),
        archetype: WrappedArchetype.fromJson(
            (json['archetype'] as Map<String, dynamic>?) ?? const {}),
      );
}

Map<String, double> _doubleMap(Object? raw) {
  if (raw is! Map) return const {};
  return {
    for (final entry in raw.entries)
      if (entry.key is String && entry.value is num)
        entry.key as String: (entry.value as num).toDouble(),
  };
}
