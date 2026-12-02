import 'dart:io';

import 'package:ariami_core/ariami_core.dart';
import 'package:test/test.dart';

void main() {
  group('GenreTaxonomy', () {
    test('maps sub-genres to parent families while preserving labels', () {
      final synth = GenreTaxonomy.resolveAll('Synthwave / Post-Punk');
      expect(synth.length, 2);
      expect(synth.map((g) => g.family), containsAll(['Electronic', 'Rock']));
      expect(
        synth.map((g) => g.subGenre),
        containsAll(['Synthwave', 'Post-Punk']),
      );

      final custom = GenreTaxonomy.resolveTag('anatolian psych');
      expect(custom.subGenre, 'Anatolian Psych');
      expect(custom.family, 'Anatolian Psych');
    });
  });

  group('WrappedCalculator', () {
    ListeningEvent makePlay({
      required String id,
      required String songId,
      required String title,
      required String artist,
      String? albumId,
      String? album,
      required DateTime utcTime,
      int tzOffsetMin = 0,
      int ms = 210000,
    }) =>
        ListeningEvent(
          eventId: id,
          songId: songId,
          playId: 'p-$id',
          listenedMs: ms,
          plays: 1,
          occurredAtMs: utcTime.millisecondsSinceEpoch,
          tzOffsetMinutes: tzOffsetMin,
          songTitle: title,
          songArtist: artist,
          albumId: albumId,
          album: album,
          sourceKind: 'album',
          clientKind: 'desktop',
        );

    test('computes full Genre & Era DNA, crossovers, circadian shifts, and YoY breakouts', () {
      final events = <ListeningEvent>[];
      // 10 morning Synthwave plays in Jan 2026 + 8 late-night Shoegaze plays in Jul 2026
      // plus rapid session switches between them for crossovers.
      for (var i = 0; i < 10; i++) {
        events.add(makePlay(
          id: 'e-jan-$i',
          songId: 's-synth',
          title: 'Nightcall',
          artist: 'Kavinsky',
          albumId: 'alb-1',
          album: 'OutRun',
          utcTime: DateTime.utc(2026, 1, 10 + (i ~/ 2), 9, i * 3),
          ms: 240000,
        ));
      }
      for (var i = 0; i < 8; i++) {
        events.add(makePlay(
          id: 'e-jul-$i',
          songId: 's-shoe',
          title: 'Only Shallow',
          artist: 'My Bloody Valentine',
          albumId: 'alb-2',
          album: 'Loveless',
          utcTime: DateTime.utc(2026, 7, 15 + (i ~/ 3), 23, i * 4),
          ms: 260000,
        ));
      }
      // Alternating session plays within 5 minutes -> 3 genre crossovers
      final sessionStart = DateTime.utc(2026, 7, 20, 23, 0);
      for (var i = 0; i < 4; i++) {
        final isSynth = i.isEven;
        events.add(makePlay(
          id: 'e-cross-$i',
          songId: isSynth ? 's-synth' : 's-shoe',
          title: isSynth ? 'Nightcall' : 'Only Shallow',
          artist: isSynth ? 'Kavinsky' : 'My Bloody Valentine',
          albumId: isSynth ? 'alb-1' : 'alb-2',
          album: isSynth ? 'OutRun' : 'Loveless',
          utcTime: sessionStart.add(Duration(minutes: i * 4)),
          ms: 200000,
        ));
      }
      // Imported Spotify play to test filtering
      events.add(makePlay(
        id: 'spotify:u1:old1',
        songId: 'spotify-uri:abc',
        title: 'Imported Track',
        artist: 'Old Band',
        utcTime: DateTime.utc(2026, 3, 5, 14, 0),
        ms: 300000,
      ));

      final meta = {
        's-synth': const WrappedTrackMeta(
          genre: 'Synthwave',
          albumId: 'alb-1',
          albumTitle: 'OutRun',
          albumYear: 2013,
          albumTrackCount: 10,
          isPlayable: true,
        ),
        's-shoe': const WrappedTrackMeta(
          genre: 'Shoegaze',
          albumId: 'alb-2',
          albumTitle: 'Loveless',
          albumYear: 1991,
          albumTrackCount: 11,
          isPlayable: true,
        ),
      };

      final calc = WrappedCalculator();
      final report = calc.compute(
        events: events,
        trackMetaById: meta,
        scope: WrappedScope.year,
        year: 2026,
        includeImported: false,
        hasSpotifyImport: true,
        previousBaseline: const WrappedPreviousBaseline(
          genreMs: {'Synthwave': 600000},
          artistMs: {'Kavinsky': 600000},
        ),
      );

      expect(report.isEligible, isTrue);
      expect(report.pulse.totalPlays, 22);
      expect(report.genreDna, isNotNull);
      expect(report.genreDna!.families.length, 2);
      expect(report.genreDna!.crossovers, isNotEmpty);
      expect(report.genreDna!.crossovers.first.transitions, 3);
      expect(report.seasons, isNotNull);
      expect(report.seasons!.buckets.length, 12);
      expect(report.circadian, isNotNull);
      final morning =
          report.circadian!.windows.firstWhere((w) => w.id == 'morning');
      final lateNight =
          report.circadian!.windows.firstWhere((w) => w.id == 'late_night');
      expect(morning.topGenre, 'Synthwave');
      expect(lateNight.topGenre, 'Shoegaze');
      expect(report.timeMachine, isNotNull);
      expect(report.timeMachine!.decades.map((d) => d.decade), [1990, 2010]);
      expect(report.obsessions.breakoutGenre?.name, 'Shoegaze');
      expect(report.obsessions.breakoutGenre?.isNewDiscovery, isTrue);

      // JSON round-trip
      final decoded = WrappedReport.fromJson(report.toJson());
      expect(decoded.archetype.title, report.archetype.title);
      expect(decoded.genreDna!.crossovers.first.transitions, 3);
      expect(decoded.timeMachine!.medianYear, report.timeMachine!.medianYear);
    });

    test('gracefully skips genre/era chapters when tags are missing or plays < 15', () {
      final events = [
        for (var i = 0; i < 5; i++)
          makePlay(
            id: 'low-$i',
            songId: 'untagged',
            title: 'Track $i',
            artist: 'Artist',
            utcTime: DateTime.utc(2026, 4, 1 + i, 12, 0),
          ),
      ];

      final report = WrappedCalculator().compute(
        events: events,
        trackMetaById: const {},
        scope: WrappedScope.year,
        year: 2026,
        includeImported: true,
        hasSpotifyImport: false,
      );

      expect(report.isEligible, isFalse);
      expect(report.genreDna, isNull);
      expect(report.timeMachine, isNull);
    });
  });

  group('ListeningStatsStore wrapped queries', () {
    late Directory tempDir;
    late ListeningStatsStore store;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('ariami_wrapped_test_');
      store = ListeningStatsStore(databasePath: '${tempDir.path}/stats.db')
        ..initialize();
    });

    tearDown(() {
      store.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('lists available years and respects includeImported filter', () {
      store.applyEvents('u1', 'dev1', [
        ListeningEvent(
          eventId: 'live-2026-1',
          songId: 's1',
          playId: 'p1',
          listenedMs: 180000,
          plays: 1,
          occurredAtMs: DateTime.utc(2026, 5, 10, 12).millisecondsSinceEpoch,
          tzOffsetMinutes: 0,
          songTitle: 'Song 1',
          songArtist: 'Artist 1',
        ),
        ListeningEvent(
          eventId: 'spotify:u1:2024-1',
          songId: 's2',
          listenedMs: 200000,
          plays: 1,
          occurredAtMs: DateTime.utc(2024, 8, 12, 18).millisecondsSinceEpoch,
          tzOffsetMinutes: 0,
          songTitle: 'Song 2',
          songArtist: 'Artist 2',
        ),
      ]);

      final all = store.getAvailableWrappedYears('u1', includeImported: true);
      expect(all.availableYears, [2026, 2024]);
      expect(all.hasSpotifyImport, isTrue);

      final nativeOnly =
          store.getAvailableWrappedYears('u1', includeImported: false);
      expect(nativeOnly.availableYears, [2026]);

      final year2026 = store.getEventsForWrapped(
        'u1',
        fromDay: '2026-01-01',
        toDay: '2026-12-31',
      );
      expect(year2026.length, 1);
      expect(year2026.first.songId, 's1');
    });
  });
}
