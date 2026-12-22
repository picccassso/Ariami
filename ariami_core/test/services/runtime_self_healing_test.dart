import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:ariami_core/models/library_structure.dart';
import 'package:ariami_core/models/music_availability.dart';
import 'package:ariami_core/models/scan_diagnostics.dart';
import 'package:ariami_core/services/discovery/discovery_protocol.dart';
import 'package:ariami_core/services/discovery/discovery_responder.dart';
import 'package:ariami_core/services/library/folder_watcher.dart';
import 'package:ariami_core/services/library/library_manager.dart';
import 'package:ariami_core/services/library/library_scanner_isolate.dart';
import 'package:ariami_core/utils/process_runner.dart';
import 'package:test/test.dart';
import 'package:watcher/watcher.dart';

Future<void> _stalledScanIsolate(ScanParams params) async {
  params.sendPort.send(const ScanProgressMessage(
    type: ScanMessageType.progress,
    stage: 'collecting',
    message: 'Started',
  ));
  await Future<void>.delayed(const Duration(seconds: 30));
}

Future<void> _steadyProgressScanIsolate(ScanParams params) async {
  for (var i = 1; i <= 5; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    params.sendPort.send(ScanProgressMessage(
      type: ScanMessageType.progress,
      stage: 'extracting',
      current: i,
      total: 5,
      percentage: i * 20.0,
      message: 'Step $i',
    ));
  }
  params.sendPort.send(ScanResultMessage(
    type: ScanMessageType.complete,
    library: LibraryStructure(
      albums: const {},
      standaloneSongs: const [],
      folderPlaylists: const [],
    ),
    scanTime: DateTime.now(),
  ));
}

void main() {
  group('runProcessWithTimeout', () {
    test('returns stdout as String or Uint8List on normal completion',
        () async {
      final textResult = await runProcessWithTimeout(
        '/bin/sh',
        ['-c', 'printf "ok"'],
        timeout: const Duration(seconds: 5),
      );
      expect(textResult.exitCode, 0);
      expect(textResult.stdout, 'ok');

      final bytesResult = await runProcessWithTimeout(
        '/bin/sh',
        ['-c', 'printf "ok"'],
        timeout: const Duration(seconds: 5),
        stdoutAsBytes: true,
      );
      expect(bytesResult.exitCode, 0);
      expect(bytesResult.stdout, isA<Uint8List>());
      expect(bytesResult.stdout, equals('ok'.codeUnits));
    }, skip: Platform.isWindows);

    test('kills a hung child process on timeout', () async {
      final tempDir = await Directory.systemTemp.createTemp('ariami_proc_');
      addTearDown(() => tempDir.delete(recursive: true));
      final pidFile = File('${tempDir.path}/child.pid');

      await expectLater(
        runProcessWithTimeout(
          '/bin/sh',
          ['-c', 'echo \$\$ > "\$1"; exec sleep 30', '_', pidFile.path],
          timeout: const Duration(milliseconds: 250),
          killGracePeriod: const Duration(milliseconds: 100),
        ),
        throwsA(isA<TimeoutException>()),
      );

      expect(await pidFile.exists(), isTrue);
      final pid = int.parse((await pidFile.readAsString()).trim());
      final check = Process.runSync('kill', ['-0', '$pid']);
      expect(check.exitCode, isNot(0),
          reason: 'timed-out child process $pid must be terminated');
    }, skip: Platform.isWindows);
  });

  group('FolderWatcher self-healing', () {
    test('re-attaches after stream error and unexpected close', () async {
      final controllers = <StreamController<WatchEvent>>[];
      final watcher = FolderWatcher(
        watchStreamFactory: (_) {
          final controller = StreamController<WatchEvent>();
          controllers.add(controller);
          return controller.stream;
        },
        reconnectDelays: const [
          Duration(milliseconds: 25),
          Duration(milliseconds: 40),
        ],
        debounceDelay: const Duration(milliseconds: 15),
      );
      addTearDown(watcher.dispose);

      final received = <String>[];
      final sub = watcher.changes.listen((batch) {
        received.addAll(batch.map((c) => c.path));
      });
      addTearDown(sub.cancel);

      watcher.startWatching('/music');
      expect(controllers.length, 1);

      // Stream error triggers reconnect.
      controllers[0].addError(const FileSystemException('NAS dropped'));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(controllers.length, 2);

      // Unexpected stream completion (onDone) triggers reconnect.
      await controllers[1].close();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controllers.length, 3);

      // Re-attached stream delivers audio file events normally.
      controllers[2].add(WatchEvent(ChangeType.ADD, '/music/recovered.mp3'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(received, contains('/music/recovered.mp3'));
    });

    test('stopWatching cancels pending reconnect timer', () async {
      final controllers = <StreamController<WatchEvent>>[];
      final watcher = FolderWatcher(
        watchStreamFactory: (_) {
          final controller = StreamController<WatchEvent>();
          controllers.add(controller);
          return controller.stream;
        },
        reconnectDelays: const [Duration(milliseconds: 120)],
      );
      addTearDown(watcher.dispose);

      watcher.startWatching('/music');
      controllers[0].addError(const FileSystemException('transient'));
      await Future<void>.delayed(Duration.zero);
      expect(watcher.hasPendingReconnect, isTrue);

      watcher.stopWatching();
      expect(watcher.hasPendingReconnect, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(controllers.length, 1);
    });
  });

  group('LibraryScannerIsolate stall timeout', () {
    test('kills stalled isolate and returns null library', () async {
      final stopwatch = Stopwatch()..start();
      final result = await LibraryScannerIsolate.scan(
        '/unused',
        stallTimeout: const Duration(milliseconds: 150),
        isolateEntryPointForTesting: _stalledScanIsolate,
      );
      stopwatch.stop();

      expect(result.library, isNull);
      expect(stopwatch.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 120)));
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 3)));
    });

    test('resets stall timer on steady progress updates', () async {
      var progressEvents = 0;
      final result = await LibraryScannerIsolate.scan(
        '/unused',
        stallTimeout: const Duration(milliseconds: 140),
        onProgress: (_) => progressEvents++,
        isolateEntryPointForTesting: _steadyProgressScanIsolate,
      );

      expect(result.library, isNotNull);
      expect(progressEvents, 5);
    });
  });

  group('LibraryManager scanFailed backoff', () {
    late Directory tempDir;
    late Directory musicDir;
    late LibraryManager manager;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ariami_backoff_');
      musicDir = Directory('${tempDir.path}/music')..createSync();
      File('${musicDir.path}/track.mp3').writeAsBytesSync(List.filled(1024, 1));
      manager = LibraryManager()..clear();
      manager.setCachePath('${tempDir.path}/metadata.json');
    });

    tearDown(() async {
      manager.clear();
      await tempDir.delete(recursive: true);
    });

    test('backs off on repeated scanFailed and resets on manual scan or success',
        () async {
      expect(manager.catalogRecoveredFromCorruption, isFalse);

      var failScan = true;
      var scanAttempts = 0;
      manager.setAvailabilityProbeDelaysForTesting(
        defaultInterval: const Duration(milliseconds: 20),
        scanFailedBackoff: const [
          Duration(milliseconds: 25),
          Duration(milliseconds: 50),
          Duration(milliseconds: 100),
          Duration(milliseconds: 150),
        ],
      );
      manager.setScannerOverrideForTesting((_) async {
        scanAttempts++;
        if (failScan) {
          return (
            library: null,
            updatedCache: null,
            cacheHits: 0,
            cacheMisses: 0,
            scannedFileCount: 0,
            scanDiagnostics: const ScanDiagnostics(),
          );
        }
        return (
          library: LibraryStructure(
            albums: const {},
            standaloneSongs: const [],
            folderPlaylists: const [],
          ),
          updatedCache: const <String, Map<String, dynamic>>{},
          cacheHits: 0,
          cacheMisses: 0,
          scannedFileCount: 0,
          scanDiagnostics: const ScanDiagnostics(),
        );
      });

      // 1st failure -> first backoff step (25ms).
      await manager.scanMusicFolder(musicDir.path);
      expect(manager.musicAvailability, MusicAvailability.scanFailed);
      expect(manager.availabilityProbeDelay, const Duration(milliseconds: 25));

      // Wait for automatic retries to step through 50ms -> 100ms -> 150ms cap.
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (scanAttempts < 4 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
      expect(scanAttempts, greaterThanOrEqualTo(4));
      expect(manager.availabilityProbeDelay, const Duration(milliseconds: 150));

      // Manual scan resets backoff back to the first step even if still failing.
      await manager.scanMusicFolder(musicDir.path);
      expect(manager.musicAvailability, MusicAvailability.scanFailed);
      expect(manager.availabilityProbeDelay, const Duration(milliseconds: 25));

      // Successful scan resets back to the default probe interval.
      failScan = false;
      await manager.scanMusicFolder(musicDir.path);
      expect(manager.musicAvailability, MusicAvailability.empty);
      expect(manager.availabilityProbeDelay, const Duration(milliseconds: 20));
    });
  });

  group('DiscoveryResponder.refreshInterfaces', () {
    test('is a safe no-op when stopped and keeps beacon healthy when running',
        () async {
      final responder = DiscoveryResponder(beaconPort: 0);
      await responder.refreshInterfaces();
      expect(responder.isRunning, isFalse);

      await responder.start(
        httpPort: 8091,
        serviceName: 'refresh-test',
        version: '1.0.0',
      );
      addTearDown(responder.stop);

      await responder.refreshInterfaces();
      expect(responder.isRunning, isTrue);

      final prober =
          await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(prober.close);

      final replyCompleter = Completer<BeaconReply>();
      prober.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = prober.receive();
        if (datagram == null) return;
        final reply = DiscoveryProtocol.parseBeaconReply(datagram.data);
        if (reply != null && !replyCompleter.isCompleted) {
          replyCompleter.complete(reply);
        }
      });

      prober.send(
        DiscoveryProtocol.probePayload,
        InternetAddress.loopbackIPv4,
        responder.boundBeaconPort!,
      );

      final reply =
          await replyCompleter.future.timeout(const Duration(seconds: 5));
      expect(reply.port, 8091);
      expect(reply.name, 'refresh-test');
    });
  });
}
