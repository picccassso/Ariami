import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ariami_core/models/auth_models.dart';
import 'package:ariami_core/models/feature_flags.dart';
import 'package:ariami_core/models/quality_preset.dart';
import 'package:ariami_core/services/catalog/catalog_repository.dart';
import 'package:ariami_core/services/server/http_server.dart';
import 'package:ariami_core/services/transcoding/transcoding_service.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'http_server_test_support.dart';

void main() {
  group('Phase 4 - V2 HTTP endpoints and auth enforcement', () {
    late AriamiHttpServer server;
    late Directory testDir;

    setUp(() async {
      server = AriamiHttpServer();
      await server.stop();
      server.libraryManager.clear();

      testDir = await Directory.systemTemp.createTemp('ariami_phase4_');
      server.libraryManager
          .setCachePath(p.join(testDir.path, 'metadata_cache.json'));
      server.setFeatureFlags(const AriamiFeatureFlags(enableV2Api: true));
    });

    tearDown(() async {
      await server.stop();
      server.libraryManager.clear();
      if (await testDir.exists()) {
        await testDir.delete(recursive: true);
      }
    });

    test('P4-1: v2 endpoints require owner auth during bootstrap', () async {
      await server.initializeAuth(
        usersFilePath: p.join(testDir.path, 'users.json'),
        sessionsFilePath: p.join(testDir.path, 'sessions.json'),
        forceReinitialize: true,
      );

      final repository = server.libraryManager.createCatalogRepository();
      expect(repository, isNotNull);
      _seedCatalog(repository!);

      final port = await startHttpTestServer(server);

      final albumsPage1 = await _sendJsonRequest(
        method: 'GET',
        url: Uri.parse('http://127.0.0.1:$port/api/v2/albums?limit=2'),
      );
      expect(albumsPage1.statusCode, 401);

      final bootstrapPage1 = await _sendJsonRequest(
        method: 'GET',
        url: Uri.parse('http://127.0.0.1:$port/api/v2/bootstrap?limit=2'),
      );
      expect(bootstrapPage1.statusCode, 401);

      final changesPage = await _sendJsonRequest(
        method: 'GET',
        url: Uri.parse('http://127.0.0.1:$port/api/v2/changes?since=0&limit=2'),
      );
      expect(changesPage.statusCode, 401);
    });

    test(
        'P4-1: v2 endpoints enforce auth-required mode like protected v1 routes',
        () async {
      await server.initializeAuth(
        usersFilePath: p.join(testDir.path, 'users_auth.json'),
        sessionsFilePath: p.join(testDir.path, 'sessions_auth.json'),
        forceReinitialize: true,
      );

      final repository = server.libraryManager.createCatalogRepository();
      expect(repository, isNotNull);
      _seedCatalog(repository!);

      final port = await startHttpTestServer(server);

      final registerResponse = await _sendJsonRequest(
        method: 'POST',
        url: Uri.parse('http://127.0.0.1:$port/api/auth/register'),
        jsonBody: <String, dynamic>{
          'username': 'phase4-user',
          'password': 'phase4-pass',
        },
      );
      expect(registerResponse.statusCode, 200);

      final unauthorizedV2 = await _sendJsonRequest(
        method: 'GET',
        url: Uri.parse('http://127.0.0.1:$port/api/v2/albums?limit=1'),
      );
      expect(unauthorizedV2.statusCode, 401);

      final loginResponse = await _sendJsonRequest(
        method: 'POST',
        url: Uri.parse('http://127.0.0.1:$port/api/auth/login'),
        jsonBody: <String, dynamic>{
          'username': 'phase4-user',
          'password': 'phase4-pass',
          'deviceId': 'phase4-device',
          'deviceName': 'Phase 4 Device',
        },
      );
      expect(loginResponse.statusCode, 200);
      final token = loginResponse.jsonBody['sessionToken'] as String?;
      expect(token, isNotNull);

      final authorizedV2 = await _sendJsonRequest(
        method: 'GET',
        url: Uri.parse('http://127.0.0.1:$port/api/v2/albums?limit=1'),
        headers: <String, String>{'Authorization': 'Bearer $token'},
      );
      expect(authorizedV2.statusCode, 200);
      expect(authorizedV2.jsonBody['albums'], isA<List<dynamic>>());
    });

    test('legacy /api/library route is no longer served', () async {
      await server.initializeAuth(
        usersFilePath: p.join(testDir.path, 'users_legacy_route.json'),
        sessionsFilePath: p.join(testDir.path, 'sessions_legacy_route.json'),
        forceReinitialize: true,
      );

      final port = await startHttpTestServer(server);

      final response = await _sendBinaryRequest(
        method: 'GET',
        url: Uri.parse('http://127.0.0.1:$port/api/library'),
      );
      expect(response.statusCode, equals(401));
    });

    test(
      'P10-2: v2 and download-job endpoints require valid session with deterministic auth codes',
      () async {
        server.setFeatureFlags(
          const AriamiFeatureFlags(enableV2Api: true, enableDownloadJobs: true),
        );

        await server.initializeAuth(
          usersFilePath: p.join(testDir.path, 'users_p10_auth.json'),
          sessionsFilePath: p.join(testDir.path, 'sessions_p10_auth.json'),
          forceReinitialize: true,
        );

        final port = await startHttpTestServer(server);

        final registerResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/auth/register'),
          jsonBody: <String, dynamic>{
            'username': 'phase10-auth-user',
            'password': 'phase10-auth-pass',
          },
        );
        expect(registerResponse.statusCode, 200);

        final missingAuthV2 = await _sendJsonRequest(
          method: 'GET',
          url: Uri.parse('http://127.0.0.1:$port/api/v2/albums?limit=1'),
        );
        expect(missingAuthV2.statusCode, 401);
        expect(
          (missingAuthV2.jsonBody['error'] as Map<String, dynamic>)['code'],
          AuthErrorCodes.authRequired,
        );

        final missingAuthJob = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/v2/download-jobs'),
          jsonBody: <String, dynamic>{
            'songIds': <String>['song-a'],
          },
        );
        expect(missingAuthJob.statusCode, 401);
        expect(
          (missingAuthJob.jsonBody['error'] as Map<String, dynamic>)['code'],
          AuthErrorCodes.authRequired,
        );

        const invalidAuthHeader = <String, String>{
          'Authorization': 'Bearer invalid-token',
        };

        final invalidSessionV2 = await _sendJsonRequest(
          method: 'GET',
          url: Uri.parse('http://127.0.0.1:$port/api/v2/albums?limit=1'),
          headers: invalidAuthHeader,
        );
        expect(invalidSessionV2.statusCode, 401);
        expect(
          (invalidSessionV2.jsonBody['error'] as Map<String, dynamic>)['code'],
          AuthErrorCodes.sessionExpired,
        );

        final invalidSessionJob = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/v2/download-jobs'),
          headers: invalidAuthHeader,
          jsonBody: <String, dynamic>{
            'songIds': <String>['song-a'],
          },
        );
        expect(invalidSessionJob.statusCode, 401);
        expect(
          (invalidSessionJob.jsonBody['error'] as Map<String, dynamic>)['code'],
          AuthErrorCodes.sessionExpired,
        );
      },
    );

    test(
      'P10-2: stream and download token-to-song validation remains unchanged',
      () async {
        await server.initializeAuth(
          usersFilePath: p.join(testDir.path, 'users_p10_tokens.json'),
          sessionsFilePath: p.join(testDir.path, 'sessions_p10_tokens.json'),
          forceReinitialize: true,
        );

        // Stream tickets are only issued for songs that exist in the library
        // and on disk, so the token-binding checks below need real stub files.
        final audioDir = p.join(testDir.path, 'p10_audio');
        await _writeAudioStub(p.join(audioDir, 'song-a.mp3'));
        await _writeAudioStub(p.join(audioDir, 'song-b.mp3'));
        final repository = server.libraryManager.createCatalogRepository();
        expect(repository, isNotNull);
        _seedCatalog(repository!, audioDir: audioDir);

        final port = await startHttpTestServer(server);

        final registerResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/auth/register'),
          jsonBody: <String, dynamic>{
            'username': 'phase10-token-user',
            'password': 'phase10-token-pass',
          },
        );
        expect(registerResponse.statusCode, 200);

        final loginResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/auth/login'),
          jsonBody: <String, dynamic>{
            'username': 'phase10-token-user',
            'password': 'phase10-token-pass',
            'deviceId': 'phase10-device',
            'deviceName': 'Phase 10 Device',
          },
        );
        expect(loginResponse.statusCode, 200);
        final sessionToken = loginResponse.jsonBody['sessionToken'] as String?;
        expect(sessionToken, isNotNull);

        final ticketResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/stream-ticket'),
          headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
          jsonBody: <String, dynamic>{'songId': 'song-a'},
        );
        expect(ticketResponse.statusCode, 200);
        final streamToken = ticketResponse.jsonBody['streamToken'] as String?;
        expect(streamToken, isNotNull);

        // A stale/deleted song id must be rejected at ticket time so clients
        // can recognise the code and auto-skip the unplayable queue entry.
        // 410 rather than 404 because the Cascade would swallow a 404 body.
        final missingTicketResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/stream-ticket'),
          headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
          jsonBody: <String, dynamic>{'songId': 'song-deleted'},
        );
        expect(missingTicketResponse.statusCode, HttpStatus.gone);
        expect(
          (missingTicketResponse.jsonBody['error']
              as Map<String, dynamic>)['code'],
          'SONG_NOT_FOUND',
        );

        // An indexed song whose backing file is missing on disk must also be
        // rejected at ticket time with SONG_NOT_FOUND.
        final missingOnDiskResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/stream-ticket'),
          headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
          jsonBody: <String, dynamic>{'songId': 'song-c'},
        );
        expect(missingOnDiskResponse.statusCode, HttpStatus.gone);
        expect(
          (missingOnDiskResponse.jsonBody['error']
              as Map<String, dynamic>)['code'],
          'SONG_NOT_FOUND',
        );

        final streamMismatch = await _sendJsonRequest(
          method: 'GET',
          url: Uri.parse(
            'http://127.0.0.1:$port/api/stream/song-b?streamToken=$streamToken',
          ),
        );
        expect(streamMismatch.statusCode, 403);
        expect(
          (streamMismatch.jsonBody['error'] as Map<String, dynamic>)['code'],
          AuthErrorCodes.streamTokenExpired,
        );
        expect(
          (streamMismatch.jsonBody['error'] as Map<String, dynamic>)['message'],
          contains('does not match requested song'),
        );

        final qualityMismatch = await _sendJsonRequest(
          method: 'GET',
          url: Uri.parse(
            'http://127.0.0.1:$port/api/stream/song-a?streamToken=$streamToken&quality=low',
          ),
        );
        expect(qualityMismatch.statusCode, 403);
        expect(
          (qualityMismatch.jsonBody['error'] as Map<String, dynamic>)['code'],
          AuthErrorCodes.streamTokenExpired,
        );
        expect(
          (qualityMismatch.jsonBody['error']
              as Map<String, dynamic>)['message'],
          contains('does not match requested quality'),
        );

        final downloadMismatch = await _sendJsonRequest(
          method: 'GET',
          url: Uri.parse(
            'http://127.0.0.1:$port/api/download/song-b?streamToken=$streamToken',
          ),
        );
        expect(downloadMismatch.statusCode, 403);
        expect(
          (downloadMismatch.jsonBody['error'] as Map<String, dynamic>)['code'],
          AuthErrorCodes.streamTokenExpired,
        );
        expect(
          (downloadMismatch.jsonBody['error']
              as Map<String, dynamic>)['message'],
          contains('does not match requested song'),
        );
      },
    );

    test(
      'P10-3: stream ticket response reports the source file bitrate and format',
      () async {
        await server.initializeAuth(
          usersFilePath: p.join(testDir.path, 'users_p10_ticket_info.json'),
          sessionsFilePath: p.join(testDir.path, 'sessions_p10_ticket_info.json'),
          forceReinitialize: true,
        );

        final audioDir = p.join(testDir.path, 'p10_info_audio');
        await _writeAudioStub(p.join(audioDir, 'song-a.mp3'));
        await _writeAudioStub(p.join(audioDir, 'song-b.mp3'));
        final repository = server.libraryManager.createCatalogRepository();
        expect(repository, isNotNull);
        _seedCatalog(repository!, audioDir: audioDir);

        final port = await startHttpTestServer(server);

        final registerResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/auth/register'),
          jsonBody: <String, dynamic>{
            'username': 'phase10-info-user',
            'password': 'phase10-info-pass',
          },
        );
        expect(registerResponse.statusCode, 200);

        final loginResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/auth/login'),
          jsonBody: <String, dynamic>{
            'username': 'phase10-info-user',
            'password': 'phase10-info-pass',
            'deviceId': 'phase10-info-device',
            'deviceName': 'Phase 10 Info Device',
          },
        );
        expect(loginResponse.statusCode, 200);
        final sessionToken = loginResponse.jsonBody['sessionToken'] as String?;
        expect(sessionToken, isNotNull);

        // song-a is seeded with a known bitrate: both fields come back.
        final ticketA = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/stream-ticket'),
          headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
          jsonBody: <String, dynamic>{'songId': 'song-a'},
        );
        expect(ticketA.statusCode, 200);
        expect(ticketA.jsonBody['streamToken'], isNotNull);
        expect(ticketA.jsonBody['sourceBitrateKbps'], 320);
        expect(ticketA.jsonBody['sourceFormat'], 'mp3');

        // song-b has no indexed bitrate: the format still comes back, the
        // bitrate stays absent (older clients ignore unknown/missing fields).
        final ticketB = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/stream-ticket'),
          headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
          jsonBody: <String, dynamic>{'songId': 'song-b'},
        );
        expect(ticketB.statusCode, 200);
        expect(ticketB.jsonBody['sourceBitrateKbps'], isNull);
        expect(ticketB.jsonBody['sourceFormat'], 'mp3');
      },
    );

    test(
      'P12-1: lower-quality streams remain file-backed and support range requests',
      () async {
        await server.initializeAuth(
          usersFilePath: p.join(testDir.path, 'users_p12_streams.json'),
          sessionsFilePath: p.join(testDir.path, 'sessions_p12_streams.json'),
          forceReinitialize: true,
        );

        final musicDir =
            await Directory(p.join(testDir.path, 'music_p12')).create();
        await _writeAudioStub(
          p.join(musicDir.path, 'Phase12 Artist - Track.mp3'),
        );
        await server.libraryManager.scanMusicFolder(musicDir.path);

        final apiJson = server.libraryManager.toApiJson('http://127.0.0.1');
        final songs = apiJson['songs'] as List<dynamic>;
        expect(songs, hasLength(1));
        final songId = (songs.single as Map<String, dynamic>)['id'] as String;

        final transcodedBytes = List<int>.generate(12, (index) => index + 1);
        final transcodedFile = File(
          p.join(testDir.path, 'transcoded_cache', 'medium', '$songId.m4a'),
        );
        await transcodedFile.parent.create(recursive: true);
        await transcodedFile.writeAsBytes(transcodedBytes, flush: true);

        final transcodingService = _FakeTranscodingService(
          cacheDirectory: p.join(testDir.path, 'transcoder_state'),
          transcodedFile: transcodedFile,
        );
        server.setTranscodingService(transcodingService);

        final port = await startHttpTestServer(server);

        final registerResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/auth/register'),
          jsonBody: <String, dynamic>{
            'username': 'phase12-user',
            'password': 'phase12-pass',
          },
        );
        expect(registerResponse.statusCode, 200);

        final loginResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/auth/login'),
          jsonBody: <String, dynamic>{
            'username': 'phase12-user',
            'password': 'phase12-pass',
            'deviceId': 'phase12-device',
            'deviceName': 'Phase 12 Device',
          },
        );
        expect(loginResponse.statusCode, 200);
        final sessionToken = loginResponse.jsonBody['sessionToken'] as String?;
        expect(sessionToken, isNotNull);

        final ticketResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/stream-ticket'),
          headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
          jsonBody: <String, dynamic>{
            'songId': songId,
            'quality': 'medium',
          },
        );
        expect(ticketResponse.statusCode, 200);
        final streamToken = ticketResponse.jsonBody['streamToken'] as String?;
        expect(streamToken, isNotNull);

        final streamUrl = Uri.parse(
          'http://127.0.0.1:$port/api/stream/$songId?streamToken=$streamToken&quality=medium',
        );

        final fullResponse = await _sendBinaryRequest(
          method: 'GET',
          url: streamUrl,
        );
        expect(fullResponse.statusCode, 200);
        expect(fullResponse.headers[HttpHeaders.acceptRangesHeader], 'bytes');
        expect(
          fullResponse.headers[HttpHeaders.contentLengthHeader],
          transcodedBytes.length.toString(),
        );
        expect(
          fullResponse.headers[HttpHeaders.contentTypeHeader],
          startsWith('audio/mp4'),
        );
        expect(fullResponse.bodyBytes, equals(transcodedBytes));
        expect(transcodingService.getTranscodedFileCalls, 1);
        expect(transcodingService.lastSongId, songId);
        expect(transcodingService.lastQuality, QualityPreset.medium);
        expect(
          transcodingService.lastRequestType,
          TranscodeRequestType.streaming,
        );

        final rangeResponse = await _sendBinaryRequest(
          method: 'GET',
          url: streamUrl,
          headers: <String, String>{HttpHeaders.rangeHeader: 'bytes=2-5'},
        );
        expect(rangeResponse.statusCode, 206);
        expect(
          rangeResponse.headers[HttpHeaders.contentRangeHeader],
          'bytes 2-5/${transcodedBytes.length}',
        );
        expect(rangeResponse.bodyBytes, equals(transcodedBytes.sublist(2, 6)));
        expect(transcodingService.getTranscodedFileCalls, 2);
      },
    );

    test('stream warmup queues authenticated lower-quality hints', () async {
      await server.initializeAuth(
        usersFilePath: p.join(testDir.path, 'users_warmup.json'),
        sessionsFilePath: p.join(testDir.path, 'sessions_warmup.json'),
        forceReinitialize: true,
      );

      final musicDir =
          await Directory(p.join(testDir.path, 'music_warmup')).create();
      await _writeAudioStub(p.join(musicDir.path, 'Warm Artist - Track.mp3'));
      await server.libraryManager.scanMusicFolder(musicDir.path);

      final apiJson = server.libraryManager.toApiJson('http://127.0.0.1');
      final songs = apiJson['songs'] as List<dynamic>;
      final songId = (songs.single as Map<String, dynamic>)['id'] as String;

      final transcodingService = _FakeTranscodingService(
        cacheDirectory: p.join(testDir.path, 'warmup_transcoder'),
        transcodedFile: File(p.join(testDir.path, 'warmup.aac')),
      );
      server.setTranscodingService(transcodingService);

      final port = await startHttpTestServer(server);

      final registerResponse = await _sendJsonRequest(
        method: 'POST',
        url: Uri.parse('http://127.0.0.1:$port/api/auth/register'),
        jsonBody: <String, dynamic>{
          'username': 'warmup-user',
          'password': 'warmup-pass',
        },
      );
      expect(registerResponse.statusCode, 200);

      final loginResponse = await _sendJsonRequest(
        method: 'POST',
        url: Uri.parse('http://127.0.0.1:$port/api/auth/login'),
        jsonBody: <String, dynamic>{
          'username': 'warmup-user',
          'password': 'warmup-pass',
          'deviceId': 'warmup-device',
          'deviceName': 'Warmup Device',
        },
      );
      final sessionToken = loginResponse.jsonBody['sessionToken'] as String;

      final unauthorized = await _sendJsonRequest(
        method: 'POST',
        url: Uri.parse('http://127.0.0.1:$port/api/stream-warmup'),
        jsonBody: <String, dynamic>{
          'songIds': <String>[songId],
          'quality': 'medium',
        },
      );
      expect(unauthorized.statusCode, 401);

      final warmup = await _sendJsonRequest(
        method: 'POST',
        url: Uri.parse('http://127.0.0.1:$port/api/stream-warmup'),
        headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
        jsonBody: <String, dynamic>{
          'songIds': <String>[songId],
          'quality': 'medium',
        },
      );

      expect(warmup.statusCode, 200);
      expect(warmup.jsonBody['queued'], 1);
      expect(transcodingService.warmTranscodedFileCalls, 1);
      expect(transcodingService.lastWarmupSongId, songId);
      expect(transcodingService.lastWarmupQuality, QualityPreset.medium);
    });

    test(
      'download endpoint supports full and ranged responses with expected headers',
      () async {
        await server.initializeAuth(
          usersFilePath: p.join(testDir.path, 'users_download_range.json'),
          sessionsFilePath:
              p.join(testDir.path, 'sessions_download_range.json'),
          forceReinitialize: true,
        );

        final musicDir =
            await Directory(p.join(testDir.path, 'music_download_range'))
                .create();
        await _writeAudioStub(
          p.join(musicDir.path, 'Download Range Artist - Range Song.mp3'),
        );
        await server.libraryManager.scanMusicFolder(musicDir.path);

        final apiJson = server.libraryManager.toApiJson('http://127.0.0.1');
        final songs = apiJson['songs'] as List<dynamic>;
        expect(songs, hasLength(1));
        final songId = (songs.single as Map<String, dynamic>)['id'] as String;

        final port = await startHttpTestServer(server);

        final registerResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/auth/register'),
          jsonBody: <String, dynamic>{
            'username': 'download-range-user',
            'password': 'download-range-pass',
          },
        );
        expect(registerResponse.statusCode, 200);

        final loginResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/auth/login'),
          jsonBody: <String, dynamic>{
            'username': 'download-range-user',
            'password': 'download-range-pass',
            'deviceId': 'download-range-device',
            'deviceName': 'Download Range Device',
          },
        );
        expect(loginResponse.statusCode, 200);
        final sessionToken = loginResponse.jsonBody['sessionToken'] as String?;
        expect(sessionToken, isNotNull);

        final ticketResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/stream-ticket'),
          headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
          jsonBody: <String, dynamic>{'songId': songId},
        );
        expect(ticketResponse.statusCode, 200);
        final streamToken = ticketResponse.jsonBody['streamToken'] as String?;
        expect(streamToken, isNotNull);

        final downloadTicketResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/download-ticket'),
          headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
          jsonBody: <String, dynamic>{'songId': songId},
        );
        expect(downloadTicketResponse.statusCode, 200);
        final downloadToken =
            downloadTicketResponse.jsonBody['downloadToken'] as String?;
        expect(downloadToken, isNotNull);
        expect(downloadTicketResponse.jsonBody['expiresAt'], isNotNull);

        final invalidFormatTicketResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/download-ticket'),
          headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
          jsonBody: <String, dynamic>{
            'songId': songId,
            'quality': 'high',
            'format': 'wav',
          },
        );
        expect(invalidFormatTicketResponse.statusCode, 400);

        final opusTicketResponse = await _sendJsonRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:$port/api/download-ticket'),
          headers: <String, String>{'Authorization': 'Bearer $sessionToken'},
          jsonBody: <String, dynamic>{
            'songId': songId,
            'quality': 'high',
            'format': 'opus',
          },
        );
        expect(opusTicketResponse.statusCode, 200);
        final opusToken =
            opusTicketResponse.jsonBody['downloadToken'] as String;
        final mismatchedFormatResponse = await _sendBinaryRequest(
          method: 'GET',
          url: Uri.parse(
            'http://127.0.0.1:$port/api/download/$songId'
            '?downloadToken=$opusToken&quality=high&format=m4a',
          ),
        );
        expect(mismatchedFormatResponse.statusCode, 403);

        final fullResponse = await _sendBinaryRequest(
          method: 'GET',
          url: Uri.parse(
            'http://127.0.0.1:$port/api/download/$songId?downloadToken=$downloadToken',
          ),
        );
        expect(fullResponse.statusCode, 200);
        expect(fullResponse.bodyBytes.length, 1024);
        expect(fullResponse.headers[HttpHeaders.acceptRangesHeader], 'bytes');
        expect(
          fullResponse.headers['content-disposition'],
          contains('attachment;'),
        );

        final rangeResponse = await _sendBinaryRequest(
          method: 'GET',
          url: Uri.parse(
            'http://127.0.0.1:$port/api/download/$songId?downloadToken=$downloadToken',
          ),
          headers: <String, String>{HttpHeaders.rangeHeader: 'bytes=10-19'},
        );
        expect(rangeResponse.statusCode, 206);
        expect(rangeResponse.bodyBytes.length, 10);
        expect(
          rangeResponse.headers[HttpHeaders.contentRangeHeader],
          'bytes 10-19/1024',
        );
        expect(
          rangeResponse.headers[HttpHeaders.contentLengthHeader],
          '10',
        );

        final invalidRangeResponse = await _sendBinaryRequest(
          method: 'GET',
          url: Uri.parse(
            'http://127.0.0.1:$port/api/download/$songId?downloadToken=$downloadToken',
          ),
          headers: <String, String>{HttpHeaders.rangeHeader: 'bytes=2048-4096'},
        );
        expect(invalidRangeResponse.statusCode, 416);
        expect(
          invalidRangeResponse.headers[HttpHeaders.contentRangeHeader],
          'bytes */1024',
        );

        // Existing stream range behavior must remain intact.
        final streamRangeResponse = await _sendBinaryRequest(
          method: 'GET',
          url: Uri.parse(
            'http://127.0.0.1:$port/api/stream/$songId?streamToken=$streamToken',
          ),
          headers: <String, String>{HttpHeaders.rangeHeader: 'bytes=0-3'},
        );
        expect(streamRangeResponse.statusCode, 206);
        expect(
          streamRangeResponse.headers[HttpHeaders.contentRangeHeader],
          'bytes 0-3/1024',
        );
      },
    );

    test(
      'P4-2: scan completion broadcasts both library_updated and sync_token_advanced',
      () async {
        await server.initializeAuth(
          usersFilePath: p.join(testDir.path, 'users_ws.json'),
          sessionsFilePath: p.join(testDir.path, 'sessions_ws.json'),
          forceReinitialize: true,
        );

        final musicDir =
            await Directory(p.join(testDir.path, 'music')).create();
        await _writeAudioStub(
            p.join(musicDir.path, 'Phase4 Artist - Track.mp3'));

        final port = await startHttpTestServer(server);

        final webSocket =
            await WebSocket.connect('ws://127.0.0.1:$port/api/ws');

        final completer = Completer<void>();
        Map<String, dynamic>? libraryUpdated;
        Map<String, dynamic>? syncTokenAdvanced;
        late final StreamSubscription<dynamic> subscription;
        subscription = webSocket.listen((raw) {
          if (raw is! String) {
            return;
          }

          final decoded = jsonDecode(raw) as Map<String, dynamic>;
          final type = decoded['type'] as String?;
          if (type == 'library_updated' && libraryUpdated == null) {
            libraryUpdated = decoded;
          }
          if (type == 'sync_token_advanced' && syncTokenAdvanced == null) {
            syncTokenAdvanced = decoded;
          }
          if (libraryUpdated != null && syncTokenAdvanced != null) {
            if (!completer.isCompleted) {
              completer.complete();
            }
          }
        });

        webSocket.add(
          jsonEncode({
            'type': 'identify',
            'data': {
              'deviceId': 'phase4-ws-device',
              'deviceName': 'Phase 4 WS',
            },
            'timestamp': DateTime.now().toIso8601String(),
          }),
        );

        await server.libraryManager.scanMusicFolder(musicDir.path);

        await Future.any([
          completer.future,
          Future<void>.delayed(
            const Duration(seconds: 20),
            () => throw StateError(
              'Timed out waiting for library_updated + sync_token_advanced',
            ),
          ),
        ]);

        expect(libraryUpdated, isNotNull);
        expect(syncTokenAdvanced, isNotNull);
        final syncData = syncTokenAdvanced!['data'] as Map<String, dynamic>?;
        expect(syncData, isNotNull);
        expect(syncData!['reason'], equals('scan_complete'));
        expect(syncData['latestToken'], isA<int>());
        expect(syncData['latestToken'] as int, greaterThan(0));

        await subscription.cancel();
        await webSocket.close();
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test('server stop safely closes active websocket clients', () async {
      await server.initializeAuth(
        usersFilePath: p.join(testDir.path, 'users_stop_ws.json'),
        sessionsFilePath: p.join(testDir.path, 'sessions_stop_ws.json'),
        forceReinitialize: true,
      );

      final port = await startHttpTestServer(server);

      final sockets = await Future.wait([
        WebSocket.connect('ws://127.0.0.1:$port/api/ws'),
        WebSocket.connect('ws://127.0.0.1:$port/api/ws'),
      ]);
      for (var index = 0; index < sockets.length; index++) {
        sockets[index].add(
          jsonEncode({
            'type': 'identify',
            'data': {
              'deviceId': 'stop-ws-$index',
              'deviceName': 'Stop WS $index',
            },
            'timestamp': DateTime.now().toIso8601String(),
          }),
        );
      }

      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (server.connectionManager.clientCount < sockets.length &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(server.connectionManager.clientCount, sockets.length);

      final shutdownTimer = Stopwatch()..start();
      await expectLater(server.stop(), completes);
      shutdownTimer.stop();
      expect(shutdownTimer.elapsed, lessThan(const Duration(seconds: 3)));
      expect(server.connectionManager.clientCount, 0);
    });

    test(
      'PF-5: invalid flag combo enableDownloadJobs=true with enableV2Api=false is rejected',
      () {
        expect(
          () => server.setFeatureFlags(
            const AriamiFeatureFlags(
              enableV2Api: false,
              enableDownloadJobs: true,
            ),
          ),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('enableDownloadJobs=true requires enableV2Api=true'),
            ),
          ),
        );
      },
    );

    test(
      'PF-5: v2 startup requires catalog repository availability',
      () async {
        // Force catalog initialization failure so repository is unavailable.
        server.libraryManager
            .setCachePath('/dev/null/ariami-invalid/metadata_cache.json');
        server.setFeatureFlags(const AriamiFeatureFlags(enableV2Api: true));

        await expectLater(
          () => server.start(
            advertisedIp: '127.0.0.1',
            bindAddress: '127.0.0.1',
            port: 0,
          ),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('requires catalog repository availability'),
            ),
          ),
        );
      },
    );
  });
}

void _seedCatalog(CatalogRepository repository, {String? audioDir}) {
  final songDir = audioDir ?? '/tmp';
  repository.upsertAlbum(
    CatalogAlbumRecord(
      id: 'album-a',
      title: 'Album A',
      artist: 'Artist A',
      year: 2021,
      coverArtKey: 'album-a',
      songCount: 1,
      durationSeconds: 120,
      updatedToken: 1,
    ),
  );
  repository.upsertAlbum(
    CatalogAlbumRecord(
      id: 'album-b',
      title: 'Album B',
      artist: 'Artist B',
      year: 2022,
      coverArtKey: 'album-b',
      songCount: 1,
      durationSeconds: 180,
      updatedToken: 2,
    ),
  );
  repository.upsertAlbum(
    CatalogAlbumRecord(
      id: 'album-c',
      title: 'Album C',
      artist: 'Artist C',
      year: 2023,
      coverArtKey: 'album-c',
      songCount: 1,
      durationSeconds: 240,
      updatedToken: 3,
    ),
  );

  repository.upsertSong(
    CatalogSongRecord(
      id: 'song-a',
      filePath: p.join(songDir, 'song-a.mp3'),
      title: 'Song A',
      artist: 'Artist A',
      albumId: 'album-a',
      durationSeconds: 120,
      trackNumber: 1,
      fileSizeBytes: 1000,
      modifiedEpochMs: 100,
      bitrateKbps: 320,
      artworkKey: 'album-a',
      updatedToken: 4,
    ),
  );
  repository.upsertSong(
    CatalogSongRecord(
      id: 'song-b',
      filePath: p.join(songDir, 'song-b.mp3'),
      title: 'Song B',
      artist: 'Artist B',
      albumId: 'album-b',
      durationSeconds: 180,
      trackNumber: 1,
      fileSizeBytes: 1001,
      modifiedEpochMs: 101,
      artworkKey: 'album-b',
      updatedToken: 5,
    ),
  );
  repository.upsertSong(
    CatalogSongRecord(
      id: 'song-c',
      filePath: p.join(songDir, 'song-c.mp3'),
      title: 'Song C',
      artist: 'Artist C',
      albumId: 'album-c',
      durationSeconds: 240,
      trackNumber: 1,
      fileSizeBytes: 1002,
      modifiedEpochMs: 102,
      artworkKey: 'album-c',
      updatedToken: 6,
    ),
  );

  repository.upsertPlaylist(
    CatalogPlaylistRecord(
      id: 'playlist-a',
      name: 'Playlist A',
      songCount: 2,
      durationSeconds: 300,
      updatedToken: 7,
    ),
  );
  repository.upsertPlaylistSong(
    CatalogPlaylistSongRecord(
      playlistId: 'playlist-a',
      songId: 'song-a',
      position: 0,
      updatedToken: 8,
    ),
  );
  repository.upsertPlaylistSong(
    CatalogPlaylistSongRecord(
      playlistId: 'playlist-a',
      songId: 'song-b',
      position: 1,
      updatedToken: 9,
    ),
  );

  final now = DateTime.now().millisecondsSinceEpoch;
  repository.appendChangeEvents(<CatalogChangeEventInput>[
    CatalogChangeEventInput(
      entityType: 'album',
      entityId: 'album-a',
      op: 'upsert',
      payloadJson:
          '{"id":"album-a","title":"Album A","artist":"Artist A","coverArt":"/api/artwork/album-a","songCount":1,"duration":120}',
      occurredEpochMs: now,
    ),
    CatalogChangeEventInput(
      entityType: 'song',
      entityId: 'song-a',
      op: 'upsert',
      payloadJson:
          '{"id":"song-a","title":"Song A","artist":"Artist A","albumId":"album-a","duration":120,"trackNumber":1}',
      occurredEpochMs: now + 1,
    ),
    CatalogChangeEventInput(
      entityType: 'song',
      entityId: 'song-b',
      op: 'upsert',
      payloadJson:
          '{"id":"song-b","title":"Song B","artist":"Artist B","albumId":"album-b","duration":180,"trackNumber":1}',
      occurredEpochMs: now + 2,
    ),
    CatalogChangeEventInput(
      entityType: 'song',
      entityId: 'song-c',
      op: 'upsert',
      payloadJson:
          '{"id":"song-c","title":"Song C","artist":"Artist C","albumId":"album-c","duration":240,"trackNumber":1}',
      occurredEpochMs: now + 3,
    ),
    CatalogChangeEventInput(
      entityType: 'playlist',
      entityId: 'playlist-a',
      op: 'upsert',
      payloadJson:
          '{"id":"playlist-a","name":"Playlist A","songCount":2,"duration":300,"songIds":["song-a","song-b"]}',
      occurredEpochMs: now + 4,
    ),
  ]);
}

Future<void> _writeAudioStub(String filePath) async {
  final file = File(filePath);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(List<int>.filled(1024, 0), flush: true);
}

class _JsonHttpResponse {
  _JsonHttpResponse({
    required this.statusCode,
    required this.jsonBody,
  });

  final int statusCode;
  final Map<String, dynamic> jsonBody;
}

class _BinaryHttpResponse {
  _BinaryHttpResponse({
    required this.statusCode,
    required this.headers,
    required this.bodyBytes,
  });

  final int statusCode;
  final Map<String, String> headers;
  final List<int> bodyBytes;
}

Future<_JsonHttpResponse> _sendJsonRequest({
  required String method,
  required Uri url,
  Map<String, String>? headers,
  Map<String, dynamic>? jsonBody,
}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, url);
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    headers?.forEach(request.headers.set);

    if (jsonBody != null) {
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.write(jsonEncode(jsonBody));
    }

    final response = await request.close();
    final body = await utf8.decodeStream(response);
    final decoded = body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(body) as Map<String, dynamic>;
    return _JsonHttpResponse(
      statusCode: response.statusCode,
      jsonBody: decoded,
    );
  } finally {
    client.close(force: true);
  }
}

Future<_BinaryHttpResponse> _sendBinaryRequest({
  required String method,
  required Uri url,
  Map<String, String>? headers,
}) async {
  final client = HttpClient();
  try {
    final request = await client.openUrl(method, url);
    headers?.forEach(request.headers.set);

    final response = await request.close();
    final bodyBytes = await response.fold<List<int>>(
      <int>[],
      (bytes, chunk) => bytes..addAll(chunk),
    );

    final responseHeaders = <String, String>{};
    response.headers.forEach((name, values) {
      responseHeaders[name] = values.join(',');
    });

    return _BinaryHttpResponse(
      statusCode: response.statusCode,
      headers: responseHeaders,
      bodyBytes: bodyBytes,
    );
  } finally {
    client.close(force: true);
  }
}

class _FakeTranscodingService extends TranscodingService {
  _FakeTranscodingService({
    required super.cacheDirectory,
    required this.transcodedFile,
  });

  final File transcodedFile;

  int getTranscodedFileCalls = 0;
  int warmTranscodedFileCalls = 0;
  String? lastSourcePath;
  String? lastSongId;
  QualityPreset? lastQuality;
  TranscodeRequestType? lastRequestType;
  String? lastWarmupSongId;
  QualityPreset? lastWarmupQuality;

  @override
  Future<File?> getTranscodedFile(
    String sourcePath,
    String songId,
    QualityPreset quality, {
    TranscodeRequestType requestType = TranscodeRequestType.streaming,
    TranscodeOutputFormat outputFormat = TranscodeOutputFormat.aac,
    int? sourceBitrateKbps,
  }) async {
    getTranscodedFileCalls++;
    lastSourcePath = sourcePath;
    lastSongId = songId;
    lastQuality = quality;
    lastRequestType = requestType;
    return transcodedFile;
  }

  @override
  Future<bool> warmTranscodedFile(
    String sourcePath,
    String songId,
    QualityPreset quality, {
    int? sourceBitrateKbps,
  }) async {
    warmTranscodedFileCalls++;
    lastWarmupSongId = songId;
    lastWarmupQuality = quality;
    return true;
  }
}
