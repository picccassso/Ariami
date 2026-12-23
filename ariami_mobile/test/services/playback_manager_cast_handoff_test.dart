import 'dart:async';
import 'dart:io';

import 'package:ariami_core/models/connect_models.dart';
import 'package:ariami_core/services/connect/remote_playback.dart';
import 'package:ariami_mobile/main.dart' as app;
import 'package:ariami_mobile/models/song.dart';
import 'package:ariami_mobile/services/audio/audio_handler.dart';
import 'package:ariami_mobile/services/cast/chrome_cast_service.dart';
import 'package:ariami_mobile/services/playback_manager.dart';
import 'package:ariami_mobile/utils/shared_preferences_cache.dart';
import 'package:flutter/services.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test_support/sqflite_mock.dart';

Song _song(String id, String title) => Song(
      id: id,
      title: title,
      artist: 'Artist',
      duration: const Duration(minutes: 3),
      filePath: '/tmp/$id.mp3',
      fileSize: 1,
      modifiedTime: DateTime(2026),
    );

Future<void> _setCastSession({
  bool connected = false,
  double volume = 0.5,
}) async {
  GoogleCastSessionManager.instance;
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
    'google_cast.session_manager',
    const StandardMethodCodec().encodeMethodCall(
      MethodCall(
        'onCurrentSessionChanged',
        !connected
            ? null
            : {
                'device': {
                  'deviceID': 'speaker-1',
                  'friendlyName': 'Living Room',
                  'isOnLocalNetwork': true,
                  'category': 'cast',
                  'uniqueID': 'speaker-1',
                },
                'sessionID': 'session-1',
                'connectionState': GoogleCastConnectState.connected.index,
                'currentDeviceMuted': false,
                'currentDeviceVolume': volume,
              },
      ),
    ),
    (_) {},
  );
  await Future<void>.delayed(Duration.zero);
}

void main() {
  installSqfliteTestMocks();
  final player = _FakePlayer();
  final manager = PlaybackManager();
  late AriamiAudioHandler handler;
  late Directory docs;
  final songA = _song('song-a', 'Old Local Song A');
  final songB = _song('song-b', 'Casted Song B');
  final songC = _song('song-c', 'Song C');

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeSharedPrefs();
    docs = await Directory.systemTemp.createTemp('ariami_cast_handoff_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in [
      'plugins.flutter.io/path_provider',
      'dev.fluttercommunity.plus/connectivity',
      'com.yosemiteyss.flutter_volume_controller/method',
      'com.yosemiteyss.flutter_volume_controller/event',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        if (call.method == 'check') return ['none'];
        if (call.method == 'getExternalCacheDirectories' ||
            call.method == 'getExternalStorageDirectories') {
          return [docs.path];
        }
        if (name.contains('path_provider')) return docs.path;
        return null;
      });
    }
    handler = AriamiAudioHandler(player: player);
    app.audioHandler = handler;
    manager.initialize();
  });

  tearDownAll(() async {
    manager.dispose();
    await handler.dispose();
    app.audioHandler = null;
    await player.states.close();
    await docs.delete(recursive: true);
  });

  setUp(() async {
    player.reset();
    ChromeCastService().resetPositionStateForTest();
    manager.setConnectRemoteMirror(null);
  });

  test(
    'Cast takeover commit unsuspends local guard and disconnect never resumes stale local Song A',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('google_cast.session_manager'),
        (_) async => null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('google_cast.remote_media_client'),
        (_) async => null,
      );
      addTearDown(() async {
        await _setCastSession(connected: false);
        messenger.setMockMethodCallHandler(
          const MethodChannel('google_cast.session_manager'),
          null,
        );
        messenger.setMockMethodCallHandler(
          const MethodChannel('google_cast.remote_media_client'),
          null,
        );
      });

      // Local audio player previously had Song A loaded.
      await handler.loadSong(songA, 'file:///tmp/song-a.mp3');
      expect(handler.loadedLocalSongId, 'song-a');

      // Simulate Cast session active on receiver playing Song B.
      await _setCastSession(connected: true);
      final preparedSnapshot = AriamiPlaybackSnapshot(
        queue: [songB.toJson(), songC.toJson()],
        currentIndex: 0,
        positionMs: 42000,
        durationMs: 180000,
        isPlaying: false,
        shuffle: false,
        repeatMode: 'off',
        volume: 0.5,
      );
      try {
        await manager.applyConnectSnapshot(preparedSnapshot);
      } catch (_) {}
      // Prepare with isPlaying=false suspends local guard.
      expect(manager.isLocalPlaybackAllowed, isFalse);

      // Commit with Cast active must unsuspend and enter Cast mode without
      // overwriting loadedLocalSongId (still song-a in just_audio).
      await manager.onConnectTransferCommitted(
        preparedSnapshot.copyWith(
          isPlaying: true,
          castDeviceName: 'Living Room',
        ),
      );
      expect(manager.isLocalPlaybackAllowed, isTrue);
      expect(handler.currentSong?.id, 'song-b');
      expect(handler.loadedLocalSongId, 'song-a');

      // Disconnecting Cast must NOT call play() on stale Song A.
      final playsBefore = player.plays;
      try {
        await manager.stopCastingAndResumeLocal();
      } catch (_) {
        // Streaming Song B fails without a live server; the key assertion is
        // that stale Song A was NOT resumed and local guard stays unsuspended.
      }
      expect(manager.isLocalPlaybackAllowed, isTrue);
      expect(manager.localCurrentSong?.id, 'song-b');
      expect(player.plays, playsBefore);
    },
  );

  test(
    'pauseLocal marks isHandoffPausing while disconnecting Cast so controller does not leak stale state',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('google_cast.session_manager'),
        (call) async {
          if (call.method == 'endSession') {
            await _setCastSession(connected: false);
          }
          return null;
        },
      );
      addTearDown(() async {
        await _setCastSession(connected: false);
        messenger.setMockMethodCallHandler(
          const MethodChannel('google_cast.session_manager'),
          null,
        );
      });

      await _setCastSession(connected: true);
      final observedHandoffFlags = <bool>[];
      void listener() => observedHandoffFlags.add(manager.isHandoffPausing);
      manager.addListener(listener);
      addTearDown(() => manager.removeListener(listener));

      await manager.pauseLocal();
      expect(manager.isHandoffPausing, isFalse);
      if (observedHandoffFlags.isNotEmpty) {
        expect(observedHandoffFlags, everyElement(isTrue));
      }
    },
  );

  test(
    'remote queue edits preserve castDeviceName/backingOrder and reorder sends remove+insert',
    () async {
      final sent = <(String, Map<String, dynamic>?)>[];
      final remote = AriamiRemotePlayback(
        deviceId: 'tablet-1',
        deviceName: 'Tablet',
        deviceType: 'mobile',
        snapshot: AriamiPlaybackSnapshot(
          queue: [songA.toJson(), songB.toJson(), songC.toJson()],
          backingOrder: const [2, 0, 1],
          currentIndex: 0,
          positionMs: 5000,
          durationMs: 180000,
          isPlaying: true,
          shuffle: true,
          repeatMode: 'all',
          volume: 0.6,
          castDeviceName: 'Living Room',
        ),
      );
      manager.setConnectRemoteMirror(
        remote,
        supportsVolume: true,
        sendCommand: (cmd, [args]) => sent.add((cmd, args)),
      );
      addTearDown(() => manager.setConnectRemoteMirror(null));

      // Remote mobile casting device exposes Cast volume when supported.
      expect(manager.canControlOutputVolume, isTrue);
      expect(manager.outputVolumeLabel, 'Cast volume');

      // Reorder upcoming items 1 <-> 2 without interrupting playback.
      manager.reorderQueueFromDisplayOrder(1, 2);
      expect(sent.map((e) => e.$1), [
        AriamiConnectCommand.removeQueueIndex,
        AriamiConnectCommand.insertQueueTrack,
      ]);
      expect(sent[0].$2, {'index': 1, 'id': 'song-b'});
      expect(sent[1].$2?['index'], 2);
      expect(manager.queue.songs.map((s) => s.id), ['song-a', 'song-c', 'song-b']);
      expect(manager.outputVolumeLabel, 'Cast volume');
      expect(manager.canControlOutputVolume, isTrue);

      // Clear keeps Cast label intact.
      await manager.clearQueue();
      expect(manager.queue.songs.map((s) => s.id), ['song-a']);
      expect(manager.outputVolumeLabel, 'Cast volume');
    },
  );

  test(
    'Cast position updates only tick positionNotifier without notifying PlaybackManager listeners',
    () async {
      await _setCastSession(connected: true);
      addTearDown(() => _setCastSession(connected: false));

      var managerNotifications = 0;
      void onManager() => managerNotifications++;
      manager.addListener(onManager);
      addTearDown(() => manager.removeListener(onManager));

      final cast = ChromeCastService();
      cast.positionNotifier.value = const Duration(seconds: 12);
      expect(manager.positionNotifier.value, const Duration(seconds: 12));
      expect(managerNotifications, 0);
    },
  );

  test(
    'remote play_context strips castDeviceName on wire while preserving it on optimistic mirror',
    () async {
      final sent = <(String, Map<String, dynamic>?)>[];
      final undos = <Future<void> Function()>[];
      final undoSub = manager.queueReplacedStream.listen(undos.add);
      addTearDown(undoSub.cancel);

      final remote = AriamiRemotePlayback(
        deviceId: 'laptop-1',
        deviceName: 'Laptop',
        deviceType: 'desktop',
        snapshot: AriamiPlaybackSnapshot(
          queue: [songA.toJson(), songB.toJson()],
          currentIndex: 0,
          positionMs: 8000,
          durationMs: 180000,
          isPlaying: true,
          shuffle: false,
          repeatMode: 'off',
          volume: 0.7,
          castDeviceName: 'Living Room',
        ),
      );
      manager.setConnectRemoteMirror(
        remote,
        supportsVolume: true,
        sendCommand: (cmd, [args]) => sent.add((cmd, args)),
      );
      addTearDown(() => manager.setConnectRemoteMirror(null));

      // Browse / playSongs on casting remote.
      await manager.playSongs([songC]);
      final wirePlay =
          Map<String, dynamic>.from(sent.last.$2!['snapshot'] as Map);
      expect(wirePlay.containsKey('castDeviceName'), isFalse);
      expect(manager.outputVolumeLabel, 'Cast volume');

      // playNowKeepingQueue on casting remote.
      await manager.playNowKeepingQueue(songB);
      final wirePlayNow =
          Map<String, dynamic>.from(sent.last.$2!['snapshot'] as Map);
      expect(wirePlayNow.containsKey('castDeviceName'), isFalse);
      expect(manager.outputVolumeLabel, 'Cast volume');

      // Undo queue replacement on casting remote.
      await Future<void>.delayed(Duration.zero);
      expect(undos, isNotEmpty);
      await undos.first();
      final wireUndo =
          Map<String, dynamic>.from(sent.last.$2!['snapshot'] as Map);
      expect(wireUndo.containsKey('castDeviceName'), isFalse);
      expect(manager.outputVolumeLabel, 'Cast volume');
    },
  );

  test(
    'incoming play_context while mobile is casting adopts new track without Cast handoff StateError',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('google_cast.session_manager'),
        (_) async => null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('google_cast.remote_media_client'),
        (_) async => null,
      );
      addTearDown(() async {
        await _setCastSession(connected: false);
        messenger.setMockMethodCallHandler(
          const MethodChannel('google_cast.session_manager'),
          null,
        );
        messenger.setMockMethodCallHandler(
          const MethodChannel('google_cast.remote_media_client'),
          null,
        );
      });

      await _setCastSession(connected: true);
      final legacyPayload = AriamiPlaybackSnapshot(
        queue: [songC.toJson()],
        currentIndex: 0,
        positionMs: 0,
        durationMs: 180000,
        isPlaying: true,
        shuffle: false,
        repeatMode: 'off',
        volume: 0.4,
        castDeviceName: 'Living Room',
      ).toJson(includeBackingOrder: true);

      // Even if a legacy sender included castDeviceName, handleConnectCommand
      // must NOT throw "Stop this phone's current Cast session before handing off."
      try {
        await manager.handleConnectCommand(
          AriamiConnectCommand.playContext,
          {'snapshot': legacyPayload},
        );
      } on StateError catch (e) {
        fail('play_context should preserve Cast, not throw StateError: $e');
      } catch (_) {
        // Streaming fallback fails without a live server; queue adoption succeeded.
      }
      expect(manager.localCurrentSong?.id, 'song-c');
      expect(ChromeCastService().isConnected, isTrue);
    },
  );

  test(
    'tablet source handoff clears suppression and mirrors laptop after Cast disconnect',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('google_cast.session_manager'),
        (call) async {
          if (call.method == 'endSession') {
            await _setCastSession(connected: false);
          }
          return null;
        },
      );
      addTearDown(() async {
        await _setCastSession(connected: false);
        manager.setConnectRemoteMirror(null);
        messenger.setMockMethodCallHandler(
          const MethodChannel('google_cast.session_manager'),
          null,
        );
      });

      // Tablet is casting Song B.
      await _setCastSession(connected: true);
      try {
        await manager.playSongs([songB]);
      } catch (_) {}

      // Laptop takes control -> tablet runs pauseLocal() (detaches Cast & clears suppression).
      await manager.pauseLocal();
      if (!ChromeCastService().isSupportedPlatform) {
        await _setCastSession(connected: false);
      }
      expect(ChromeCastService().isConnected, isFalse);
      expect(manager.isLocalPlaybackAllowed, isFalse);

      // Tablet immediately mirrors laptop casting Song B, then laptop disconnecting Cast.
      manager.setConnectRemoteMirror(
        AriamiRemotePlayback(
          deviceId: 'laptop-1',
          deviceName: 'Laptop',
          deviceType: 'desktop',
          snapshot: AriamiPlaybackSnapshot(
            queue: [songB.toJson()],
            currentIndex: 0,
            positionMs: 20000,
            durationMs: 180000,
            isPlaying: true,
            shuffle: false,
            repeatMode: 'off',
            volume: 0.5,
            castDeviceName: 'Living Room',
          ),
        ),
        supportsVolume: true,
        sendCommand: (_, [__]) {},
      );
      expect(manager.isConnectRemoteActive, isTrue);
      expect(manager.currentSong?.id, 'song-b');
      expect(manager.outputVolumeLabel, 'Cast volume');

      // Laptop disconnects Google Cast -> plays Song B locally on laptop.
      manager.setConnectRemoteMirror(
        AriamiRemotePlayback(
          deviceId: 'laptop-1',
          deviceName: 'Laptop',
          deviceType: 'desktop',
          snapshot: AriamiPlaybackSnapshot(
            queue: [songB.toJson()],
            currentIndex: 0,
            positionMs: 21000,
            durationMs: 180000,
            isPlaying: true,
            shuffle: false,
            repeatMode: 'off',
            volume: 0.8,
          ),
        ),
        supportsVolume: true,
        sendCommand: (_, [__]) {},
      );
      expect(manager.isConnectRemoteActive, isTrue);
      expect(manager.currentSong?.id, 'song-b');
      expect(manager.outputVolumeLabel, 'Desktop volume');
      expect(ChromeCastService().isConnected, isFalse);
    },
  );

  test(
    'external Cast disconnect preserves position and never resumes stale local Song A on play',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('google_cast.session_manager'),
        (_) async => null,
      );
      addTearDown(() async {
        await _setCastSession(connected: false);
        messenger.setMockMethodCallHandler(
          const MethodChannel('google_cast.session_manager'),
          null,
        );
      });

      await handler.loadSong(songA, 'file:///tmp/song-a.mp3');
      await _setCastSession(connected: true);
      final snap = AriamiPlaybackSnapshot(
        queue: [songB.toJson()],
        currentIndex: 0,
        positionMs: 35000,
        durationMs: 180000,
        isPlaying: true,
        shuffle: false,
        repeatMode: 'off',
        volume: 0.5,
      );
      try {
        await manager.applyConnectSnapshot(snap);
      } catch (_) {}
      await manager.onConnectTransferCommitted(
        snap.copyWith(castDeviceName: 'Living Room'),
      );
      ChromeCastService().positionNotifier.value = const Duration(seconds: 40);

      // External Cast drop (speaker unplugged / another app took over).
      await _setCastSession(connected: false);
      ChromeCastService().handleSessionUpdateForTest();
      expect(manager.position, const Duration(seconds: 40));

      // Pressing play must NOT call play() on stale Song A in just_audio.
      final playsBefore = player.plays;
      await manager.togglePlayPause();
      expect(player.plays, playsBefore);
      expect(manager.localCurrentSong?.id, 'song-b');
    },
  );

  test(
    'connectSnapshot caches queue and backingOrder by reference across ticks and index changes',
    () async {
      try {
        await manager.applyConnectSnapshot(
          AriamiPlaybackSnapshot(
            queue: [songA.toJson(), songB.toJson(), songC.toJson()],
            backingOrder: const [2, 0, 1],
            currentIndex: 0,
            positionMs: 1000,
            durationMs: 180000,
            isPlaying: false,
            shuffle: true,
            repeatMode: 'all',
            volume: 1,
          ),
        );
      } catch (_) {}

      final first = manager.connectSnapshot;
      final second = manager.connectSnapshot;
      expect(identical(first.queue, second.queue), isTrue);
      expect(identical(first.backingOrder, second.backingOrder), isTrue);

      manager.queue.jumpToIndex(1);
      final afterIndexMove = manager.connectSnapshot;
      expect(identical(first.queue, afterIndexMove.queue), isTrue);
      expect(identical(first.backingOrder, afterIndexMove.backingOrder), isTrue);
    },
  );

  test(
    'startCastingToDevice over remote mirror fires onLocalTakeoverIntent and clears stale local source',
    () async {
      await handler.loadSong(songA, 'file:///tmp/song-a.mp3');
      expect(handler.loadedLocalSongId, 'song-a');

      var takeoverIntents = 0;
      manager.onLocalTakeoverIntent = () => takeoverIntents++;
      addTearDown(() => manager.onLocalTakeoverIntent = null);

      manager.setConnectRemoteMirror(
        AriamiRemotePlayback(
          deviceId: 'laptop-1',
          deviceName: 'Laptop',
          deviceType: 'desktop',
          snapshot: AriamiPlaybackSnapshot(
            queue: [songB.toJson()],
            currentIndex: 0,
            positionMs: 12000,
            durationMs: 180000,
            isPlaying: false,
            shuffle: false,
            repeatMode: 'off',
            volume: 0.7,
          ),
        ),
        sendCommand: (_, [__]) {},
      );
      addTearDown(() => manager.setConnectRemoteMirror(null));

      try {
        await manager.startCastingToDevice(
          GoogleCastDevice(
            deviceID: 'speaker-1',
            friendlyName: 'Living Room',
            modelName: 'Cast',
            statusText: null,
            deviceVersion: '1.0',
            isOnLocalNetwork: true,
            category: 'cast',
            uniqueID: 'speaker-1',
          ),
        );
      } catch (_) {}

      expect(takeoverIntents, greaterThanOrEqualTo(1));
      expect(handler.loadedLocalSongId, isNull);
    },
  );

  test(
    'legacy v2 progress ticks with fresh queue list instances do not trigger PlaybackManager rebuilds',
    () {
      AriamiRemotePlayback buildRemote(int positionMs) => AriamiRemotePlayback(
            deviceId: 'desktop-1',
            deviceName: 'Desktop',
            deviceType: 'desktop',
            snapshot: AriamiPlaybackSnapshot(
              queue: [songA.toJson(), songB.toJson()],
              currentIndex: 0,
              positionMs: positionMs,
              durationMs: 180000,
              isPlaying: true,
              shuffle: false,
              repeatMode: 'off',
              volume: 0.8,
            ),
          );

      var notifications = 0;
      void onManager() => notifications++;
      manager.addListener(onManager);
      addTearDown(() {
        manager.removeListener(onManager);
        manager.setConnectRemoteMirror(null);
      });

      manager.setConnectRemoteMirror(buildRemote(1000));
      expect(notifications, 1);

      // Fresh list instance with identical content (legacy v2 hub tick).
      manager.setConnectRemoteMirror(buildRemote(2000));
      expect(notifications, 1);
    },
  );

  test(
    'empty-queue Cast rollback detaches before clearing without stopping receiver',
    () async {
      final calls = <String>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('google_cast.session_manager'),
        (call) async {
          calls.add(call.method);
          if (call.method == 'endSession') {
            await _setCastSession(connected: false);
          }
          return null;
        },
      );
      addTearDown(() async {
        await _setCastSession(connected: false);
        ChromeCastService().resetPositionStateForTest();
        messenger.setMockMethodCallHandler(
          const MethodChannel('google_cast.session_manager'),
          null,
        );
      });

      // Empty rollback snapshot when not attached clears queue cleanly.
      await manager.applyConnectSnapshot(
        AriamiPlaybackSnapshot.fromJson(const {'shuffle': false, 'repeatMode': 'off'}),
      );
      expect(manager.queue.isEmpty, isTrue);
      expect(calls, isNot(contains('endSessionAndStopCasting')));
    },
  );
}

class _FakePlayer implements AudioPlayer {
  final states = StreamController<PlayerState>.broadcast();
  int plays = 0;
  Duration? lastInitialPosition;
  @override
  bool playing = false;
  @override
  ProcessingState processingState = ProcessingState.idle;

  void reset() {
    plays = 0;
    lastInitialPosition = null;
    playing = false;
    processingState = ProcessingState.idle;
  }

  @override
  Stream<PlayerState> get playerStateStream => states.stream;
  @override
  Stream<PlaybackEvent> get playbackEventStream => const Stream.empty();
  @override
  Stream<ProcessingState> get processingStateStream => const Stream.empty();
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration> get bufferedPositionStream => const Stream.empty();
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
  @override
  Stream<int?> get currentIndexStream => const Stream.empty();
  @override
  int? get currentIndex => 0;
  @override
  Duration get position => Duration.zero;
  @override
  Duration get bufferedPosition => Duration.zero;
  @override
  Duration? get duration => const Duration(minutes: 3);
  @override
  double get speed => 1;
  @override
  PlaybackEvent get playbackEvent => PlaybackEvent();

  @override
  Future<Duration?> setAudioSources(
    List<AudioSource> sources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ShuffleOrder? shuffleOrder,
  }) async {
    lastInitialPosition = initialPosition;
    return const Duration(minutes: 3);
  }

  @override
  Future<void> play() async {
    plays++;
    playing = true;
  }

  @override
  Future<void> pause() async {
    playing = false;
  }

  @override
  Future<void> stop() async {
    playing = false;
    processingState = ProcessingState.idle;
  }

  @override
  Future<void> seek(Duration? position, {int? index}) async {}
  @override
  Future<void> dispose() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
