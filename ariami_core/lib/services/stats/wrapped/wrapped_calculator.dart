library;

import 'dart:math' as math;

import 'package:ariami_core/models/listening_stats_models.dart';
import 'package:ariami_core/models/wrapped_models.dart';
import 'package:ariami_core/services/stats/credited_artist_splitter.dart';
import 'package:ariami_core/services/stats/song_rollup_merger.dart';
import 'package:ariami_core/services/stats/stats_local_day.dart';
import 'package:ariami_core/services/stats/wrapped/genre_taxonomy.dart';

class WrappedTrackMeta {
  const WrappedTrackMeta({
    this.songId,
    this.title,
    this.artist,
    this.genre,
    this.albumId,
    this.albumTitle,
    this.albumYear,
    this.albumTrackCount = 0,
    this.isPlayable = false,
  });

  final String? songId;
  final String? title;
  final String? artist;
  final String? genre;
  final String? albumId;
  final String? albumTitle;
  final int? albumYear;
  final int albumTrackCount;
  final bool isPlayable;
}

class WrappedPreviousBaseline {
  const WrappedPreviousBaseline({
    this.genreMs = const {},
    this.artistMs = const {},
  });

  final Map<String, int> genreMs;
  final Map<String, int> artistMs;

  bool get hasData => genreMs.isNotEmpty || artistMs.isNotEmpty;
}

class WrappedCalculator {
  WrappedCalculator({CreditedArtistSplitter? splitter})
      : _splitter = splitter ?? CreditedArtistSplitter();

  final CreditedArtistSplitter _splitter;

  static const int minPlaysThreshold = 15;
  static const double minTagCoverage = 0.20;
  static const int _sessionGapMs = 20 * 60 * 1000;

  static const List<String> _monthLabels = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  WrappedReport compute({
    required List<ListeningEvent> events,
    required Map<String, WrappedTrackMeta> trackMetaById,
    required WrappedScope scope,
    int? year,
    required bool includeImported,
    required bool hasSpotifyImport,
    WrappedPreviousBaseline? previousBaseline,
    int? nowMs,
  }) {
    final generatedAtMs = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;

    var totalListenedMs = 0;
    var totalPlays = 0;
    var genreTaggedPlays = 0;
    var yearTaggedPlays = 0;

    final songs = <String, _SongAcc>{};
    final artists = <String, _ArtistAcc>{};
    final albums = <String, _AlbumAcc>{};
    final days = <String, _DayAcc>{};
    final sources = <String, int>{};
    final clients = <String, int>{};
    final families = <String, _FamilyAcc>{};
    final subGenres = <String, _SubGenreAcc>{};
    final buckets = <String, _BucketAcc>{};
    final seasonBuckets = <int, _BucketAcc>{};
    final hourlyMs = List<int>.filled(24, 0);
    final weekdayMs = List<int>.filled(7, 0);
    final dayparts = <String, _DaypartAcc>{
      'morning': _DaypartAcc('morning', 'Morning', '5 AM – 12 PM'),
      'afternoon': _DaypartAcc('afternoon', 'Afternoon', '12 PM – 5 PM'),
      'evening': _DaypartAcc('evening', 'Evening', '5 PM – 10 PM'),
      'late_night': _DaypartAcc('late_night', 'Late Night', '10 PM – 5 AM'),
    };
    final weekdayGenres = <String, int>{};
    final weekendGenres = <String, int>{};
    final weekdayDays = <String, int>{};
    final weekendDays = <String, int>{};
    final yearWeights = <int, int>{};
    final decades = <int, _DecadeAcc>{};
    final crossoverCounts = <String, _CrossoverAcc>{};
    final songDayPlays = <String, Map<String, int>>{};
    final lateNightSongPlays = <String, int>{};

    // First played song of the period & continuous listening sessions.
    String? firstSongId;
    String? firstSongDay;
    int? firstSongOccurredAt;
    var curSessionMs = 0;
    var curSessionTracks = 0;
    String? curSessionDay;
    int? lastEventOccurredAt;
    var bestSessionMs = 0;
    var bestSessionTracks = 0;
    String? bestSessionDay;

    // Track ordered play events for session genre crossovers.
    String? prevSubGenre;
    String? prevArtist;
    int? prevPlayOccurredAt;

    final metaByCanonicalKey = <String, ({String songId, WrappedTrackMeta meta})>{};
    for (final entry in trackMetaById.entries) {
      final m = entry.value;
      final key = canonicalTrackKey(m.title, m.artist, splitter: _splitter);
      if (key == null) continue;
      final existing = metaByCanonicalKey[key];
      final mHasAlbum = m.albumId?.isNotEmpty == true;
      final eHasAlbum = existing?.meta.albumId?.isNotEmpty == true;
      if (existing == null ||
          (m.isPlayable && !existing.meta.isPlayable) ||
          (mHasAlbum && !eHasAlbum)) {
        metaByCanonicalKey[key] = (songId: m.songId ?? entry.key, meta: m);
      }
    }

    for (final event in events) {
      if (event.eventId.startsWith('baseline:')) continue;
      if (!includeImported && event.eventId.startsWith('spotify:')) continue;

      final ms = event.listenedMs > 0 ? event.listenedMs : 0;
      final plays = event.plays > 0 ? event.plays : 0;
      if (ms == 0 && plays == 0) continue;

      totalListenedMs += ms;
      totalPlays += plays;

      final local = DateTime.fromMillisecondsSinceEpoch(
        event.occurredAtMs,
        isUtc: true,
      ).add(Duration(minutes: event.tzOffsetMinutes));
      final localDay = statsLocalDay(event.occurredAtMs, event.tzOffsetMinutes);

      final title = event.songTitle?.trim().isNotEmpty == true
          ? event.songTitle!.trim()
          : 'Unknown Track';
      final artistDisplay = event.songArtist?.trim().isNotEmpty == true
          ? event.songArtist!.trim()
          : (event.albumArtist?.trim().isNotEmpty == true
              ? event.albumArtist!.trim()
              : 'Unknown Artist');

      var meta = trackMetaById[event.songId];
      var effectiveSongId = event.songId;
      if (meta == null) {
        final key = canonicalTrackKey(
          event.songTitle,
          event.songArtist ?? event.albumArtist,
          splitter: _splitter,
        );
        final matched = key == null ? null : metaByCanonicalKey[key];
        if (matched != null) {
          meta = matched.meta;
          effectiveSongId = matched.songId;
        }
      }

      final resolvedGenres = GenreTaxonomy.resolveAll(meta?.genre);
      final primaryGenre = resolvedGenres.isNotEmpty ? resolvedGenres.first : null;
      final albumYear = _validYear(meta?.albumYear);
      final albumId = (meta?.albumId?.isNotEmpty == true)
          ? meta!.albumId
          : (event.albumId?.isNotEmpty == true ? event.albumId : null);
      final albumTitle = (meta?.albumTitle?.isNotEmpty == true)
          ? meta!.albumTitle
          : (event.album?.isNotEmpty == true ? event.album : null);
      final isPlayable = meta?.isPlayable ?? false;

      if (plays > 0 && primaryGenre != null) genreTaggedPlays += plays;
      if (plays > 0 && albumYear != null) yearTaggedPlays += plays;

      // Song rollup
      final songAcc = songs.putIfAbsent(
        effectiveSongId,
        () => _SongAcc(
          songId: effectiveSongId,
          title: title,
          artist: artistDisplay,
          albumId: albumId,
          album: albumTitle,
          genre: primaryGenre?.subGenre,
          year: albumYear,
          isPlayable: isPlayable,
        ),
      );
      songAcc.add(
        plays: plays,
        ms: ms,
        month: local.month,
        albumId: albumId,
        album: albumTitle,
        genre: primaryGenre?.subGenre,
        year: albumYear,
        isPlayable: isPlayable,
      );

      if (plays > 0) {
        final dayMap = songDayPlays.putIfAbsent(effectiveSongId, () => {});
        dayMap.update(localDay, (v) => v + plays, ifAbsent: () => plays);
        if (firstSongOccurredAt == null ||
            event.occurredAtMs < firstSongOccurredAt) {
          firstSongOccurredAt = event.occurredAtMs;
          firstSongId = effectiveSongId;
          firstSongDay = localDay;
        }
        if (local.hour < 5) {
          lateNightSongPlays.update(
            effectiveSongId,
            (v) => v + plays,
            ifAbsent: () => plays,
          );
        }
      }

      // Continuous listening sessions (events within 20 min gap)
      if (lastEventOccurredAt == null ||
          (event.occurredAtMs - lastEventOccurredAt).abs() > _sessionGapMs) {
        if (curSessionMs > bestSessionMs) {
          bestSessionMs = curSessionMs;
          bestSessionTracks = curSessionTracks;
          bestSessionDay = curSessionDay;
        }
        curSessionMs = ms;
        curSessionTracks = plays;
        curSessionDay = localDay;
      } else {
        curSessionMs += ms;
        curSessionTracks += plays;
      }
      lastEventOccurredAt = event.occurredAtMs;

      // Credited artists
      final credits = _splitter.split(artistDisplay);
      final effectiveCredits = credits.isEmpty
          ? [CreditedArtist(key: normalizeArtistKey(artistDisplay), display: artistDisplay, ordinal: 0)]
          : credits;
      for (final credit in effectiveCredits) {
        if (credit.key.isEmpty) continue;
        final artistAcc = artists.putIfAbsent(
          credit.key,
          () => _ArtistAcc(credit.display),
        );
        artistAcc.add(
          plays: plays,
          ms: ms,
          month: local.month,
          genre: primaryGenre?.subGenre,
          songId: effectiveSongId,
          songTitle: title,
          albumId: albumId,
        );
      }

      // Album rollup
      final albumKey = statsAlbumKey(albumId, albumTitle);
      if (albumKey != null && albumTitle != null && albumTitle.isNotEmpty) {
        final albumAcc = albums.putIfAbsent(
          albumKey,
          () => _AlbumAcc(
            key: albumKey,
            albumId: albumId,
            title: albumTitle,
            artist: event.albumArtist?.trim().isNotEmpty == true
                ? event.albumArtist!.trim()
                : artistDisplay,
            year: albumYear,
            totalTracks: meta?.albumTrackCount ?? 0,
          ),
        );
        albumAcc.add(
          plays: plays,
          ms: ms,
          songId: effectiveSongId,
          genre: primaryGenre?.subGenre,
        );
      }

      // Day rollup
      final dayAcc = days.putIfAbsent(localDay, () => _DayAcc(localDay));
      dayAcc.add(
        plays: plays,
        ms: ms,
        songId: effectiveSongId,
        artist: effectiveCredits.first.display,
        genre: primaryGenre?.subGenre,
      );

      // Sources & clients
      if (ms > 0) {
        final src = event.sourceKind?.trim().toLowerCase();
        if (src != null && src.isNotEmpty) {
          sources.update(src, (v) => v + ms, ifAbsent: () => ms);
        }
        final client = event.clientKind?.trim().toLowerCase();
        if (client != null && client.isNotEmpty) {
          clients.update(client, (v) => v + ms, ifAbsent: () => ms);
        }
      }

      // Genres (split weight evenly across multi-tag tracks only for family/sub-genre)
      if (resolvedGenres.isNotEmpty) {
        final seenFamilies = <String>{};
        for (final g in resolvedGenres) {
          final subAcc = subGenres.putIfAbsent(
            g.subGenre,
            () => _SubGenreAcc(name: g.subGenre, family: g.family),
          );
          subAcc.add(
            plays: plays,
            ms: ms,
            artist: effectiveCredits.first.display,
            songId: effectiveSongId,
          );
          if (seenFamilies.add(g.family)) {
            final famAcc = families.putIfAbsent(
              g.family,
              () => _FamilyAcc(name: g.family, paletteId: g.paletteId),
            );
            famAcc.add(
              plays: plays,
              ms: ms,
              subGenre: g.subGenre,
              artist: effectiveCredits.first.display,
              songId: effectiveSongId,
            );
          }
        }
      }

      // Session genre crossovers (play markers ordered in time)
      if (plays > 0 && primaryGenre != null) {
        final currSub = primaryGenre.subGenre;
        final currArtist = effectiveCredits.first.display;
        if (prevSubGenre != null &&
            prevPlayOccurredAt != null &&
            (event.occurredAtMs - prevPlayOccurredAt).abs() <= _sessionGapMs &&
            prevSubGenre != currSub) {
          final pair = [prevSubGenre, currSub]..sort();
          final pairKey = '${pair[0]}||${pair[1]}';
          final acc = crossoverCounts.putIfAbsent(
            pairKey,
            () => _CrossoverAcc(pair[0], pair[1]),
          );
          acc.count++;
          if (prevArtist != null && prevArtist != currArtist) {
            acc.addArtist(currArtist);
            acc.addArtist(prevArtist);
          } else {
            acc.addArtist(currArtist);
          }
        }
        prevSubGenre = currSub;
        prevArtist = currArtist;
        prevPlayOccurredAt = event.occurredAtMs;
      }

      // Evolution buckets (months for year scope, years for allTime)
      final bucketKey = scope == WrappedScope.allTime
          ? '${local.year}'
          : local.month.toString().padLeft(2, '0');
      final bucketLabel = scope == WrappedScope.allTime
          ? '${local.year}'
          : _monthLabels[local.month - 1];
      final bucket = buckets.putIfAbsent(
        bucketKey,
        () => _BucketAcc(bucketKey, bucketLabel),
      );
      bucket.add(
        plays: plays,
        ms: ms,
        family: primaryGenre?.family,
        subGenre: primaryGenre?.subGenre,
        artist: effectiveCredits.first.display,
        songId: effectiveSongId,
      );

      if (scope == WrappedScope.year) {
        final seasonIdx = _seasonIndex(local.month);
        final sBucket = seasonBuckets.putIfAbsent(
          seasonIdx,
          () => _BucketAcc('s$seasonIdx', _seasonName(seasonIdx)),
        );
        sBucket.add(
          plays: plays,
          ms: ms,
          family: primaryGenre?.family,
          subGenre: primaryGenre?.subGenre,
          artist: effectiveCredits.first.display,
          songId: effectiveSongId,
        );
      }

      // Circadian & weekday/weekend
      final weight = ms > 0 ? ms : plays * 180000;
      hourlyMs[local.hour] += ms;
      weekdayMs[local.weekday - 1] += ms;
      final dpKey = _daypartId(local.hour);
      dayparts[dpKey]!.add(
        ms: ms,
        weight: weight,
        family: primaryGenre?.family,
        genre: primaryGenre?.subGenre,
        artist: effectiveCredits.first.display,
        songId: effectiveSongId,
      );

      final isWeekend =
          local.weekday == DateTime.saturday || local.weekday == DateTime.sunday;
      if (isWeekend) {
        weekendDays.update(localDay, (v) => v + ms, ifAbsent: () => ms);
        if (primaryGenre != null) {
          weekendGenres.update(
            primaryGenre.subGenre,
            (v) => v + weight,
            ifAbsent: () => weight,
          );
        }
      } else {
        weekdayDays.update(localDay, (v) => v + ms, ifAbsent: () => ms);
        if (primaryGenre != null) {
          weekdayGenres.update(
            primaryGenre.subGenre,
            (v) => v + weight,
            ifAbsent: () => weight,
          );
        }
      }

      // Release year & decades
      if (albumYear != null) {
        yearWeights.update(albumYear, (v) => v + weight, ifAbsent: () => weight);
        final dec = (albumYear ~/ 10) * 10;
        final decAcc = decades.putIfAbsent(dec, () => _DecadeAcc(dec));
        decAcc.add(plays: plays, ms: ms, albumKey: albumKey);
      }
    }

    final isEligible = totalPlays >= minPlaysThreshold;
    final genreCoverage =
        totalPlays > 0 ? (genreTaggedPlays / totalPlays).clamp(0.0, 1.0) : 0.0;
    final yearCoverage =
        totalPlays > 0 ? (yearTaggedPlays / totalPlays).clamp(0.0, 1.0) : 0.0;

    // Build top lists
    final rankedSongs = songs.values.where((s) => s.plays > 0).toList()
      ..sort((a, b) => _cmpByMsThenPlays(a.ms, a.plays, b.ms, b.plays));
    final topSongs = rankedSongs.take(50).map((s) => s.toRef()).toList();
    final songRefById = {for (final s in songs.values) s.songId: s.toRef()};

    final rankedArtists = artists.values.where((a) => a.plays > 0).toList()
      ..sort((a, b) => _cmpByMsThenPlays(a.ms, a.plays, b.ms, b.plays));
    final totalArtistMs = totalListenedMs > 0 ? totalListenedMs : 1;
    final topArtists = rankedArtists
        .take(10)
        .map((a) => a.toStat(totalArtistMs))
        .toList();

    final rankedAlbums = albums.values.where((a) => a.plays > 0).toList()
      ..sort((a, b) => _cmpByMsThenPlays(a.ms, a.plays, b.ms, b.plays));
    final topAlbums = rankedAlbums.take(10).map((a) => a.toStat()).toList();
    final albumStatByKey = {for (final a in albums.values) a.key: a.toStat()};

    // Pulse
    final sortedDays = days.keys.toList()..sort();
    final longestStreak = _longestDayStreak(sortedDays);
    final biggestDayAcc = days.values.isEmpty
        ? null
        : (days.values.toList()
              ..sort((a, b) => _cmpByMsThenPlays(a.ms, a.plays, b.ms, b.plays)))
            .first;
    final biggestDay = biggestDayAcc == null
        ? null
        : WrappedBiggestDay(
            localDay: biggestDayAcc.localDay,
            listenedMs: biggestDayAcc.ms,
            plays: biggestDayAcc.plays,
            topGenre: _topKey(biggestDayAcc.genreMs),
            topArtist: _topKey(biggestDayAcc.artistMs),
            topTrack: _pickTrack(biggestDayAcc.songMs, songRefById),
          );

    if (curSessionMs > bestSessionMs) {
      bestSessionMs = curSessionMs;
      bestSessionTracks = curSessionTracks;
      bestSessionDay = curSessionDay;
    }

    final pulse = WrappedPulse(
      totalListenedMs: totalListenedMs,
      totalPlays: totalPlays,
      uniqueSongs: rankedSongs.length,
      uniqueArtists: rankedArtists.length,
      uniqueAlbums: rankedAlbums.length,
      activeDays: days.length,
      longestStreakDays: longestStreak,
      biggestDay: biggestDay,
      sourceShares: _normalizeShares(sources),
      clientShares: _normalizeShares(clients),
      weekdayMs: weekdayMs,
      longestSessionMs: bestSessionMs,
      longestSessionTracks: bestSessionTracks,
      longestSessionDay: bestSessionDay,
      firstTrack: firstSongId == null ? null : songRefById[firstSongId],
      firstTrackDay: firstSongDay,
    );

    // Genre DNA (only when >=20% of plays carry a genre tag)
    WrappedGenreDna? genreDna;
    if (genreCoverage >= minTagCoverage && families.isNotEmpty) {
      final famList = families.values.toList()
        ..sort((a, b) => _cmpByMsThenPlays(a.ms, a.plays, b.ms, b.plays));
      final famTotalMs = famList.fold<int>(0, (sum, f) => sum + math.max(f.ms, 1));

      final subList = subGenres.values.toList()
        ..sort((a, b) => _cmpByMsThenPlays(a.ms, a.plays, b.ms, b.plays));
      final subTotalMs = subList.fold<int>(0, (sum, s) => sum + math.max(s.ms, 1));

      final diversityScore = _shannonDiversityScore(
        subList.map((s) => math.max(s.ms, s.plays * 180000)).toList(),
      );

      final rankedCrossovers = crossoverCounts.values
          .where((c) => c.count >= 2)
          .toList()
        ..sort((a, b) => b.count.compareTo(a.count));

      genreDna = WrappedGenreDna(
        families: famList.take(8).map((f) {
          final topSubs = f.subGenreMs.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          return WrappedGenreFamily(
            name: f.name,
            paletteId: f.paletteId,
            listenedMs: f.ms,
            plays: f.plays,
            share: math.max(f.ms, 1) / famTotalMs,
            subGenres: topSubs.take(4).map((e) => e.key).toList(),
            topArtist: _topKey(f.artistMs),
            featuredTrack: _pickTrack(f.songMs, songRefById),
          );
        }).toList(),
        topSubGenres: subList.take(8).map((s) {
          return WrappedGenreSlice(
            name: s.name,
            family: s.family,
            listenedMs: s.ms,
            plays: s.plays,
            share: math.max(s.ms, 1) / subTotalMs,
            topArtist: _topKey(s.artistMs),
            featuredTrack: _pickTrack(s.songMs, songRefById),
          );
        }).toList(),
        diversityScore: diversityScore,
        diversityTier: _diversityTier(diversityScore),
        uniqueGenreCount: subList.length,
        crossovers: rankedCrossovers.take(4).map((c) {
          final topBridges = c.artists.entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          return WrappedGenreCrossover(
            fromGenre: c.fromGenre,
            toGenre: c.toGenre,
            transitions: c.count,
            bridgeArtists: topBridges.take(2).map((e) => e.key).toList(),
          );
        }).toList(),
      );
    }

    // Musical Seasons / Evolution
    final orderedBuckets = <WrappedSeasonBucket>[];
    if (scope == WrappedScope.year) {
      for (var m = 1; m <= 12; m++) {
        final key = m.toString().padLeft(2, '0');
        final acc = buckets[key];
        orderedBuckets.add(
          acc == null
              ? WrappedSeasonBucket(
                  key: key,
                  label: _monthLabels[m - 1],
                  listenedMs: 0,
                  plays: 0,
                )
              : acc.toModel(songRefById),
        );
      }
    } else {
      final keys = buckets.keys.toList()..sort();
      for (final key in keys) {
        orderedBuckets.add(buckets[key]!.toModel(songRefById));
      }
    }

    final seasonList = <WrappedSeasonBucket>[
      for (var s = 0; s < 4; s++)
        if (seasonBuckets.containsKey(s))
          seasonBuckets[s]!.toModel(songRefById),
    ];

    final seasons = orderedBuckets.any((b) => b.plays > 0)
        ? WrappedSeasons(
            buckets: orderedBuckets,
            seasons: seasonList,
            headline: _seasonHeadline(scope, orderedBuckets, seasonList),
          )
        : null;

    // Circadian Soundtrack
    final peakHour = _indexOfMax(hourlyMs);
    final totalDpMs = dayparts.values.fold<int>(0, (s, d) => s + d.ms);
    final dpDenom = totalDpMs > 0 ? totalDpMs : 1;
    final circadian = totalListenedMs > 0
        ? WrappedCircadian(
            hourlyMs: hourlyMs,
            peakHour: peakHour,
            windows: [
              for (final id in const ['morning', 'afternoon', 'evening', 'late_night'])
                dayparts[id]!.toModel(dpDenom, songRefById),
            ],
            weekdayTopGenre: _topKey(weekdayGenres),
            weekendTopGenre: _topKey(weekendGenres),
            weekdayAvgDailyMs: weekdayDays.isEmpty
                ? 0
                : weekdayDays.values.reduce((a, b) => a + b) ~/ weekdayDays.length,
            weekendAvgDailyMs: weekendDays.isEmpty
                ? 0
                : weekendDays.values.reduce((a, b) => a + b) ~/ weekendDays.length,
          )
        : null;

    // Time Machine (only when >=20% of plays carry release year)
    WrappedTimeMachine? timeMachine;
    if (yearCoverage >= minTagCoverage && yearWeights.isNotEmpty) {
      final medianYear = _weightedMedianYear(yearWeights);
      final avgYear = _weightedAverageYear(yearWeights);
      final decList = decades.values.toList()
        ..sort((a, b) => a.decade.compareTo(b.decade));
      final decTotalMs =
          decList.fold<int>(0, (s, d) => s + math.max(d.ms, 1));

      final heavyAlbums = rankedAlbums
          .where((a) => a.year != null && a.plays >= 3)
          .toList();
      final oldestAlbum = heavyAlbums.isEmpty
          ? null
          : (heavyAlbums.toList()..sort((a, b) => a.year!.compareTo(b.year!)))
              .first
              .toStat();
      final newestAlbum = heavyAlbums.isEmpty
          ? null
          : (heavyAlbums.toList()..sort((a, b) => b.year!.compareTo(a.year!)))
              .first
              .toStat();

      timeMachine = WrappedTimeMachine(
        medianYear: medianYear,
        averageYear: avgYear,
        eraLabel: _eraLabel(medianYear, decList.length),
        decades: decList.map((d) {
          final topAlbumKey = _topKey(d.albumMs);
          return WrappedDecadeBucket(
            decade: d.decade,
            label: '${d.decade}s',
            listenedMs: d.ms,
            plays: d.plays,
            share: math.max(d.ms, 1) / decTotalMs,
            definingAlbum: topAlbumKey == null ? null : albumStatByKey[topAlbumKey],
          );
        }).toList(),
        oldestHeavyAlbum: oldestAlbum,
        newestHeavyAlbum: newestAlbum,
      );
    }

    // Repeat Anthem (highest single-day play binge, tie-broken by total plays)
    WrappedTrackRef? repeatAnthem;
    String? repeatAnthemDay;
    var repeatPeakDayPlays = 0;
    for (final entry in songDayPlays.entries) {
      var peak = 0;
      String? peakDay;
      for (final dayEntry in entry.value.entries) {
        if (dayEntry.value > peak) {
          peak = dayEntry.value;
          peakDay = dayEntry.key;
        }
      }
      if (peak > repeatPeakDayPlays ||
          (peak == repeatPeakDayPlays &&
              peak > 0 &&
              (songs[entry.key]?.plays ?? 0) > (repeatAnthem?.plays ?? 0))) {
        repeatPeakDayPlays = peak;
        repeatAnthem = songRefById[entry.key];
        repeatAnthemDay = peakDay;
      }
    }

    // Late-night confession track (midnight – 5 AM)
    WrappedTrackRef? lateNightTrack;
    var lateNightTrackPlays = 0;
    for (final entry in lateNightSongPlays.entries) {
      if (entry.value > lateNightTrackPlays) {
        lateNightTrackPlays = entry.value;
        lateNightTrack = songRefById[entry.key];
      }
    }

    final top5ArtistsShare = topArtists
        .take(5)
        .fold<double>(0, (sum, a) => sum + a.share)
        .clamp(0.0, 1.0);

    // YoY Breakouts
    WrappedBreakout? breakoutGenre;
    WrappedBreakout? breakoutArtist;
    if (scope == WrappedScope.year &&
        previousBaseline != null &&
        previousBaseline.hasData) {
      breakoutGenre = _computeBreakout(
        {for (final s in subGenres.values) s.name: s.ms},
        previousBaseline.genreMs,
      );
      breakoutArtist = _computeBreakout(
        {for (final a in artists.values) a.display: a.ms},
        previousBaseline.artistMs,
      );
    }

    // Album purism share
    final frontToBackAlbums =
        topAlbums.where((a) => a.isFrontToBack).length;
    final albumPuristShare =
        topAlbums.isEmpty ? 0.0 : frontToBackAlbums / topAlbums.length;

    final obsessions = WrappedObsessions(
      topSongs: topSongs,
      topArtists: topArtists,
      topAlbums: topAlbums,
      repeatAnthem: repeatPeakDayPlays >= 3 ? repeatAnthem : null,
      repeatAnthemPeakDayPlays: repeatPeakDayPlays >= 3 ? repeatPeakDayPlays : 0,
      repeatAnthemDay: repeatPeakDayPlays >= 3 ? repeatAnthemDay : null,
      lateNightTrack: lateNightTrackPlays >= 2 ? lateNightTrack : null,
      lateNightTrackPlays: lateNightTrackPlays >= 2 ? lateNightTrackPlays : 0,
      top5ArtistsShare: top5ArtistsShare,
      breakoutGenre: breakoutGenre,
      breakoutArtist: breakoutArtist,
      albumPuristShare: albumPuristShare,
    );

    final archetype = _buildArchetype(
      genreDna: genreDna,
      circadian: circadian,
      timeMachine: timeMachine,
      obsessions: obsessions,
      pulse: pulse,
    );

    return WrappedReport(
      scope: scope,
      year: year,
      includeImported: includeImported,
      hasSpotifyImport: hasSpotifyImport,
      generatedAtMs: generatedAtMs,
      isEligible: isEligible,
      minPlaysRequired: minPlaysThreshold,
      genreTagCoverage: genreCoverage,
      yearTagCoverage: yearCoverage,
      pulse: pulse,
      genreDna: genreDna,
      seasons: seasons,
      circadian: circadian,
      timeMachine: timeMachine,
      obsessions: obsessions,
      archetype: archetype,
    );
  }

  /// Extracts a compact genre + artist ms map from events for YoY comparisons.
  WrappedPreviousBaseline buildBaseline({
    required List<ListeningEvent> events,
    required Map<String, WrappedTrackMeta> trackMetaById,
    required bool includeImported,
  }) {
    final genreMs = <String, int>{};
    final artistMs = <String, int>{};
    for (final event in events) {
      if (event.eventId.startsWith('baseline:')) continue;
      if (!includeImported && event.eventId.startsWith('spotify:')) continue;
      final ms = event.listenedMs > 0 ? event.listenedMs : 0;
      if (ms == 0) continue;

      final meta = trackMetaById[event.songId];
      for (final g in GenreTaxonomy.resolveAll(meta?.genre)) {
        genreMs.update(g.subGenre, (v) => v + ms, ifAbsent: () => ms);
      }
      final artist = event.songArtist?.trim().isNotEmpty == true
          ? event.songArtist!.trim()
          : (event.albumArtist?.trim() ?? '');
      for (final credit in _splitter.split(artist)) {
        if (credit.display.isEmpty) continue;
        artistMs.update(credit.display, (v) => v + ms, ifAbsent: () => ms);
      }
    }
    return WrappedPreviousBaseline(genreMs: genreMs, artistMs: artistMs);
  }

  static WrappedBreakout? _computeBreakout(
    Map<String, int> current,
    Map<String, int> previous,
  ) {
    WrappedBreakout? best;
    for (final entry in current.entries) {
      if (entry.value < 10 * 60 * 1000) continue;
      final prev = previous[entry.key] ?? 0;
      final delta = entry.value - prev;
      if (delta <= 0) continue;
      if (prev > 0 && entry.value < prev * 1.5) continue;
      if (best == null || delta > best.deltaMs) {
        best = WrappedBreakout(
          name: entry.key,
          currentMs: entry.value,
          previousMs: prev,
          deltaMs: delta,
          isNewDiscovery: prev == 0,
        );
      }
    }
    return best;
  }

  static WrappedArchetype _buildArchetype({
    required WrappedGenreDna? genreDna,
    required WrappedCircadian? circadian,
    required WrappedTimeMachine? timeMachine,
    required WrappedObsessions obsessions,
    required WrappedPulse pulse,
  }) {
    final topFamily = genreDna?.families.firstOrNull;
    final topSub = genreDna?.topSubGenres.firstOrNull;
    final peakHour = circadian?.peakHour ?? 18;
    final diversity = genreDna?.diversityScore ?? 50;
    final medianYear = timeMachine?.medianYear;

    final prefix = switch (peakHour) {
      >= 22 || <= 4 => 'Nocturnal',
      >= 5 && <= 10 => 'Sunlit',
      >= 11 && <= 16 => 'High-Noon',
      _ => 'Twilight',
    };

    final String noun;
    if (obsessions.albumPuristShare >= 0.6 && obsessions.topAlbums.length >= 3) {
      noun = 'Album Purist';
    } else if (medianYear != null && medianYear < 1995) {
      noun = 'Crate-Digger';
    } else if (diversity >= 72) {
      noun = 'Genre Nomad';
    } else if (topFamily != null) {
      noun = switch (topFamily.name) {
        'Electronic' => 'Synth Architect',
        'Rock' || 'Metal' => 'Riff Devotee',
        'Hip-Hop' => 'Beat Connoisseur',
        'Jazz' => 'Improviser',
        'Classical & Score' => 'Maestro',
        'Folk & Acoustic' => 'Troubadour',
        'R&B & Soul' || 'Funk & Disco' => 'Groove Seeker',
        'Indie & Alternative' => 'Signal Chaser',
        _ => 'Sound Explorer',
      };
    } else {
      noun = 'Sound Explorer';
    }

    final title = '$prefix $noun';
    final parts = <String>[];
    if (topSub != null) {
      parts.add('Anchored in ${topSub.name}');
    } else if (obsessions.topArtists.isNotEmpty) {
      parts.add('Led by ${obsessions.topArtists.first.name}');
    }
    if (medianYear != null) {
      parts.add('orbiting $medianYear');
    }
    parts.add('peaking around ${_formatHour(peakHour)}');
    final tagline = '${parts.join(', ')}.';

    final traits = <String>[
      'Peak ${_formatHour(peakHour)}',
      if (genreDna != null) '${genreDna.diversityTier} (${genreDna.diversityScore}/100)',
      if (medianYear != null) 'Era $medianYear',
      if (pulse.longestStreakDays >= 3) '${pulse.longestStreakDays}-Day Streak',
      if (obsessions.albumPuristShare >= 0.5) 'Front-to-Back Listener',
    ];

    final featuredTrack = topFamily?.featuredTrack ??
        obsessions.topSongs.where((s) => s.isPlayable).firstOrNull ??
        obsessions.topSongs.firstOrNull;

    return WrappedArchetype(
      title: title,
      tagline: tagline,
      paletteId: topFamily?.paletteId ?? 'vermilion',
      traits: traits.take(4).toList(),
      featuredTrack: featuredTrack,
    );
  }

  static int? _validYear(int? y) => (y != null && y >= 1900 && y <= 2100) ? y : null;

  static int _cmpByMsThenPlays(int aMs, int aPlays, int bMs, int bPlays) {
    final byMs = bMs.compareTo(aMs);
    return byMs != 0 ? byMs : bPlays.compareTo(aPlays);
  }

  static int _longestDayStreak(List<String> sortedDays) {
    if (sortedDays.isEmpty) return 0;
    var best = 1;
    var current = 1;
    DateTime? prev = DateTime.tryParse(sortedDays.first);
    for (var i = 1; i < sortedDays.length; i++) {
      final curr = DateTime.tryParse(sortedDays[i]);
      if (prev != null && curr != null && curr.difference(prev).inDays == 1) {
        current++;
        if (current > best) best = current;
      } else {
        current = 1;
      }
      prev = curr;
    }
    return best;
  }

  static Map<String, double> _normalizeShares(Map<String, int> raw) {
    final total = raw.values.fold<int>(0, (s, v) => s + v);
    if (total <= 0) return const {};
    final entries = raw.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return {for (final e in entries) e.key: e.value / total};
  }

  static int _shannonDiversityScore(List<int> weights) {
    final nonZero = weights.where((w) => w > 0).toList();
    if (nonZero.length <= 1) return nonZero.isEmpty ? 0 : 12;
    final total = nonZero.fold<double>(0, (s, w) => s + w);
    var entropy = 0.0;
    for (final w in nonZero) {
      final p = w / total;
      entropy -= p * math.log(p);
    }
    final maxEntropy = math.log(math.min(nonZero.length, 12));
    if (maxEntropy <= 0) return 50;
    return ((entropy / maxEntropy).clamp(0.0, 1.0) * 100).round();
  }

  static String _diversityTier(int score) => switch (score) {
        < 28 => 'Laser-Focused Purist',
        < 48 => 'Devoted Specialist',
        < 68 => 'Balanced Voyager',
        < 85 => 'Genre Nomad',
        _ => 'Borderless Omnivore',
      };

  static int _seasonIndex(int month) => switch (month) {
        12 || 1 || 2 => 0,
        3 || 4 || 5 => 1,
        6 || 7 || 8 => 2,
        _ => 3,
      };

  static String _seasonName(int index) =>
      const ['Winter', 'Spring', 'Summer', 'Autumn'][index];

  static String _daypartId(int hour) => switch (hour) {
        >= 5 && <= 11 => 'morning',
        >= 12 && <= 16 => 'afternoon',
        >= 17 && <= 21 => 'evening',
        _ => 'late_night',
      };

  static String? _seasonHeadline(
    WrappedScope scope,
    List<WrappedSeasonBucket> buckets,
    List<WrappedSeasonBucket> seasons,
  ) {
    final active = (scope == WrappedScope.year ? seasons : buckets)
        .where((b) => b.topSubGenre != null && b.plays > 0)
        .toList();
    if (active.length < 2) return null;
    final first = active.first;
    final last = active.last;
    if (first.topSubGenre == last.topSubGenre) {
      return '${first.topSubGenre} held the crown from ${first.label} through ${last.label}.';
    }
    return '${first.label} belonged to ${first.topSubGenre} — by ${last.label} you shifted to ${last.topSubGenre}.';
  }

  static int _weightedMedianYear(Map<int, int> weights) {
    final entries = weights.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final half = entries.fold<int>(0, (s, e) => s + e.value) / 2;
    var acc = 0;
    for (final e in entries) {
      acc += e.value;
      if (acc >= half) return e.key;
    }
    return entries.last.key;
  }

  static int _weightedAverageYear(Map<int, int> weights) {
    var weightedSum = 0.0;
    var total = 0.0;
    for (final e in weights.entries) {
      weightedSum += e.key * e.value;
      total += e.value;
    }
    return total > 0 ? (weightedSum / total).round() : DateTime.now().year;
  }

  static String _eraLabel(int medianYear, int decadeSpan) {
    if (decadeSpan >= 5) return 'Cross-Decade Time Traveler';
    if (medianYear < 1980) return 'Vinyl-Era Archivist';
    if (medianYear < 1990) return '80s Analog Devotee';
    if (medianYear < 2000) return '90s Golden-Era Listener';
    if (medianYear < 2010) return '2000s Deep-Cut Selector';
    if (medianYear < 2020) return '2010s Wave Rider';
    return 'Present-Tense Explorer';
  }

  static int _indexOfMax(List<int> list) {
    var bestIdx = 0;
    for (var i = 1; i < list.length; i++) {
      if (list[i] > list[bestIdx]) bestIdx = i;
    }
    return bestIdx;
  }

  static String _formatHour(int hour) {
    final h = hour % 24;
    if (h == 0) return '12 AM';
    if (h < 12) return '$h AM';
    if (h == 12) return '12 PM';
    return '${h - 12} PM';
  }

  static String? _topKey(Map<String, int> map) {
    if (map.isEmpty) return null;
    String? bestKey;
    var bestVal = -1;
    for (final e in map.entries) {
      if (e.value > bestVal) {
        bestVal = e.value;
        bestKey = e.key;
      }
    }
    return bestKey;
  }

  static WrappedTrackRef? _pickTrack(
    Map<String, int> songWeights,
    Map<String, WrappedTrackRef> refs,
  ) {
    if (songWeights.isEmpty) return null;
    final entries = songWeights.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    // Prefer a playable library track when top tracks are close.
    for (final e in entries.take(5)) {
      final ref = refs[e.key];
      if (ref != null && ref.isPlayable) return ref;
    }
    return refs[entries.first.key];
  }
}

class _SongAcc {
  _SongAcc({
    required this.songId,
    required this.title,
    required this.artist,
    this.albumId,
    this.album,
    this.genre,
    this.year,
    required this.isPlayable,
  });

  final String songId;
  final String title;
  final String artist;
  String? albumId;
  String? album;
  String? genre;
  int? year;
  bool isPlayable;
  int plays = 0;
  int ms = 0;
  final Map<int, int> monthMs = {};

  void add({
    required int plays,
    required int ms,
    required int month,
    String? albumId,
    String? album,
    String? genre,
    int? year,
    bool isPlayable = false,
  }) {
    this.plays += plays;
    this.ms += ms;
    if ((this.albumId == null || this.albumId!.isEmpty) &&
        albumId != null &&
        albumId.isNotEmpty) {
      this.albumId = albumId;
    }
    if ((this.album == null || this.album!.isEmpty) &&
        album != null &&
        album.isNotEmpty) {
      this.album = album;
    }
    if ((this.genre == null || this.genre!.isEmpty) &&
        genre != null &&
        genre.isNotEmpty) {
      this.genre = genre;
    }
    this.year ??= year;
    if (isPlayable) this.isPlayable = true;
    final w = ms > 0 ? ms : plays * 180000;
    monthMs.update(month, (v) => v + w, ifAbsent: () => w);
  }

  WrappedTrackRef toRef() {
    int? peakMonth;
    var best = -1;
    for (final e in monthMs.entries) {
      if (e.value > best) {
        best = e.value;
        peakMonth = e.key;
      }
    }
    return WrappedTrackRef(
      songId: songId,
      title: title,
      artist: artist,
      albumId: albumId,
      album: album,
      genre: genre,
      year: year,
      plays: plays,
      listenedMs: ms,
      peakMonth: peakMonth,
      isPlayable: isPlayable,
    );
  }
}

class _ArtistAcc {
  _ArtistAcc(this.display);

  final String display;
  int plays = 0;
  int ms = 0;
  final Map<int, int> monthMs = {};
  final Map<String, int> genreMs = {};
  final Map<String, int> songMs = {};
  final Map<String, String> songTitles = {};
  final Map<String, String> songAlbums = {};

  void add({
    required int plays,
    required int ms,
    required int month,
    String? genre,
    required String songId,
    required String songTitle,
    String? albumId,
  }) {
    this.plays += plays;
    this.ms += ms;
    final w = ms > 0 ? ms : plays * 180000;
    monthMs.update(month, (v) => v + w, ifAbsent: () => w);
    if (genre != null) genreMs.update(genre, (v) => v + w, ifAbsent: () => w);
    songMs.update(songId, (v) => v + w, ifAbsent: () => w);
    songTitles[songId] = songTitle;
    if (albumId != null) songAlbums[songId] = albumId;
  }

  WrappedArtistStat toStat(int totalMs) {
    int? peakMonth;
    var bestMonth = -1;
    for (final e in monthMs.entries) {
      if (e.value > bestMonth) {
        bestMonth = e.value;
        peakMonth = e.key;
      }
    }
    final topSongId = WrappedCalculator._topKey(songMs);
    return WrappedArtistStat(
      name: display,
      plays: plays,
      listenedMs: ms,
      share: (ms / totalMs).clamp(0.0, 1.0),
      peakMonth: peakMonth,
      topGenre: WrappedCalculator._topKey(genreMs),
      sampleSongId: topSongId,
      sampleAlbumId: topSongId == null ? null : songAlbums[topSongId],
      topTrackTitle: topSongId == null ? null : songTitles[topSongId],
    );
  }
}

class _AlbumAcc {
  _AlbumAcc({
    required this.key,
    this.albumId,
    required this.title,
    required this.artist,
    this.year,
    required this.totalTracks,
  });

  final String key;
  final String? albumId;
  final String title;
  final String artist;
  final int? year;
  final int totalTracks;
  int plays = 0;
  int ms = 0;
  final Set<String> playedSongs = {};
  final Map<String, int> genreMs = {};

  void add({
    required int plays,
    required int ms,
    required String songId,
    String? genre,
  }) {
    this.plays += plays;
    this.ms += ms;
    if (plays > 0) playedSongs.add(songId);
    if (genre != null) {
      final w = ms > 0 ? ms : plays * 180000;
      genreMs.update(genre, (v) => v + w, ifAbsent: () => w);
    }
  }

  WrappedAlbumStat toStat() => WrappedAlbumStat(
        title: title,
        artist: artist,
        albumId: albumId,
        year: year,
        topGenre: WrappedCalculator._topKey(genreMs),
        plays: plays,
        listenedMs: ms,
        distinctTracksPlayed: playedSongs.length,
        totalAlbumTracks: totalTracks,
      );
}

class _DayAcc {
  _DayAcc(this.localDay);

  final String localDay;
  int plays = 0;
  int ms = 0;
  final Map<String, int> genreMs = {};
  final Map<String, int> artistMs = {};
  final Map<String, int> songMs = {};

  void add({
    required int plays,
    required int ms,
    required String songId,
    required String artist,
    String? genre,
  }) {
    this.plays += plays;
    this.ms += ms;
    final w = ms > 0 ? ms : plays * 180000;
    if (genre != null) genreMs.update(genre, (v) => v + w, ifAbsent: () => w);
    artistMs.update(artist, (v) => v + w, ifAbsent: () => w);
    songMs.update(songId, (v) => v + w, ifAbsent: () => w);
  }
}

class _FamilyAcc {
  _FamilyAcc({required this.name, required this.paletteId});

  final String name;
  final String paletteId;
  int plays = 0;
  int ms = 0;
  final Map<String, int> subGenreMs = {};
  final Map<String, int> artistMs = {};
  final Map<String, int> songMs = {};

  void add({
    required int plays,
    required int ms,
    required String subGenre,
    required String artist,
    required String songId,
  }) {
    this.plays += plays;
    this.ms += ms;
    final w = ms > 0 ? ms : plays * 180000;
    subGenreMs.update(subGenre, (v) => v + w, ifAbsent: () => w);
    artistMs.update(artist, (v) => v + w, ifAbsent: () => w);
    songMs.update(songId, (v) => v + w, ifAbsent: () => w);
  }
}

class _SubGenreAcc {
  _SubGenreAcc({required this.name, required this.family});

  final String name;
  final String family;
  int plays = 0;
  int ms = 0;
  final Map<String, int> artistMs = {};
  final Map<String, int> songMs = {};

  void add({
    required int plays,
    required int ms,
    required String artist,
    required String songId,
  }) {
    this.plays += plays;
    this.ms += ms;
    final w = ms > 0 ? ms : plays * 180000;
    artistMs.update(artist, (v) => v + w, ifAbsent: () => w);
    songMs.update(songId, (v) => v + w, ifAbsent: () => w);
  }
}

class _CrossoverAcc {
  _CrossoverAcc(this.fromGenre, this.toGenre);

  final String fromGenre;
  final String toGenre;
  int count = 0;
  final Map<String, int> artists = {};

  void addArtist(String name) {
    artists.update(name, (v) => v + 1, ifAbsent: () => 1);
  }
}

class _BucketAcc {
  _BucketAcc(this.key, this.label);

  final String key;
  final String label;
  int plays = 0;
  int ms = 0;
  final Map<String, int> familyMs = {};
  final Map<String, int> subGenreMs = {};
  final Map<String, int> artistMs = {};
  final Map<String, int> songMs = {};

  void add({
    required int plays,
    required int ms,
    String? family,
    String? subGenre,
    required String artist,
    required String songId,
  }) {
    this.plays += plays;
    this.ms += ms;
    final w = ms > 0 ? ms : plays * 180000;
    if (family != null) familyMs.update(family, (v) => v + w, ifAbsent: () => w);
    if (subGenre != null) {
      subGenreMs.update(subGenre, (v) => v + w, ifAbsent: () => w);
    }
    artistMs.update(artist, (v) => v + w, ifAbsent: () => w);
    songMs.update(songId, (v) => v + w, ifAbsent: () => w);
  }

  WrappedSeasonBucket toModel(Map<String, WrappedTrackRef> refs) =>
      WrappedSeasonBucket(
        key: key,
        label: label,
        listenedMs: ms,
        plays: plays,
        topFamily: WrappedCalculator._topKey(familyMs),
        topSubGenre: WrappedCalculator._topKey(subGenreMs),
        topArtist: WrappedCalculator._topKey(artistMs),
        signatureTrack: WrappedCalculator._pickTrack(songMs, refs),
      );
}

class _DaypartAcc {
  _DaypartAcc(this.id, this.label, this.hoursLabel);

  final String id;
  final String label;
  final String hoursLabel;
  int ms = 0;
  final Map<String, int> familyMs = {};
  final Map<String, int> genreMs = {};
  final Map<String, int> artistMs = {};
  final Map<String, int> songMs = {};

  void add({
    required int ms,
    required int weight,
    String? family,
    String? genre,
    required String artist,
    required String songId,
  }) {
    this.ms += ms;
    if (family != null) {
      familyMs.update(family, (v) => v + weight, ifAbsent: () => weight);
    }
    if (genre != null) {
      genreMs.update(genre, (v) => v + weight, ifAbsent: () => weight);
    }
    artistMs.update(artist, (v) => v + weight, ifAbsent: () => weight);
    songMs.update(songId, (v) => v + weight, ifAbsent: () => weight);
  }

  WrappedDaypart toModel(int totalMs, Map<String, WrappedTrackRef> refs) =>
      WrappedDaypart(
        id: id,
        label: label,
        hoursLabel: hoursLabel,
        listenedMs: ms,
        share: (ms / totalMs).clamp(0.0, 1.0),
        topFamily: WrappedCalculator._topKey(familyMs),
        topGenre: WrappedCalculator._topKey(genreMs),
        topArtist: WrappedCalculator._topKey(artistMs),
        signatureTrack: WrappedCalculator._pickTrack(songMs, refs),
      );
}

class _DecadeAcc {
  _DecadeAcc(this.decade);

  final int decade;
  int plays = 0;
  int ms = 0;
  final Map<String, int> albumMs = {};

  void add({required int plays, required int ms, String? albumKey}) {
    this.plays += plays;
    this.ms += ms;
    if (albumKey != null) {
      final w = ms > 0 ? ms : plays * 180000;
      albumMs.update(albumKey, (v) => v + w, ifAbsent: () => w);
    }
  }
}
