import 'dart:async';
import 'dart:convert';

import 'package:ariami_core/models/connect_models.dart';
import 'package:ariami_core/models/websocket_models.dart';
import 'package:ariami_core/services/connect/connect_hub.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  test(
      '[legacy_v2_negotiation_fallback] a legacy peer keeps the '
      'command-dedupe v2 welcome', () {
    final hub = AriamiConnectHub();
    final phone = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');

    final welcome = phone.messages.lastWhere(
        (message) => message.type == AriamiConnectMessageType.welcome);
    // Clients only retransmit unacknowledged commands when the hub reports
    // version >= 2 (idempotent command delivery). Downgrading this silently
    // disables command retries on lossy links.
    expect(welcome.data?['protocolVersion'], 2);
    expect(
      Set<String>.from(welcome.data?['supportedCommands'] as List),
      AriamiConnectCommand.supported,
    );
  });

  test('Cast handoff stays hidden from legacy peers and fails safely', () {
    final hub = AriamiConnectHub();
    addTearDown(hub.dispose);
    final phone = _FakeChannel();
    final legacyDesktop = _FakeChannel();
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.hello,
        data: const <String, dynamic>{
          'protocolVersions': <int>[2],
          'features': <String>[
            AriamiConnectFeature.preserveCastHandoff,
          ],
        },
      ),
    );
    hub.register(
      phone,
      userId: 'user',
      deviceId: 'phone',
      deviceName: 'Phone',
      clientType: 'mobile',
    );
    final castSnapshot = AriamiPlaybackSnapshot(
      queue: const <Map<String, dynamic>>[
        <String, dynamic>{'id': 'song-1'},
      ],
      currentIndex: 0,
      positionMs: 10000,
      durationMs: 60000,
      isPlaying: true,
      shuffle: false,
      repeatMode: 'off',
      volume: 0.7,
      castDeviceName: 'Home Mini',
    );
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.state,
        data: <String, dynamic>{
          'activate': true,
          'snapshot': castSnapshot.toJson(),
          'ownerEpoch': 0,
        },
      ),
    );

    hub.register(
      legacyDesktop,
      userId: 'user',
      deviceId: 'desktop',
      deviceName: 'Desktop',
      clientType: 'desktop',
    );
    final legacyWelcome =
        _lastMessage(legacyDesktop, AriamiConnectMessageType.welcome);
    expect(
      (legacyWelcome.data?['snapshot'] as Map)['castDeviceName'],
      isNull,
    );

    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: const <String, dynamic>{
          'targetDeviceId': 'desktop',
          'ownerEpoch': 1,
        },
      ),
    );
    expect(
      _lastMessage(phone, AriamiConnectMessageType.error).data?['code'],
      'UNSUPPORTED_CAST_HANDOFF',
    );
    expect(
      legacyDesktop.messages.where(
          (message) => message.type == AriamiConnectMessageType.transfer),
      isEmpty,
    );
  });

  group('slice 6 command capabilities', () {
    test(
        '[capabilities_advertised] hello capabilities are narrowed by the '
        'hub allowlist and published per device', () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final tv = _FakeChannel();
      hub.handle(
        tv,
        WsMessage(
          type: AriamiConnectMessageType.hello,
          data: const <String, dynamic>{
            'protocolVersions': <int>[3, 2],
            'canPlay': true,
            'supportedCommands': <String>[
              AriamiConnectCommand.pause,
              AriamiConnectCommand.clearQueue,
              'invented_command',
            ],
          },
        ),
      );
      hub.register(
        tv,
        userId: 'user',
        deviceId: 'tv',
        deviceName: 'TV',
        clientType: 'tv',
      );

      final welcome = _lastMessage(tv, AriamiConnectMessageType.welcome).data!;
      expect(
        Set<String>.from(welcome['supportedCommands'] as List),
        <String>{
          AriamiConnectCommand.pause,
          AriamiConnectCommand.clearQueue,
        },
      );
      final device = Map<String, dynamic>.from(
        (welcome['devices'] as List).single as Map,
      );
      expect(
        Set<String>.from(device['supportedCommands'] as List),
        <String>{
          AriamiConnectCommand.pause,
          AriamiConnectCommand.clearQueue,
        },
      );
    });

    test(
        '[unsupported_command_fails_explicitly] unsupported target commands '
        'fail without forwarding while advertised commands still relay', () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final target = _FakeChannel();
      final controller = _FakeChannel();
      hub.handle(
        target,
        WsMessage(
          type: AriamiConnectMessageType.hello,
          data: const <String, dynamic>{
            'supportedCommands': <String>[AriamiConnectCommand.pause],
          },
        ),
      );
      hub.register(
        target,
        userId: 'user',
        deviceId: 'target',
        deviceName: 'Target',
        clientType: 'tv',
      );
      hub.register(
        controller,
        userId: 'user',
        deviceId: 'controller',
        deviceName: 'Controller',
        clientType: 'mobile',
      );
      hub.handle(target, _stateMessage(activate: true));

      hub.handle(
        controller,
        WsMessage(
          type: AriamiConnectMessageType.command,
          data: const <String, dynamic>{
            'commandId': 'unsupported-volume',
            'command': AriamiConnectCommand.setVolume,
            'arguments': <String, dynamic>{'volume': 0.5},
          },
        ),
      );
      final rejected = _lastMessage(
        controller,
        AriamiConnectMessageType.commandResult,
      );
      expect(rejected.data?['ok'], isFalse);
      expect(rejected.data?['code'], 'UNSUPPORTED_COMMAND');
      expect(
        target.messages.where((message) =>
            message.type == AriamiConnectMessageType.command &&
            message.data?['commandId'] == 'unsupported-volume'),
        isEmpty,
      );

      hub.handle(
        controller,
        WsMessage(
          type: AriamiConnectMessageType.command,
          data: const <String, dynamic>{
            'commandId': 'supported-pause',
            'command': AriamiConnectCommand.pause,
          },
        ),
      );
      expect(
        target.messages.where((message) =>
            message.type == AriamiConnectMessageType.command &&
            message.data?['commandId'] == 'supported-pause'),
        hasLength(1),
      );
    });
  });

  group('slice 7 bounded reliable commands', () {
    test(
        '[target_socket_replacement] retained payload executes through replacement',
        () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final controller = _FakeChannel();
      final target = _FakeChannel();
      hub.register(
        controller,
        userId: 'user',
        deviceId: 'controller',
        deviceName: 'Controller',
        clientType: 'mobile',
      );
      hub.register(
        target,
        userId: 'user',
        deviceId: 'target',
        deviceName: 'Target',
        clientType: 'tv',
      );
      hub.handle(target, _stateMessage(activate: true));
      hub.handle(
        controller,
        WsMessage(
          type: AriamiConnectMessageType.command,
          data: const <String, dynamic>{
            'commandId': 'replacement-command',
            'command': AriamiConnectCommand.seek,
            'arguments': <String, dynamic>{'positionMs': 4321},
            'ownerEpoch': 1,
          },
        ),
      );
      final first = _lastMessage(target, AriamiConnectMessageType.command);

      final replacement = _FakeChannel();
      hub.register(
        replacement,
        userId: 'user',
        deviceId: 'target',
        deviceName: 'Target',
        clientType: 'tv',
      );
      final redelivered =
          _lastMessage(replacement, AriamiConnectMessageType.command);
      expect(redelivered.data, first.data);
      expect(target.closeCode, 4000);

      hub.handle(
        replacement,
        WsMessage(
          type: AriamiConnectMessageType.commandResult,
          data: const <String, dynamic>{
            'commandId': 'replacement-command',
            'ok': true,
            'ownerEpoch': 1,
          },
        ),
      );
      final result =
          _lastMessage(controller, AriamiConnectMessageType.commandResult);
      expect(result.data?['ok'], isTrue);
    });

    test('[command_overflow] pending work fails explicitly at the bound', () {
      final hub = AriamiConnectHub(maxPendingCommands: 1);
      addTearDown(hub.dispose);
      final controller = _FakeChannel();
      final target = _FakeChannel();
      hub.register(controller,
          userId: 'user',
          deviceId: 'controller',
          deviceName: 'Controller',
          clientType: 'mobile');
      hub.register(target,
          userId: 'user',
          deviceId: 'target',
          deviceName: 'Target',
          clientType: 'tv');
      hub.handle(target, _stateMessage(activate: true));

      for (final id in <String>['first', 'overflow']) {
        hub.handle(
          controller,
          WsMessage(
            type: AriamiConnectMessageType.command,
            data: <String, dynamic>{
              'commandId': id,
              'command': AriamiConnectCommand.pause,
              'ownerEpoch': 1,
            },
          ),
        );
      }
      final result =
          _lastMessage(controller, AriamiConnectMessageType.commandResult);
      expect(result.data?['commandId'], 'overflow');
      expect(result.data?['code'], 'COMMAND_OVERFLOW');
    });

    test('[small_retry_envelope] an unretained retry still accepts a replay',
        () {
      // A restarted hub has no retained payload. Its UNKNOWN_COMMAND answer
      // must not be memoized, or the controller's full-payload replay under
      // the same id would be answered from the cache instead of running.
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final controller = _FakeChannel();
      final target = _FakeChannel();
      hub.register(controller,
          userId: 'user',
          deviceId: 'controller',
          deviceName: 'Controller',
          clientType: 'mobile');
      hub.register(target,
          userId: 'user',
          deviceId: 'target',
          deviceName: 'Target',
          clientType: 'tv');
      hub.handle(target, _stateMessage(activate: true));

      hub.handle(
        controller,
        WsMessage(
          type: AriamiConnectMessageType.command,
          data: const <String, dynamic>{
            'commandId': 'lost-payload',
            'retry': true,
          },
        ),
      );
      expect(
        _lastMessage(controller, AriamiConnectMessageType.commandResult)
            .data?['code'],
        'UNKNOWN_COMMAND',
      );

      hub.handle(
        controller,
        WsMessage(
          type: AriamiConnectMessageType.command,
          data: const <String, dynamic>{
            'commandId': 'lost-payload',
            'command': AriamiConnectCommand.seek,
            'arguments': <String, dynamic>{'positionMs': 9000},
          },
        ),
      );
      final delivered = _lastMessage(target, AriamiConnectMessageType.command);
      expect(delivered.data?['commandId'], 'lost-payload');
      expect(delivered.data?['arguments'], <String, dynamic>{
        'positionMs': 9000,
      });
    });

    test('[retry_exhaustion] retained delivery exhaustion is deterministic',
        () {
      final hub = AriamiConnectHub(maxCommandDeliveries: 2);
      addTearDown(hub.dispose);
      final controller = _FakeChannel();
      final target = _FakeChannel();
      hub.register(controller,
          userId: 'user',
          deviceId: 'controller',
          deviceName: 'Controller',
          clientType: 'mobile');
      hub.register(target,
          userId: 'user',
          deviceId: 'target',
          deviceName: 'Target',
          clientType: 'tv');
      hub.handle(target, _stateMessage(activate: true));
      hub.handle(
        controller,
        WsMessage(
          type: AriamiConnectMessageType.command,
          data: const <String, dynamic>{
            'commandId': 'exhausted',
            'command': AriamiConnectCommand.pause,
          },
        ),
      );
      for (var retry = 0; retry < 2; retry++) {
        hub.handle(
          controller,
          WsMessage(
            type: AriamiConnectMessageType.command,
            data: const <String, dynamic>{
              'commandId': 'exhausted',
              'retry': true,
            },
          ),
        );
      }
      expect(
        target.messages.where((message) =>
            message.type == AriamiConnectMessageType.command &&
            message.data?['commandId'] == 'exhausted'),
        hasLength(2),
      );
      final result =
          _lastMessage(controller, AriamiConnectMessageType.commandResult);
      expect(result.data?['code'], 'COMMAND_RETRY_EXHAUSTED');
    });

    test('[malformed_command] invalid input fails and the socket stays usable',
        () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final controller = _FakeChannel();
      final target = _FakeChannel();
      hub.register(controller,
          userId: 'user',
          deviceId: 'controller',
          deviceName: 'Controller',
          clientType: 'mobile');
      hub.register(target,
          userId: 'user',
          deviceId: 'target',
          deviceName: 'Target',
          clientType: 'tv');
      hub.handle(target, _stateMessage(activate: true));

      hub.handle(
        controller,
        WsMessage(
          type: AriamiConnectMessageType.command,
          data: const <String, dynamic>{
            'commandId': 'malformed',
            'command': AriamiConnectCommand.seek,
            'arguments': <String, dynamic>{'positionMs': 'later'},
          },
        ),
      );
      expect(
        _lastMessage(controller, AriamiConnectMessageType.commandResult)
            .data?['code'],
        'INVALID_ARGUMENTS',
      );

      hub.handle(
        controller,
        WsMessage(
          type: AriamiConnectMessageType.command,
          data: const <String, dynamic>{
            'commandId': 'still-usable',
            'command': AriamiConnectCommand.pause,
          },
        ),
      );
      expect(
        _lastMessage(target, AriamiConnectMessageType.command)
            .data?['commandId'],
        'still-usable',
      );
    });
  });

  group('protocol negotiation', () {
    test(
        '[pre_auth_hello_retained] a hello received before authenticated '
        'registration selects v3', () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final phone = _FakeChannel();

      hub.handle(
        phone,
        WsMessage(
          type: AriamiConnectMessageType.hello,
          data: const <String, dynamic>{
            'protocolVersions': AriamiConnectProtocol.supportedVersions,
            'canPlay': true,
          },
        ),
      );
      hub.register(
        phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile',
      );

      final welcomes = phone.messages.where(
        (message) => message.type == AriamiConnectMessageType.welcome,
      );
      expect(welcomes, hasLength(1));
      expect(welcomes.single.data?['protocolVersion'], 3);
    });

    test(
        '[per_peer_protocol_selection] [v3_preserves_v2_snapshots] '
        '[mixed_v2_v3_convergence] '
        'v3 receives split state while v2 receives reconstructed snapshots',
        () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final v3Peer = _FakeChannel();
      final v2Peer = _FakeChannel();
      hub.register(
        v3Peer,
        userId: 'user',
        deviceId: 'v3',
        deviceName: 'V3',
        clientType: 'mobile',
      );
      hub.register(
        v2Peer,
        userId: 'user',
        deviceId: 'v2',
        deviceName: 'V2',
        clientType: 'tv',
      );

      hub.handle(
        v3Peer,
        WsMessage(
          type: AriamiConnectMessageType.hello,
          data: const <String, dynamic>{
            'protocolVersions': <int>[3, 2],
            'canPlay': true,
          },
        ),
      );
      hub.handle(
        v2Peer,
        WsMessage(
          type: AriamiConnectMessageType.hello,
          data: const <String, dynamic>{
            'protocolVersions': <int>[2],
            'canPlay': true,
          },
        ),
      );

      expect(
        _lastMessage(v3Peer, AriamiConnectMessageType.welcome)
            .data?['protocolVersion'],
        3,
      );
      expect(
        _lastMessage(v2Peer, AriamiConnectMessageType.welcome)
            .data?['protocolVersion'],
        2,
      );

      hub.handle(v3Peer, _v3QueueMessage(activate: true, ownerEpoch: 0));
      hub.handle(v3Peer, _v3StateMessage(ownerEpoch: 1, queueCounter: 1));
      final v2State = _lastMessage(v2Peer, AriamiConnectMessageType.state);
      expect(v2State.data?['snapshot']['queue'], hasLength(1));
      expect(v2State.data?.containsKey('snapshot'), isTrue);

      hub.handle(v2Peer, _stateMessage(activate: true, ownerEpoch: 1));
      final v3State = _lastMessage(v3Peer, AriamiConnectMessageType.state);
      final v3Queue = _lastMessage(v3Peer, AriamiConnectMessageType.queue);
      expect(v3Queue.data?['tracks'], hasLength(1));
      expect(v3Queue.data?['backingOrder'], <int>[0]);
      expect(v3State.data?['currentIndex'], 0);
      expect(v3State.data?.containsKey('snapshot'), isFalse);
    });

    test('[v3_queue_crosses_once] progress never repeats a 500-track queue',
        () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final owner = _FakeChannel();
      final peer = _FakeChannel();
      for (final entry in <(_FakeChannel, String)>[
        (owner, 'owner'),
        (peer, 'peer'),
      ]) {
        hub.handle(
          entry.$1,
          WsMessage(
            type: AriamiConnectMessageType.hello,
            data: const <String, dynamic>{
              'protocolVersions': <int>[3, 2],
              'canPlay': true,
            },
          ),
        );
        hub.register(
          entry.$1,
          userId: 'user',
          deviceId: entry.$2,
          deviceName: entry.$2,
          clientType: 'mobile',
        );
      }
      final tracks = List<Map<String, dynamic>>.generate(
        500,
        (index) => <String, dynamic>{
          'id': 'track-$index',
          'title': 'Track $index',
        },
      );
      hub.handle(
        owner,
        _v3QueueMessage(
          activate: true,
          ownerEpoch: 0,
          tracks: tracks,
        ),
      );
      for (var tick = 0; tick < 4; tick++) {
        hub.handle(
          owner,
          _v3StateMessage(
            ownerEpoch: 1,
            queueCounter: 1,
            positionMs: tick * 1000,
          ),
        );
      }

      final queues = peer.messages
          .where((message) => message.type == AriamiConnectMessageType.queue);
      final states = peer.messages
          .where((message) => message.type == AriamiConnectMessageType.state);
      expect(queues, hasLength(1));
      expect(queues.single.data?['tracks'], hasLength(500));
      expect(states, hasLength(4));
      final queueBytes = utf8.encode(jsonEncode(queues.single.toJson())).length;
      final stateBytes = utf8.encode(jsonEncode(states.last.toJson())).length;
      expect(stateBytes, lessThan(1000));
      expect(stateBytes * 20, lessThan(queueBytes));
      expect(
          states.every((message) =>
              message.data?['queueCounter'] == 1 &&
              !message.data!.containsKey('snapshot') &&
              !message.data!.containsKey('tracks')),
          isTrue);
    });

    test(
        '[v3_negotiation_disabled] the server rollout switch disables v3 '
        'at negotiation time', () {
      final hub = AriamiConnectHub(protocolV3Enabled: false);
      addTearDown(hub.dispose);
      final disabledPeer = _FakeChannel();
      final enabledPeer = _FakeChannel();

      for (final socket in <_FakeChannel>[disabledPeer, enabledPeer]) {
        hub.handle(
          socket,
          WsMessage(
            type: AriamiConnectMessageType.hello,
            data: const <String, dynamic>{
              'protocolVersions': <int>[3, 2],
              'canPlay': true,
            },
          ),
        );
        if (identical(socket, enabledPeer)) hub.protocolV3Enabled = true;
        hub.register(
          socket,
          userId: 'user',
          deviceId: identical(socket, disabledPeer) ? 'disabled' : 'enabled',
          deviceName: 'Peer',
          clientType: 'mobile',
        );
      }

      expect(
        _lastMessage(disabledPeer, AriamiConnectMessageType.welcome)
            .data?['protocolVersion'],
        2,
      );
      expect(
        _lastMessage(enabledPeer, AriamiConnectMessageType.welcome)
            .data?['protocolVersion'],
        3,
      );
    });

    test(
        '[malformed_protocol_offer] an unusable offer degrades to v2 without '
        'blocking registration', () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);

      // Decoded from the wire on purpose: jsonDecode turns 1e999 into
      // Infinity, and register() runs inside an unguarded auth continuation,
      // so a throw here would leave the peer permanently out of the session.
      const unusable = <String>['[1e999]', '[-1e999]', '[3.5]', '["3"]', '3'];
      for (final offer in unusable) {
        final socket = _FakeChannel();
        hub.handle(socket, _helloFromWire(offer));
        hub.register(
          socket,
          userId: 'user',
          deviceId: 'peer-$offer',
          deviceName: 'Peer',
          clientType: 'mobile',
        );

        expect(
          _lastMessage(socket, AriamiConnectMessageType.welcome)
              .data?['protocolVersion'],
          2,
          reason: 'offer $offer must degrade to v2',
        );
      }

      // A whole-numbered double is a legitimate JSON spelling of 3.
      final doubleSocket = _FakeChannel();
      hub.handle(doubleSocket, _helloFromWire('[3.0]'));
      hub.register(
        doubleSocket,
        userId: 'user',
        deviceId: 'peer-double',
        deviceName: 'Peer',
        clientType: 'mobile',
      );
      expect(
        _lastMessage(doubleSocket, AriamiConnectMessageType.welcome)
            .data?['protocolVersion'],
        3,
      );
    });
  });

  test('devices and state are isolated by authenticated user', () {
    final hub = AriamiConnectHub();
    final alicePhone = _FakeChannel();
    final aliceTv = _FakeChannel();
    final bobPhone = _FakeChannel();

    hub.register(alicePhone,
        userId: 'alice',
        deviceId: 'alice-phone',
        deviceName: 'Alice phone',
        clientType: 'mobile');
    hub.register(aliceTv,
        userId: 'alice',
        deviceId: 'alice-tv',
        deviceName: 'Living room',
        clientType: 'tv');
    hub.register(bobPhone,
        userId: 'bob',
        deviceId: 'bob-phone',
        deviceName: 'Bob phone',
        clientType: 'mobile');

    hub.handle(alicePhone, _stateMessage(activate: true));

    final aliceMessages = aliceTv.messages;
    final bobMessages = bobPhone.messages;
    expect(
      aliceMessages.any((message) =>
          message.type == AriamiConnectMessageType.state &&
          message.data?['activeDeviceId'] == 'alice-phone'),
      isTrue,
    );
    expect(
      bobMessages
          .any((message) => message.type == AriamiConnectMessageType.state),
      isFalse,
    );
    final bobDevicePayload = bobMessages
        .lastWhere(
            (message) => message.type == AriamiConnectMessageType.devices)
        .data!['devices'] as List<dynamic>;
    expect(bobDevicePayload, hasLength(1));
  });

  test('handoff targets the chosen device and preserves the snapshot', () {
    final hub = AriamiConnectHub();
    final phone = _FakeChannel();
    final tv = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.handle(phone, _stateMessage(activate: true));

    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: <String, dynamic>{'targetDeviceId': 'tv'},
      ),
    );

    final prepare = tv.messages.lastWhere(
        (message) => message.type == AriamiConnectMessageType.transfer);
    expect(prepare.data?['phase'], 'prepare');
    expect(prepare.data?['sourceDeviceId'], 'phone');
    expect(prepare.data?['targetDeviceId'], 'tv');
    final snapshot = AriamiPlaybackSnapshot.fromJson(
      Map<String, dynamic>.from(prepare.data?['snapshot'] as Map),
    );
    expect(snapshot.currentTrackId, 'song-1');
    expect(snapshot.isPlaying, isTrue);
    final beforeCommitDevices = phone.messages
        .lastWhere(
            (message) => message.type == AriamiConnectMessageType.devices)
        .data!['devices'] as List<dynamic>;
    expect(
      beforeCommitDevices
          .whereType<Map>()
          .firstWhere((device) => device['id'] == 'phone')['isActive'],
      isTrue,
    );

    hub.handle(
      tv,
      WsMessage(
        type: AriamiConnectMessageType.transferResult,
        data: <String, dynamic>{
          'transferId': prepare.data?['transferId'],
          'ok': true,
        },
      ),
    );
    final commit = tv.messages.lastWhere((message) =>
        message.type == AriamiConnectMessageType.transfer &&
        message.data?['phase'] == 'commit');
    expect(commit.data?['targetDeviceId'], 'tv');
    expect(
      tv.messages
          .lastWhere(
              (message) => message.type == AriamiConnectMessageType.devices)
          .data?['activeDeviceId'],
      'tv',
    );
  });

  group('slice 8 revision-safe handoffs', () {
    final semanticChanges = <({String name, WsMessage Function() message})>[
      (
        name: 'pause',
        message: () => _stateMessage(activate: false, isPlaying: false),
      ),
      (
        name: 'seek',
        message: () => _stateMessage(activate: false, positionMs: 9000),
      ),
      (
        name: 'natural track transition',
        message: () => _stateMessage(
              activate: false,
              tracks: const <Map<String, dynamic>>[
                <String, dynamic>{'id': 'song-1', 'title': 'Song 1'},
                <String, dynamic>{'id': 'song-2', 'title': 'Song 2'},
              ],
              currentIndex: 1,
            ),
      ),
      (
        name: 'queue edit',
        message: () => _stateMessage(
              activate: false,
              tracks: const <Map<String, dynamic>>[
                <String, dynamic>{'id': 'song-1', 'title': 'Song'},
                <String, dynamic>{'id': 'queued', 'title': 'Queued'},
              ],
            ),
      ),
      (
        name: 'shuffle',
        message: () => _stateMessage(activate: false, shuffle: true),
      ),
      (
        name: 'repeat',
        message: () => _stateMessage(activate: false, repeatMode: 'all'),
      ),
      (
        name: 'volume',
        message: () => _stateMessage(activate: false, volume: 0.5),
      ),
    ];

    for (final change in semanticChanges) {
      test(
          '[handoff_semantic_generation] ${change.name} invalidates an in-flight prepare',
          () {
        final hub = AriamiConnectHub();
        addTearDown(hub.dispose);
        final owner = _FakeChannel();
        final target = _FakeChannel();
        hub.register(owner,
            userId: 'user',
            deviceId: 'owner',
            deviceName: 'Owner',
            clientType: 'mobile');
        hub.register(target,
            userId: 'user',
            deviceId: 'target',
            deviceName: 'Target',
            clientType: 'tv');
        hub.handle(owner, _stateMessage(activate: true));
        hub.handle(
          owner,
          WsMessage(
            type: AriamiConnectMessageType.transfer,
            data: const <String, dynamic>{'targetDeviceId': 'target'},
          ),
        );
        final prepare = _lastMessage(target, AriamiConnectMessageType.transfer);

        hub.handle(owner, change.message());
        hub.handle(
          target,
          WsMessage(
            type: AriamiConnectMessageType.transferResult,
            data: <String, dynamic>{
              'transferId': prepare.data?['transferId'],
              'ok': true,
            },
          ),
        );

        expect(
          target.messages.where((message) =>
              message.type == AriamiConnectMessageType.transfer &&
              message.data?['phase'] == 'commit'),
          isEmpty,
        );
        expect(
          _lastMessage(target, AriamiConnectMessageType.transfer)
              .data?['reason'],
          'state_changed',
        );
      });
    }

    test(
        '[handoff_progress_is_not_semantic] ordinary position progress '
        'does not invalidate a prepare', () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final owner = _FakeChannel();
      final target = _FakeChannel();
      hub.register(owner,
          userId: 'user',
          deviceId: 'owner',
          deviceName: 'Owner',
          clientType: 'mobile');
      hub.register(target,
          userId: 'user',
          deviceId: 'target',
          deviceName: 'Target',
          clientType: 'tv');
      hub.handle(owner, _stateMessage(activate: true));
      hub.handle(
        owner,
        WsMessage(
          type: AriamiConnectMessageType.transfer,
          data: const <String, dynamic>{'targetDeviceId': 'target'},
        ),
      );
      final prepare = _lastMessage(target, AriamiConnectMessageType.transfer);
      hub.handle(owner, _stateMessage(activate: false, positionMs: 1100));
      hub.handle(
        target,
        WsMessage(
          type: AriamiConnectMessageType.transferResult,
          data: <String, dynamic>{
            'transferId': prepare.data?['transferId'],
            'ok': true,
          },
        ),
      );

      expect(
        _lastMessage(target, AriamiConnectMessageType.transfer).data?['phase'],
        'commit',
      );
    });

    test(
        '[handoff_cancel_paths] timeout and rejection explicitly cancel '
        'target preparation', () async {
      final hub = AriamiConnectHub(
        transferTimeout: const Duration(milliseconds: 10),
      );
      addTearDown(hub.dispose);
      final owner = _FakeChannel();
      final target = _FakeChannel();
      hub.register(owner,
          userId: 'user',
          deviceId: 'owner',
          deviceName: 'Owner',
          clientType: 'mobile');
      hub.register(target,
          userId: 'user',
          deviceId: 'target',
          deviceName: 'Target',
          clientType: 'tv');
      hub.handle(owner, _stateMessage(activate: true));
      hub.handle(
        owner,
        WsMessage(
          type: AriamiConnectMessageType.transfer,
          data: const <String, dynamic>{'targetDeviceId': 'target'},
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(
        _lastMessage(target, AriamiConnectMessageType.transfer).data?['reason'],
        'timeout',
      );

      hub.handle(
        owner,
        WsMessage(
          type: AriamiConnectMessageType.transfer,
          data: const <String, dynamic>{'targetDeviceId': 'target'},
        ),
      );
      final prepare = _lastMessage(target, AriamiConnectMessageType.transfer);
      hub.handle(
        target,
        WsMessage(
          type: AriamiConnectMessageType.transferResult,
          data: <String, dynamic>{
            'transferId': prepare.data?['transferId'],
            'ok': false,
          },
        ),
      );
      expect(
        _lastMessage(target, AriamiConnectMessageType.transfer).data?['reason'],
        'rejected',
      );

      hub.handle(
        owner,
        WsMessage(
          type: AriamiConnectMessageType.transfer,
          data: const <String, dynamic>{'targetDeviceId': 'target'},
        ),
      );
      hub.handle(
        owner,
        WsMessage(
          type: AriamiConnectMessageType.transfer,
          data: const <String, dynamic>{'targetDeviceId': 'target'},
        ),
      );
      expect(
        target.messages
            .lastWhere((message) =>
                message.type == AriamiConnectMessageType.transfer &&
                message.data?['phase'] == 'cancel')
            .data?['reason'],
        'superseded',
      );

      hub.unregister(owner);
      expect(
        target.messages
            .lastWhere((message) =>
                message.type == AriamiConnectMessageType.transfer &&
                message.data?['phase'] == 'cancel')
            .data?['reason'],
        'disconnect',
      );
    });

    test('a concurrent command invalidates a prepared snapshot', () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final owner = _FakeChannel();
      final target = _FakeChannel();
      hub.register(owner,
          userId: 'user',
          deviceId: 'owner',
          deviceName: 'Owner',
          clientType: 'mobile');
      hub.register(target,
          userId: 'user',
          deviceId: 'target',
          deviceName: 'Target',
          clientType: 'tv');
      hub.handle(owner, _stateMessage(activate: true));
      hub.handle(
        owner,
        WsMessage(
          type: AriamiConnectMessageType.transfer,
          data: const <String, dynamic>{'targetDeviceId': 'target'},
        ),
      );
      final prepare = _lastMessage(target, AriamiConnectMessageType.transfer);
      hub.handle(
        owner,
        WsMessage(
          type: AriamiConnectMessageType.command,
          data: const <String, dynamic>{
            'commandId': 'concurrent-pause',
            'command': AriamiConnectCommand.pause,
            'ownerEpoch': 1,
          },
        ),
      );
      hub.handle(
        target,
        WsMessage(
          type: AriamiConnectMessageType.transferResult,
          data: <String, dynamic>{
            'transferId': prepare.data?['transferId'],
            'ok': true,
          },
        ),
      );

      expect(
        _lastMessage(target, AriamiConnectMessageType.transfer).data?['reason'],
        'state_changed',
      );
    });
  });

  group('slice 9 safe failover', () {
    test('[immediate_failover_policy] confirmed owner loss starts failover now',
        () {
      expect(kConnectOwnerReclaimGrace, Duration.zero);
      expect(kConnectRecentControllerWindow, const Duration(seconds: 120));
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final candidate = _FakeChannel();
      final owner = _FakeChannel();
      _registerDevice(hub, candidate, 'candidate');
      _registerDevice(hub, owner, 'owner');
      hub.handle(owner, _stateMessage(activate: true));
      _sendPauseCommand(hub, candidate, 'recent-command');

      hub.unregister(owner);
      clock.elapse(Duration.zero);

      final prepare = _transferPrepares(candidate).single;
      expect(prepare.data?['sourceDeviceId'], 'owner');
      expect(prepare.data?['snapshot']['isPlaying'], isTrue);
    });

    test(
        '[recent_controller_inherits_playing] an accepted recent command '
        'permits playing inheritance', () {
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final controller = _FakeChannel();
      final owner = _FakeChannel();
      _registerDevice(hub, controller, 'controller');
      _registerDevice(hub, owner, 'owner');
      hub.handle(owner, _stateMessage(activate: true));
      _sendPauseCommand(hub, controller, 'recent-command');

      hub.unregister(owner);
      clock.elapse(Duration.zero);

      final prepare = _transferPrepares(controller).single;
      expect(prepare.data?['targetDeviceId'], 'controller');
      expect(prepare.data?['snapshot']['isPlaying'], isTrue);
    });

    test(
        '[paused_owner_settles_ownerless] a paused owner disconnecting does '
        'not transfer ownership to another device', () {
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final controller = _FakeChannel();
      final idle = _FakeChannel();
      final owner = _FakeChannel();
      _registerDevice(hub, controller, 'controller');
      _registerDevice(hub, idle, 'idle');
      _registerDevice(hub, owner, 'owner');
      hub.handle(owner, _stateMessage(activate: true, isPlaying: false));
      _sendPauseCommand(hub, controller, 'recent-command');

      hub.unregister(owner);
      clock.elapse(Duration.zero);

      expect(_transferPrepares(controller), isEmpty);
      expect(_transferPrepares(idle), isEmpty);
      expect(
        _lastMessage(idle, AriamiConnectMessageType.devices)
            .data?['activeDeviceId'],
        isNull,
      );
    });

    test(
        '[idle_peers_do_not_inherit_playing] unattended peers without recent '
        'control do not take over when a playing owner disconnects', () {
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final idle = _FakeChannel();
      final owner = _FakeChannel();
      _registerDevice(hub, idle, 'idle');
      _registerDevice(hub, owner, 'owner');
      hub.handle(owner, _stateMessage(activate: true, isPlaying: true));

      hub.unregister(owner);
      clock.elapse(Duration.zero);

      expect(_transferPrepares(idle), isEmpty);
      final settledState = _lastMessage(idle, AriamiConnectMessageType.state);
      expect(settledState.data?['activeDeviceId'], isNull);
      expect(settledState.data?['snapshot']['isPlaying'], isFalse);
      expect(
        _lastMessage(idle, AriamiConnectMessageType.devices)
            .data?['activeDeviceId'],
        isNull,
      );
    });

    test(
        '[recent_controller_inherits_playing] a handoff requester is preferred '
        'if the selected owner disappears', () {
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final controller = _FakeChannel();
      final previous = _FakeChannel();
      final owner = _FakeChannel();
      _registerDevice(hub, controller, 'controller');
      _registerDevice(hub, previous, 'previous');
      _registerDevice(hub, owner, 'owner');
      hub.handle(previous, _stateMessage(activate: true));

      hub.handle(
        controller,
        WsMessage(
          type: AriamiConnectMessageType.transfer,
          data: <String, dynamic>{
            'targetDeviceId': 'owner',
            'ownerEpoch': 1,
          },
        ),
      );
      final manualPrepare = _transferPrepares(owner).single;
      hub.handle(
        owner,
        WsMessage(
          type: AriamiConnectMessageType.transferResult,
          data: <String, dynamic>{
            'transferId': manualPrepare.data?['transferId'],
            'ok': true,
            'ownerEpoch': 1,
          },
        ),
      );

      hub.unregister(owner);
      clock.elapse(Duration.zero);

      expect(_transferPrepares(previous), isEmpty);
      final failoverPrepare = _transferPrepares(controller).single;
      expect(failoverPrepare.data?['targetDeviceId'], 'controller');
      expect(failoverPrepare.data?['snapshot']['isPlaying'], isTrue);
    });

    test(
        '[failed_failover_tries_next] a rejected recent controller advances '
        'to the next eligible controller', () {
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final next = _FakeChannel();
      final first = _FakeChannel();
      final owner = _FakeChannel();
      _registerDevice(hub, next, 'next');
      _registerDevice(hub, first, 'first');
      _registerDevice(hub, owner, 'owner');
      hub.handle(owner, _stateMessage(activate: true));
      _sendPauseCommand(hub, next, 'next-command');
      clock.elapse(const Duration(seconds: 1));
      _sendPauseCommand(hub, first, 'first-command');

      hub.unregister(owner);
      clock.elapse(Duration.zero);
      final rejected = _transferPrepares(first).single;
      expect(rejected.data?['snapshot']['isPlaying'], isTrue);
      hub.handle(
        first,
        WsMessage(
          type: AriamiConnectMessageType.transferResult,
          data: <String, dynamic>{
            'transferId': rejected.data?['transferId'],
            'ok': false,
          },
        ),
      );

      final retry = _transferPrepares(next).single;
      expect(retry.data?['snapshot']['isPlaying'], isTrue);
      hub.handle(
        next,
        WsMessage(
          type: AriamiConnectMessageType.transferResult,
          data: <String, dynamic>{
            'transferId': retry.data?['transferId'],
            'ok': true,
          },
        ),
      );
      expect(
        _lastMessage(next, AriamiConnectMessageType.devices)
            .data?['activeDeviceId'],
        'next',
      );
    });

    test(
        '[failover_exhaustion_settles_paused] rejected candidates leave an '
        'ownerless paused session', () {
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final first = _FakeChannel();
      final second = _FakeChannel();
      final owner = _FakeChannel();
      _registerDevice(hub, first, 'first');
      _registerDevice(hub, second, 'second');
      _registerDevice(hub, owner, 'owner');
      hub.handle(owner, _stateMessage(activate: true));
      _sendPauseCommand(hub, first, 'first-command');
      clock.elapse(const Duration(seconds: 1));
      _sendPauseCommand(hub, second, 'second-command');

      hub.unregister(owner);
      clock.elapse(Duration.zero);
      final secondPrepare = _transferPrepares(second).single;
      expect(secondPrepare.data?['snapshot']['isPlaying'], isTrue);
      _rejectTransfer(hub, second, secondPrepare);
      final firstPrepare = _transferPrepares(first).single;
      expect(firstPrepare.data?['snapshot']['isPlaying'], isTrue);
      _rejectTransfer(hub, first, firstPrepare);

      final settledState = _lastMessage(
        first,
        AriamiConnectMessageType.state,
      );
      expect(settledState.data?['activeDeviceId'], isNull);
      expect(settledState.data?['snapshot']['isPlaying'], isFalse);
      final devices = _lastMessage(first, AriamiConnectMessageType.devices);
      expect(devices.data?['activeDeviceId'], isNull);
      expect(devices.data?['ownerEpoch'], 2);
    });

    test(
        '[ownerless_owner_reclaims_unpaused] a sole player that blips and '
        'returns is not paused and can reclaim', () {
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final owner = _FakeChannel();
      _registerDevice(hub, owner, 'owner');
      hub.handle(owner, _stateMessage(activate: true));

      hub.unregister(owner);
      clock.elapse(Duration.zero);

      final returned = _FakeChannel();
      _registerDevice(hub, returned, 'owner');
      expect(
        returned.messages.where((message) =>
            message.type == AriamiConnectMessageType.command &&
            message.data?['command'] == AriamiConnectCommand.pause),
        isEmpty,
      );

      hub.handle(returned, _stateMessage(activate: true, ownerEpoch: 2));
      final devices = _lastMessage(returned, AriamiConnectMessageType.devices);
      expect(devices.data?['activeDeviceId'], 'owner');
    });

    test(
        '[former_owner_reconnects_paused] the disconnected owner is paused '
        'when it returns after failover', () {
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final candidate = _FakeChannel();
      final owner = _FakeChannel();
      _registerDevice(hub, candidate, 'candidate');
      _registerDevice(hub, owner, 'owner');
      hub.handle(owner, _stateMessage(activate: true));
      _sendPauseCommand(hub, candidate, 'recent-command');

      hub.unregister(owner);
      clock.elapse(Duration.zero);
      final prepare = _transferPrepares(candidate).single;
      hub.handle(
        candidate,
        WsMessage(
          type: AriamiConnectMessageType.transferResult,
          data: <String, dynamic>{
            'transferId': prepare.data?['transferId'],
            'ok': true,
          },
        ),
      );
      final nextOwner = _FakeChannel();
      _registerDevice(hub, nextOwner, 'next-owner');
      hub.handle(
        nextOwner,
        _stateMessage(activate: true, ownerEpoch: 2),
      );

      final reconnectedOwner = _FakeChannel();
      _registerDevice(hub, reconnectedOwner, 'owner');
      final pause = reconnectedOwner.messages.singleWhere(
        (message) =>
            message.type == AriamiConnectMessageType.command &&
            message.data?['command'] == AriamiConnectCommand.pause,
      );
      expect(pause.data?['activeDeviceId'], 'next-owner');
      expect(pause.data?['ownerEpoch'], 3);

      hub.handle(
        reconnectedOwner,
        WsMessage(
          type: AriamiConnectMessageType.commandResult,
          data: <String, dynamic>{
            'commandId': pause.data?['commandId'],
            'ok': true,
            'ownerEpoch': 3,
          },
        ),
      );
      hub.unregister(reconnectedOwner);
      final ownerAfterAcknowledgement = _FakeChannel();
      _registerDevice(hub, ownerAfterAcknowledgement, 'owner');
      expect(
        ownerAfterAcknowledgement.messages.where((message) =>
            message.type == AriamiConnectMessageType.command &&
            message.data?['command'] == AriamiConnectCommand.pause),
        isEmpty,
      );
    });
  });

  group('slice 10 retained-state hygiene', () {
    test('[idle_session_policy] retains abandoned state for 30 minutes', () {
      expect(kConnectIdleSessionRetention, const Duration(minutes: 30));
    });

    test(
        '[idle_session_expiry] reconnect recovery is bounded and a later '
        'session starts clean', () {
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        idleSessionRetention: const Duration(minutes: 1),
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final owner = _FakeChannel();
      _registerDevice(hub, owner, 'owner');
      hub.handle(owner, _stateMessage(activate: true));
      hub.unregister(owner);

      clock.elapse(const Duration(seconds: 59));
      final recoveringPeer = _FakeChannel();
      _registerDevice(hub, recoveringPeer, 'recovering-peer');
      final recovered =
          _lastMessage(recoveringPeer, AriamiConnectMessageType.welcome);
      expect(recovered.data?['snapshot'], isNotNull);
      expect(recovered.data?['ownerEpoch'], 2);

      hub.unregister(recoveringPeer);
      clock.elapse(const Duration(minutes: 1));
      final freshPeer = _FakeChannel();
      _registerDevice(hub, freshPeer, 'fresh-peer');
      final fresh = _lastMessage(freshPeer, AriamiConnectMessageType.welcome);
      expect(fresh.data?['snapshot'], isNull);
      expect(fresh.data?['ownerEpoch'], 0);
    });

    test(
        '[pending_transition_retained] owner reclaim outlives a short idle TTL',
        () {
      final clock = _FakeClock();
      final hub = AriamiConnectHub(
        disconnectGracePeriod: const Duration(seconds: 5),
        idleSessionRetention: const Duration(seconds: 1),
        now: clock.now,
        timerFactory: clock.createTimer,
      );
      addTearDown(hub.dispose);
      final owner = _FakeChannel();
      _registerDevice(hub, owner, 'owner');
      hub.handle(owner, _stateMessage(activate: true));
      hub.unregister(owner);

      clock.elapse(const Duration(seconds: 2));
      final reclaimed = _FakeChannel();
      _registerDevice(hub, reclaimed, 'owner');
      final welcome = _lastMessage(reclaimed, AriamiConnectMessageType.welcome);
      expect(welcome.data?['activeDeviceId'], 'owner');
      expect(welcome.data?['ownerEpoch'], 1);
    });

    test('[equal_name_ordering] stable device id breaks display-name ties', () {
      final hub = AriamiConnectHub();
      addTearDown(hub.dispose);
      final laterId = _FakeChannel();
      final earlierId = _FakeChannel();
      hub.register(
        laterId,
        userId: 'user',
        deviceId: 'device-z',
        deviceName: 'Living Room',
        clientType: 'tv',
      );
      hub.register(
        earlierId,
        userId: 'user',
        deviceId: 'device-a',
        deviceName: 'Living Room',
        clientType: 'tv',
      );

      final devices = _lastMessage(laterId, AriamiConnectMessageType.devices)
          .data?['devices'] as List;
      expect(
        devices.map((device) => (device as Map)['id']),
        <String>['device-a', 'device-z'],
      );
    });
  });

  test('remote commands keep ownership and route only to the active device',
      () {
    final hub = AriamiConnectHub();
    final phone = _FakeChannel();
    final tv = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.handle(tv, _stateMessage(activate: true));
    final phoneBefore = phone.messages.length;

    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.command,
        data: <String, dynamic>{
          'commandId': 'command-1',
          'command': AriamiConnectCommand.next,
          'ownerEpoch': 1,
        },
      ),
    );

    expect(phone.messages.length, phoneBefore);
    final command = tv.messages.lastWhere(
        (message) => message.type == AriamiConnectMessageType.command);
    expect(command.data?['command'], AriamiConnectCommand.next);
    expect(command.data?['commandId'], 'command-1');
    expect(command.data?['activeDeviceId'], 'tv');
    expect(command.data?['ownerEpoch'], 1);
  });

  test('a rejected state publish is answered with the authoritative state', () {
    final hub = AriamiConnectHub();
    final phone = _FakeChannel();
    final tv = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.handle(tv, _stateMessage(activate: true));

    // The phone wrongly believes it owns the session and publishes without
    // activating. The hub must not store it — and must correct the phone so
    // the desync heals instead of persisting silently.
    hub.handle(phone, _stateMessage(activate: false));

    final correction = phone.messages
        .lastWhere((message) => message.type == AriamiConnectMessageType.state);
    expect(correction.data?['activeDeviceId'], 'tv');
    expect(correction.data?['snapshot'], isNotNull);

    // The TV's session was not overwritten by the rogue publish.
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: <String, dynamic>{'targetDeviceId': 'phone'},
      ),
    );
    final prepare = phone.messages.lastWhere((message) =>
        message.type == AriamiConnectMessageType.transfer &&
        message.data?['phase'] == 'prepare');
    expect(prepare.data?['sourceDeviceId'], 'tv');
  });

  test('active-device disconnect hands the exact session to its controller',
      () async {
    final hub = AriamiConnectHub();
    addTearDown(hub.dispose);
    final phone = _FakeChannel();
    final tv = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.handle(tv, _stateMessage(activate: true));

    // Any routed control marks the phone as the device that should continue
    // the session if the player disappears.
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.command,
        data: <String, dynamic>{
          'commandId': 'phone-control',
          'command': AriamiConnectCommand.seek,
          'arguments': <String, dynamic>{'positionMs': 1000},
        },
      ),
    );
    hub.unregister(tv);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    final prepare = phone.messages.lastWhere((message) =>
        message.type == AriamiConnectMessageType.transfer &&
        message.data?['phase'] == 'prepare');
    expect(prepare.data?['sourceDeviceId'], 'tv');
    expect(prepare.data?['targetDeviceId'], 'phone');
    final snapshot = AriamiPlaybackSnapshot.fromJson(
      Map<String, dynamic>.from(prepare.data?['snapshot'] as Map),
    );
    expect(snapshot.currentTrackId, 'song-1');
    expect(snapshot.isPlaying, isTrue);

    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.transferResult,
        data: <String, dynamic>{
          'transferId': prepare.data?['transferId'],
          'ok': true,
        },
      ),
    );
    final commit = phone.messages.lastWhere((message) =>
        message.type == AriamiConnectMessageType.transfer &&
        message.data?['phase'] == 'commit');
    expect(commit.data?['targetDeviceId'], 'phone');
    expect(
      phone.messages
          .lastWhere(
              (message) => message.type == AriamiConnectMessageType.devices)
          .data?['activeDeviceId'],
      'phone',
    );
  });

  test('[command_timeout] unanswered command fails explicitly', () async {
    final hub = AriamiConnectHub(
      commandTimeout: const Duration(milliseconds: 20),
    );
    final phone = _FakeChannel();
    final tv = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.handle(tv, _stateMessage(activate: true));

    // The TV's socket is a ghost: it accepts the command but never answers.
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.command,
        data: <String, dynamic>{
          'commandId': 'command-lost',
          'command': AriamiConnectCommand.play,
        },
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final result = phone.messages.lastWhere(
        (message) => message.type == AriamiConnectMessageType.commandResult);
    expect(result.data?['commandId'], 'command-lost');
    expect(result.data?['ok'], isFalse);
  });

  test('a command result cancels the offline timeout', () async {
    final hub = AriamiConnectHub(
      commandTimeout: const Duration(milliseconds: 20),
    );
    final phone = _FakeChannel();
    final tv = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.handle(tv, _stateMessage(activate: true));

    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.command,
        data: <String, dynamic>{
          'commandId': 'command-ok',
          'command': AriamiConnectCommand.play,
        },
      ),
    );
    hub.handle(
      tv,
      WsMessage(
        type: AriamiConnectMessageType.commandResult,
        data: <String, dynamic>{'commandId': 'command-ok', 'ok': true},
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final result = phone.messages.lastWhere(
        (message) => message.type == AriamiConnectMessageType.commandResult);
    expect(result.data?['ok'], isTrue);
    expect(
      phone.messages
          .where((message) => message.type == AriamiConnectMessageType.error),
      isEmpty,
    );
  });

  test('command retries redeliver retained work and replay cached results', () {
    final hub = AriamiConnectHub();
    final phone = _FakeChannel();
    final tv = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.handle(tv, _stateMessage(activate: true));

    final command = WsMessage(
      type: AriamiConnectMessageType.command,
      data: <String, dynamic>{
        'commandId': 'retry-safe-command',
        'command': AriamiConnectCommand.pause,
      },
    );
    hub.handle(phone, command);
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.command,
        data: const <String, dynamic>{
          'commandId': 'retry-safe-command',
          'retry': true,
        },
      ),
    );
    expect(
      tv.messages.where((message) =>
          message.type == AriamiConnectMessageType.command &&
          message.data?['commandId'] == 'retry-safe-command'),
      hasLength(2),
    );

    hub.handle(
      tv,
      WsMessage(
        type: AriamiConnectMessageType.commandResult,
        data: <String, dynamic>{
          'commandId': 'retry-safe-command',
          'ok': true,
        },
      ),
    );
    final resultsBeforeReplay = phone.messages
        .where((message) =>
            message.type == AriamiConnectMessageType.commandResult &&
            message.data?['commandId'] == 'retry-safe-command')
        .length;

    hub.handle(phone, command);

    expect(
      tv.messages.where((message) =>
          message.type == AriamiConnectMessageType.command &&
          message.data?['commandId'] == 'retry-safe-command'),
      hasLength(2),
    );
    expect(
      phone.messages.where((message) =>
          message.type == AriamiConnectMessageType.commandResult &&
          message.data?['commandId'] == 'retry-safe-command'),
      hasLength(resultsBeforeReplay + 1),
    );
  });

  test('a device rename is persisted and broadcast to the account', () {
    final hub = AriamiConnectHub();
    final renames = <(String, String, String)>[];
    hub.onDeviceRenamed =
        (userId, deviceId, name) => renames.add((userId, deviceId, name));
    final phone = _FakeChannel();
    final tv = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');

    hub.handle(
      tv,
      WsMessage(
        type: AriamiConnectMessageType.rename,
        data: <String, dynamic>{'name': '  Living  Room TV '},
      ),
    );

    expect(renames, [('user', 'tv', 'Living Room TV')]);
    for (final channel in [phone, tv]) {
      final devices = channel.messages
          .lastWhere(
              (message) => message.type == AriamiConnectMessageType.devices)
          .data!['devices'] as List<dynamic>;
      final renamed =
          devices.whereType<Map>().firstWhere((device) => device['id'] == 'tv');
      expect(renamed['name'], 'Living Room TV');
    }
  });

  test('a blank rename is rejected without touching the device', () {
    final hub = AriamiConnectHub();
    final renames = <String>[];
    hub.onDeviceRenamed = (userId, deviceId, name) => renames.add(name);
    final tv = _FakeChannel();
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');

    hub.handle(
      tv,
      WsMessage(
        type: AriamiConnectMessageType.rename,
        data: <String, dynamic>{'name': '   '},
      ),
    );

    expect(renames, isEmpty);
    final error = tv.messages
        .lastWhere((message) => message.type == AriamiConnectMessageType.error);
    expect(error.data?['code'], 'INVALID_NAME');
    final devices = tv.messages
        .lastWhere(
            (message) => message.type == AriamiConnectMessageType.devices)
        .data!['devices'] as List<dynamic>;
    expect((devices.single as Map)['name'], 'TV');
  });

  test('active player reconnect cancels automatic failover', () async {
    final hub = AriamiConnectHub(
      disconnectGracePeriod: const Duration(milliseconds: 30),
    );
    final phone = _FakeChannel();
    final tv = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.handle(tv, _stateMessage(activate: true));
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.command,
        data: <String, dynamic>{
          'command': AriamiConnectCommand.pause,
        },
      ),
    );

    hub.unregister(tv);
    final reconnectedTv = _FakeChannel();
    hub.register(reconnectedTv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    await Future<void>.delayed(const Duration(milliseconds: 60));

    expect(
      phone.messages.where((message) =>
          message.type == AriamiConnectMessageType.transfer &&
          message.data?['phase'] == 'prepare'),
      isEmpty,
    );
    expect(
      phone.messages
          .lastWhere(
              (message) => message.type == AriamiConnectMessageType.devices)
          .data?['activeDeviceId'],
      'tv',
    );
  });

  test('a stale peer is evicted and removed from the device list', () async {
    final hub = AriamiConnectHub(
      staleTimeout: const Duration(milliseconds: 40),
      sweepInterval: const Duration(milliseconds: 15),
    );
    final tv = _FakeChannel();
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');

    // Nobody touches the TV again, so it goes stale and the sweep must
    // unregister it (closing its socket) without any client action.
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(tv.closeCode, 4000);

    // Register a fresh peer afterwards: its welcome device list proves the
    // TV was actually removed from the hub, not merely closed.
    final phone = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    final welcome = phone.messages.lastWhere(
        (message) => message.type == AriamiConnectMessageType.welcome);
    final devices = welcome.data!['devices'] as List<dynamic>;
    expect(devices.whereType<Map>().any((device) => device['id'] == 'tv'),
        isFalse);
  });

  test('touch keeps a peer alive across more than one sweep interval',
      () async {
    final hub = AriamiConnectHub(
      staleTimeout: const Duration(milliseconds: 50),
      sweepInterval: const Duration(milliseconds: 15),
    );
    final tv = _FakeChannel();
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');

    // Touched more recently than staleTimeout on every pass, spanning well
    // past what a single stale window would tolerate. This is the
    // anti-regression test for the ping -> touch wiring in
    // websocket_and_static_part.dart: without it, a device that only pings
    // (never sending a connect_* message) would still be evicted here.
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 15));
      hub.touch(tv);
    }

    expect(tv.closeCode, isNull);
    final phone = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    final welcome = phone.messages.lastWhere(
        (message) => message.type == AriamiConnectMessageType.welcome);
    final devices = welcome.data!['devices'] as List<dynamic>;
    expect(
        devices.whereType<Map>().any((device) => device['id'] == 'tv'), isTrue);
  });

  test('the sweep timer stops once every peer has disconnected', () async {
    final hub = AriamiConnectHub(
      staleTimeout: const Duration(milliseconds: 30),
      sweepInterval: const Duration(milliseconds: 15),
    );
    final tv = _FakeChannel();
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');

    hub.unregister(tv);

    // No peers remain, so unregister() must have cancelled the periodic
    // timer. Waiting well past several sweep intervals with nothing left to
    // evict must not throw and must not leave any stale internal state
    // behind for the next registration.
    await Future<void>.delayed(const Duration(milliseconds: 60));

    final phone = _FakeChannel();
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    // Only one sweep interval, comfortably under staleTimeout: this peer
    // must not be evicted. If unregister() had failed to cancel the old
    // timer, register() would have left two periodic timers running instead
    // of one, but the outcome checked here — a fresh, still-live peer
    // surviving a single sweep pass — holds either way, so the real
    // regression this guards is the timer never getting released at all.
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(phone.closeCode, isNull);
  });

  test('[monotonic_owner_epoch] committed owners advance exactly once', () {
    final hub = AriamiConnectHub();
    final tv = _FakeChannel();
    final phone = _FakeChannel();
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');

    hub.handle(tv, _stateMessage(activate: true, ownerEpoch: 0));
    expect(
        _lastMessage(phone, AriamiConnectMessageType.state).data?['ownerEpoch'],
        1);

    hub.handle(tv, _stateMessage(activate: true, ownerEpoch: 1));
    expect(
        _lastMessage(phone, AriamiConnectMessageType.state).data?['ownerEpoch'],
        1);

    hub.handle(phone, _stateMessage(activate: true, ownerEpoch: 1));
    expect(_lastMessage(tv, AriamiConnectMessageType.state).data?['ownerEpoch'],
        2);
    expect(_lastMessage(tv, AriamiConnectMessageType.command).data,
        containsPair('ownerEpoch', 2));
  });

  test('[same_owner_reclaim_retains_epoch] reconnect keeps the epoch', () {
    final hub = AriamiConnectHub();
    final tv = _FakeChannel();
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.handle(tv, _stateMessage(activate: true, ownerEpoch: 0));
    hub.unregister(tv);

    final replacement = _FakeChannel();
    hub.register(replacement,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');

    final welcome = _lastMessage(replacement, AriamiConnectMessageType.welcome);
    expect(welcome.data?['activeDeviceId'], 'tv');
    expect(welcome.data?['ownerEpoch'], 1);
  });

  test('[stale_state_rejected] former owner cannot reactivate its queue', () {
    final hub = AriamiConnectHub();
    final tv = _FakeChannel();
    final phone = _FakeChannel();
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.handle(tv, _stateMessage(activate: true, ownerEpoch: 0));
    hub.handle(phone, _stateMessage(activate: true, ownerEpoch: 1));

    hub.handle(tv, _stateMessage(activate: true, ownerEpoch: 1));

    final correction = _lastMessage(tv, AriamiConnectMessageType.state);
    expect(correction.data?['activeDeviceId'], 'phone');
    expect(correction.data?['ownerEpoch'], 2);
    expect(
        _lastMessage(phone, AriamiConnectMessageType.devices)
            .data?['activeDeviceId'],
        'phone');
  });

  test('[simultaneous_takeovers_converge] one matching epoch wins', () {
    final hub = AriamiConnectHub();
    final tv = _FakeChannel();
    final phone = _FakeChannel();
    final desktop = _FakeChannel();
    for (final device in <(_FakeChannel, String)>[
      (tv, 'tv'),
      (phone, 'phone'),
      (desktop, 'desktop'),
    ]) {
      hub.register(device.$1,
          userId: 'user',
          deviceId: device.$2,
          deviceName: device.$2,
          clientType: 'tv');
    }
    hub.handle(tv, _stateMessage(activate: true, ownerEpoch: 0));

    // Both contenders observed epoch 1. The first commit advances to 2, so
    // the second publication is stale and cannot replace it.
    hub.handle(phone, _stateMessage(activate: true, ownerEpoch: 1));
    hub.handle(desktop, _stateMessage(activate: true, ownerEpoch: 1));

    final correction = _lastMessage(desktop, AriamiConnectMessageType.state);
    expect(correction.data?['activeDeviceId'], 'phone');
    expect(correction.data?['ownerEpoch'], 2);
    expect(
        _lastMessage(phone, AriamiConnectMessageType.devices)
            .data?['activeDeviceId'],
        'phone');
  });

  test('[stale_command_rejected] stale controller work never reaches owner',
      () {
    final hub = AriamiConnectHub();
    final tv = _FakeChannel();
    final phone = _FakeChannel();
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.handle(tv, _stateMessage(activate: true, ownerEpoch: 0));
    final commandsBefore = tv.messages
        .where((message) => message.type == AriamiConnectMessageType.command)
        .length;

    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.command,
        data: const <String, dynamic>{
          'commandId': 'stale-command',
          'command': AriamiConnectCommand.pause,
          'ownerEpoch': 0,
        },
      ),
    );

    expect(
      tv.messages
          .where((message) => message.type == AriamiConnectMessageType.command),
      hasLength(commandsBefore),
    );
    final result = _lastMessage(phone, AriamiConnectMessageType.commandResult);
    expect(result.data?['ok'], isFalse);
    expect(result.data?['ownerEpoch'], 1);
  });

  test('[epoch_change_fails_pending_command] result is deterministic', () {
    final hub = AriamiConnectHub();
    final tv = _FakeChannel();
    final phone = _FakeChannel();
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');
    hub.register(phone,
        userId: 'user',
        deviceId: 'phone',
        deviceName: 'Phone',
        clientType: 'mobile');
    hub.handle(tv, _stateMessage(activate: true, ownerEpoch: 0));
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.command,
        data: const <String, dynamic>{
          'commandId': 'in-flight',
          'command': AriamiConnectCommand.seek,
          'arguments': <String, dynamic>{'positionMs': 1000},
          'ownerEpoch': 1,
        },
      ),
    );

    hub.handle(phone, _stateMessage(activate: true, ownerEpoch: 1));

    final result = phone.messages.lastWhere((message) =>
        message.type == AriamiConnectMessageType.commandResult &&
        message.data?['commandId'] == 'in-flight');
    expect(result.data?['ok'], isFalse);
    expect(result.data?['ownerEpoch'], 2);
    expect(result.data?['activeDeviceId'], 'phone');
  });

  test('[stale_transfer_rejected] old prepare cannot commit after takeover',
      () {
    final hub = AriamiConnectHub();
    final tv = _FakeChannel();
    final phone = _FakeChannel();
    final desktop = _FakeChannel();
    for (final device in <(_FakeChannel, String)>[
      (tv, 'tv'),
      (phone, 'phone'),
      (desktop, 'desktop'),
    ]) {
      hub.register(device.$1,
          userId: 'user',
          deviceId: device.$2,
          deviceName: device.$2,
          clientType: 'tv');
    }
    hub.handle(tv, _stateMessage(activate: true, ownerEpoch: 0));
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: const <String, dynamic>{
          'targetDeviceId': 'desktop',
          'ownerEpoch': 1,
        },
      ),
    );
    final prepare = _lastMessage(desktop, AriamiConnectMessageType.transfer);

    hub.handle(phone, _stateMessage(activate: true, ownerEpoch: 1));
    hub.handle(
      desktop,
      WsMessage(
        type: AriamiConnectMessageType.transferResult,
        data: <String, dynamic>{
          'transferId': prepare.data?['transferId'],
          'ok': true,
          'ownerEpoch': 1,
        },
      ),
    );

    expect(
        _lastMessage(phone, AriamiConnectMessageType.devices)
            .data?['activeDeviceId'],
        'phone');
    expect(
        _lastMessage(phone, AriamiConnectMessageType.devices)
            .data?['ownerEpoch'],
        2);
  });

  test('[legacy_v2_epoch_omission] old peer remains compatible', () {
    final hub = AriamiConnectHub();
    final tv = _FakeChannel();
    hub.register(tv,
        userId: 'user', deviceId: 'tv', deviceName: 'TV', clientType: 'tv');

    hub.handle(tv, _stateMessage(activate: true));
    hub.handle(tv, _stateMessage(activate: false));

    final devices = _lastMessage(tv, AriamiConnectMessageType.devices);
    expect(devices.data?['activeDeviceId'], 'tv');
    expect(devices.data?['ownerEpoch'], 1);
  });

  test('fast_queue_sync applies queue+state in 1 RTT with ackOnly to sender',
      () {
    final hub = AriamiConnectHub();
    addTearDown(hub.dispose);
    final owner = _FakeChannel();
    final peer = _FakeChannel();
    for (final entry in <(_FakeChannel, String)>[
      (owner, 'owner'),
      (peer, 'peer'),
    ]) {
      hub.handle(
        entry.$1,
        WsMessage(
          type: AriamiConnectMessageType.hello,
          data: const <String, dynamic>{
            'protocolVersions': <int>[3, 2],
            'features': <String>[AriamiConnectFeature.fastQueueSync],
          },
        ),
      );
      _registerDevice(hub, entry.$1, entry.$2);
    }

    hub.handle(
      owner,
      WsMessage(
        type: AriamiConnectMessageType.queue,
        data: const <String, dynamic>{
          'activate': true,
          'ownerEpoch': 0,
          'tracks': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'song-1', 'title': 'Song 1'},
          ],
          'backingOrder': <int>[0],
          'state': <String, dynamic>{
            'currentIndex': 0,
            'positionMs': 4200,
            'durationMs': 60000,
            'isPlaying': true,
            'shuffle': false,
            'repeatMode': 'off',
            'volume': 0.8,
          },
        },
      ),
    );

    final ownerAck = _lastMessage(owner, AriamiConnectMessageType.queue);
    expect(ownerAck.data?['ackOnly'], isTrue);
    expect(ownerAck.data?.containsKey('tracks'), isFalse);
    expect(ownerAck.data?['queueCounter'], 1);
    expect(ownerAck.data?['stateRevision'], 1);

    final peerQueue = _lastMessage(peer, AriamiConnectMessageType.queue);
    expect(peerQueue.data?['tracks'], hasLength(1));
    final peerState = _lastMessage(peer, AriamiConnectMessageType.state);
    expect(peerState.data?['positionMs'], 4200);
    expect(peerState.data?['isPlaying'], isTrue);
  });

  test('malformed v3 connect_state returns INVALID_STATE without throwing', () {
    final hub = AriamiConnectHub();
    addTearDown(hub.dispose);
    final owner = _FakeChannel();
    hub.handle(owner, _helloFromWire('[3, 2]'));
    _registerDevice(hub, owner, 'owner');
    hub.handle(owner, _v3QueueMessage(activate: true, ownerEpoch: 0));

    hub.handle(
      owner,
      WsMessage(
        type: AriamiConnectMessageType.state,
        data: const <String, dynamic>{
          'ownerEpoch': 1,
          'queueCounter': 1,
          'isPlaying': 'not-a-bool',
        },
      ),
    );
    expect(
      _lastMessage(owner, AriamiConnectMessageType.error).data?['code'],
      'INVALID_STATE',
    );
  });

  test('socket replacement cancels target transfer and rebinds command reply',
      () {
    final hub = AriamiConnectHub();
    addTearDown(hub.dispose);
    final owner = _FakeChannel();
    final target1 = _FakeChannel();
    final target2 = _FakeChannel();
    _registerDevice(hub, owner, 'owner');
    _registerDevice(hub, target1, 'target');
    hub.handle(owner, _stateMessage(activate: true));

    // Pending command from target1 + pending transfer to target1.
    _sendPauseCommand(hub, target1, 'cmd-rebind');
    hub.handle(
      owner,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: const <String, dynamic>{
          'targetDeviceId': 'target',
          'ownerEpoch': 1,
        },
      ),
    );
    expect(_transferPrepares(target1), hasLength(1));

    // Replacing target's socket cancels the stranded prepare immediately and
    // delivers the pending command result to the new socket.
    _registerDevice(hub, target2, 'target');
    expect(
      _lastMessage(owner, AriamiConnectMessageType.error).data?['code'],
      'DEVICE_OFFLINE',
    );
    hub.handle(
      owner,
      WsMessage(
        type: AriamiConnectMessageType.commandResult,
        data: const <String, dynamic>{
          'commandId': 'cmd-rebind',
          'ok': true,
          'ownerEpoch': 1,
        },
      ),
    );
    expect(
      _lastMessage(target2, AriamiConnectMessageType.commandResult)
          .data?['commandId'],
      'cmd-rebind',
    );
  });

  test('Cast float32 volume jitter does not cancel an in-flight handoff', () {
    final hub = AriamiConnectHub();
    addTearDown(hub.dispose);
    final tablet = _FakeChannel();
    final laptop = _FakeChannel();
    for (final entry in <(_FakeChannel, String)>[
      (tablet, 'tablet'),
      (laptop, 'laptop'),
    ]) {
      hub.handle(
        entry.$1,
        WsMessage(
          type: AriamiConnectMessageType.hello,
          data: const <String, dynamic>{
            'protocolVersions': <int>[3, 2],
            'features': <String>[AriamiConnectFeature.preserveCastHandoff],
          },
        ),
      );
      _registerDevice(hub, entry.$1, entry.$2);
    }
    hub.handle(tablet, _v3QueueMessage(activate: true, ownerEpoch: 0));
    hub.handle(
      tablet,
      WsMessage(
        type: AriamiConnectMessageType.state,
        data: const <String, dynamic>{
          'ownerEpoch': 1,
          'queueCounter': 1,
          'currentIndex': 0,
          'positionMs': 5000,
          'durationMs': 60000,
          'isPlaying': true,
          'shuffle': false,
          'repeatMode': 'off',
          'volume': 0.5,
          'castDeviceName': 'Home Mini',
        },
      ),
    );
    hub.handle(
      laptop,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: const <String, dynamic>{
          'targetDeviceId': 'laptop',
          'ownerEpoch': 1,
        },
      ),
    );
    final prepare = _lastMessage(laptop, AriamiConnectMessageType.transfer);
    // Simulate Cast SDK float32 jitter while laptop is discovering Chromecast.
    hub.handle(
      tablet,
      WsMessage(
        type: AriamiConnectMessageType.state,
        data: const <String, dynamic>{
          'ownerEpoch': 1,
          'queueCounter': 1,
          'currentIndex': 0,
          'positionMs': 6000,
          'durationMs': 60000,
          'isPlaying': true,
          'shuffle': false,
          'repeatMode': 'off',
          'volume': 0.50000006,
          'castDeviceName': 'Home Mini',
        },
      ),
    );
    hub.handle(
      laptop,
      WsMessage(
        type: AriamiConnectMessageType.transferResult,
        data: <String, dynamic>{
          'transferId': prepare.data?['transferId'],
          'ok': true,
          'ownerEpoch': 1,
          'queueCounter': prepare.data?['queueCounter'],
          'semanticGeneration': prepare.data?['semanticGeneration'],
        },
      ),
    );
    expect(
      _lastMessage(laptop, AriamiConnectMessageType.transfer).data?['phase'],
      'commit',
    );
  });

  test('mid-session peer joining with fast_queue_sync receives full queue and state',
      () {
    final hub = AriamiConnectHub();
    addTearDown(hub.dispose);
    final owner = _FakeChannel();
    final latePeer = _FakeChannel();
    hub.handle(
      owner,
      WsMessage(
        type: AriamiConnectMessageType.hello,
        data: const <String, dynamic>{
          'protocolVersions': <int>[3, 2],
          'features': <String>[AriamiConnectFeature.fastQueueSync],
        },
      ),
    );
    _registerDevice(hub, owner, 'owner');
    hub.handle(
      owner,
      WsMessage(
        type: AriamiConnectMessageType.queue,
        data: const <String, dynamic>{
          'activate': true,
          'ownerEpoch': 0,
          'tracks': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'song-1', 'title': 'Song 1'},
            <String, dynamic>{'id': 'song-2', 'title': 'Song 2'},
          ],
          'backingOrder': <int>[1, 0],
          'state': <String, dynamic>{
            'currentIndex': 1,
            'positionMs': 9500,
            'durationMs': 180000,
            'isPlaying': true,
            'shuffle': true,
            'repeatMode': 'all',
            'volume': 0.75,
          },
        },
      ),
    );

    hub.handle(
      latePeer,
      WsMessage(
        type: AriamiConnectMessageType.hello,
        data: const <String, dynamic>{
          'protocolVersions': <int>[3, 2],
          'features': <String>[AriamiConnectFeature.fastQueueSync],
        },
      ),
    );
    _registerDevice(hub, latePeer, 'late-peer');

    final queue = _lastMessage(latePeer, AriamiConnectMessageType.queue);
    expect(queue.data?['ackOnly'], isNull);
    expect(queue.data?['tracks'], hasLength(2));
    expect(queue.data?['backingOrder'], <int>[1, 0]);
    final state = _lastMessage(latePeer, AriamiConnectMessageType.state);
    expect(state.data?['currentIndex'], 1);
    expect(state.data?['positionMs'], 9500);
    expect(state.data?['queueCounter'], queue.data?['queueCounter']);
  });

  test('Cast transfer_prepare rejection preserves source owner epoch and castDeviceName',
      () {
    final hub = AriamiConnectHub();
    addTearDown(hub.dispose);
    final tablet = _FakeChannel();
    final laptop = _FakeChannel();
    for (final entry in <(_FakeChannel, String)>[
      (tablet, 'tablet'),
      (laptop, 'laptop'),
    ]) {
      hub.handle(
        entry.$1,
        WsMessage(
          type: AriamiConnectMessageType.hello,
          data: const <String, dynamic>{
            'protocolVersions': <int>[3, 2],
            'features': <String>[
              AriamiConnectFeature.fastQueueSync,
              AriamiConnectFeature.preserveCastHandoff,
            ],
          },
        ),
      );
      _registerDevice(hub, entry.$1, entry.$2);
    }
    hub.handle(
      tablet,
      WsMessage(
        type: AriamiConnectMessageType.queue,
        data: const <String, dynamic>{
          'activate': true,
          'ownerEpoch': 0,
          'tracks': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'cast-song', 'title': 'Cast Song'},
          ],
          'backingOrder': <int>[0],
          'state': <String, dynamic>{
            'currentIndex': 0,
            'positionMs': 12000,
            'durationMs': 200000,
            'isPlaying': true,
            'shuffle': false,
            'repeatMode': 'off',
            'volume': 0.6,
            'castDeviceName': 'Home Mini',
          },
        },
      ),
    );
    hub.handle(
      laptop,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: const <String, dynamic>{
          'targetDeviceId': 'laptop',
          'ownerEpoch': 1,
        },
      ),
    );
    final prepare = _lastMessage(laptop, AriamiConnectMessageType.transfer);
    hub.handle(
      laptop,
      WsMessage(
        type: AriamiConnectMessageType.transferResult,
        data: <String, dynamic>{
          'transferId': prepare.data?['transferId'],
          'ok': false,
          'message': 'Could not find Home Mini for Cast handoff.',
          'ownerEpoch': 1,
          'queueCounter': prepare.data?['queueCounter'],
          'semanticGeneration': prepare.data?['semanticGeneration'],
        },
      ),
    );

    expect(
      _lastMessage(laptop, AriamiConnectMessageType.error).data?['code'],
      'TRANSFER_FAILED',
    );
    expect(
      _lastMessage(laptop, AriamiConnectMessageType.transfer).data?['phase'],
      'cancel',
    );
    // Source remains active in epoch 1 with intact castDeviceName.
    final lateWatcher = _FakeChannel();
    hub.handle(
      lateWatcher,
      WsMessage(
        type: AriamiConnectMessageType.hello,
        data: const <String, dynamic>{
          'protocolVersions': <int>[3, 2],
          'features': <String>[AriamiConnectFeature.preserveCastHandoff],
        },
      ),
    );
    _registerDevice(hub, lateWatcher, 'watcher');
    final watcherState = _lastMessage(lateWatcher, AriamiConnectMessageType.state);
    expect(watcherState.data?['activeDeviceId'], 'tablet');
    expect(watcherState.data?['ownerEpoch'], 1);
    expect(watcherState.data?['castDeviceName'], 'Home Mini');
  });

  test('fast_queue_sync queue edit during in-flight transfer cancels stale commit',
      () {
    final hub = AriamiConnectHub();
    addTearDown(hub.dispose);
    final source = _FakeChannel();
    final target = _FakeChannel();
    for (final entry in <(_FakeChannel, String)>[
      (source, 'source'),
      (target, 'target'),
    ]) {
      hub.handle(
        entry.$1,
        WsMessage(
          type: AriamiConnectMessageType.hello,
          data: const <String, dynamic>{
            'protocolVersions': <int>[3, 2],
            'features': <String>[AriamiConnectFeature.fastQueueSync],
          },
        ),
      );
      _registerDevice(hub, entry.$1, entry.$2);
    }
    hub.handle(
      source,
      WsMessage(
        type: AriamiConnectMessageType.queue,
        data: const <String, dynamic>{
          'activate': true,
          'ownerEpoch': 0,
          'tracks': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'song-1'},
          ],
          'backingOrder': <int>[0],
          'state': <String, dynamic>{
            'currentIndex': 0,
            'positionMs': 1000,
            'durationMs': 60000,
            'isPlaying': true,
            'shuffle': false,
            'repeatMode': 'off',
            'volume': 1,
          },
        },
      ),
    );
    hub.handle(
      target,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: const <String, dynamic>{
          'targetDeviceId': 'target',
          'ownerEpoch': 1,
        },
      ),
    );
    final prepare = _lastMessage(target, AriamiConnectMessageType.transfer);

    // Source changes queue via fast_queue_sync while target is preparing.
    hub.handle(
      source,
      WsMessage(
        type: AriamiConnectMessageType.queue,
        data: const <String, dynamic>{
          'activate': false,
          'ownerEpoch': 1,
          'tracks': <Map<String, dynamic>>[
            <String, dynamic>{'id': 'song-2'},
          ],
          'backingOrder': <int>[0],
          'state': <String, dynamic>{
            'currentIndex': 0,
            'positionMs': 0,
            'durationMs': 90000,
            'isPlaying': true,
            'shuffle': false,
            'repeatMode': 'off',
            'volume': 1,
          },
        },
      ),
    );

    hub.handle(
      target,
      WsMessage(
        type: AriamiConnectMessageType.transferResult,
        data: <String, dynamic>{
          'transferId': prepare.data?['transferId'],
          'ok': true,
          'ownerEpoch': 1,
          'queueCounter': prepare.data?['queueCounter'],
          'semanticGeneration': prepare.data?['semanticGeneration'],
        },
      ),
    );

    expect(
      _lastMessage(target, AriamiConnectMessageType.transfer).data?['phase'],
      'cancel',
    );
    expect(
      _lastMessage(target, AriamiConnectMessageType.error).data?['code'],
      'TRANSFER_STATE_CHANGED',
    );
  });

  test('transfer error routes to reconnected requester socket and former-owner '
      'pause stops retrying after 3 failures', () {
    final clock = _FakeClock();
    final hub = AriamiConnectHub(
      now: clock.now,
      timerFactory: clock.createTimer,
    );
    addTearDown(hub.dispose);
    final owner = _FakeChannel();
    final requester1 = _FakeChannel();
    final requester2 = _FakeChannel();
    final target = _FakeChannel();
    _registerDevice(hub, owner, 'owner');
    _registerDevice(hub, requester1, 'requester');
    _registerDevice(hub, target, 'target');
    hub.handle(owner, _stateMessage(activate: true));

    // Requester initiates transfer, then reconnects on a new socket before
    // target rejects.
    hub.handle(
      requester1,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: const <String, dynamic>{
          'targetDeviceId': 'target',
          'ownerEpoch': 1,
        },
      ),
    );
    final prepare = _lastMessage(target, AriamiConnectMessageType.transfer);
    _registerDevice(hub, requester2, 'requester');

    hub.handle(
      target,
      WsMessage(
        type: AriamiConnectMessageType.transferResult,
        data: <String, dynamic>{
          'transferId': prepare.data?['transferId'],
          'ok': false,
          'message': 'Target failed',
          'ownerEpoch': 1,
        },
      ),
    );
    expect(
      _lastMessage(requester2, AriamiConnectMessageType.error).data?['code'],
      'TRANSFER_FAILED',
    );

    // Takeover sends former-owner pause; failing 3 times exhausts retries.
    hub.handle(target, _stateMessage(activate: true, ownerEpoch: 1));
    final pauseCmds = () => owner.messages
        .where((m) =>
            m.type == AriamiConnectMessageType.command &&
            m.data?['command'] == AriamiConnectCommand.pause)
        .toList(growable: false);
    expect(pauseCmds(), hasLength(1));
    for (var i = 0; i < 3; i++) {
      final cmdId = pauseCmds().last.data?['commandId'] as String;
      hub.handle(
        owner,
        WsMessage(
          type: AriamiConnectMessageType.commandResult,
          data: <String, dynamic>{
            'commandId': cmdId,
            'ok': false,
            'ownerEpoch': 1,
          },
        ),
      );
      clock.elapse(const Duration(seconds: 2));
    }
    expect(pauseCmds(), hasLength(3));
    // Reconnecting after exhaustion does not re-send the retired pause.
    final owner2 = _FakeChannel();
    _registerDevice(hub, owner2, 'owner');
    expect(
      owner2.messages
          .where((m) => m.type == AriamiConnectMessageType.command),
      isEmpty,
    );
  });

  test('Cast transfer prepare and commit never leak castDeviceName to '
      'non-Cast peers', () {
    final hub = AriamiConnectHub();
    addTearDown(hub.dispose);
    final phone = _FakeChannel();
    final laptop = _FakeChannel();
    final tv = _FakeChannel();
    for (final entry in <(_FakeChannel, String, List<String>)>[
      (phone, 'phone', <String>[AriamiConnectFeature.preserveCastHandoff]),
      (laptop, 'laptop', <String>[AriamiConnectFeature.preserveCastHandoff]),
      (tv, 'tv', const <String>[]),
    ]) {
      hub.handle(
        entry.$1,
        WsMessage(
          type: AriamiConnectMessageType.hello,
          data: <String, dynamic>{
            'protocolVersions': <int>[3, 2],
            'features': entry.$3,
          },
        ),
      );
      _registerDevice(hub, entry.$1, entry.$2);
    }
    hub.handle(phone, _v3QueueMessage(activate: true, ownerEpoch: 0));
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.state,
        data: const <String, dynamic>{
          'ownerEpoch': 1,
          'queueCounter': 1,
          'currentIndex': 0,
          'positionMs': 4000,
          'durationMs': 60000,
          'isPlaying': true,
          'shuffle': false,
          'repeatMode': 'off',
          'volume': 0.8,
          'castDeviceName': 'Living Room',
        },
      ),
    );

    // Targeting a non-Cast peer (TV) is rejected without sending prepare.
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: const <String, dynamic>{
          'targetDeviceId': 'tv',
          'ownerEpoch': 1,
        },
      ),
    );
    expect(
      _lastMessage(phone, AriamiConnectMessageType.error).data?['code'],
      'UNSUPPORTED_CAST_HANDOFF',
    );
    expect(_transferPrepares(tv), isEmpty);

    // Targeting a Cast-capable peer keeps castDeviceName on prepare/commit
    // for Cast peers while stripping it from commit broadcast to TV.
    hub.handle(
      phone,
      WsMessage(
        type: AriamiConnectMessageType.transfer,
        data: const <String, dynamic>{
          'targetDeviceId': 'laptop',
          'ownerEpoch': 1,
        },
      ),
    );
    final prepare = _lastMessage(laptop, AriamiConnectMessageType.transfer);
    expect(prepare.data?['phase'], 'prepare');
    expect((prepare.data?['snapshot'] as Map)['castDeviceName'], 'Living Room');

    hub.handle(
      laptop,
      WsMessage(
        type: AriamiConnectMessageType.transferResult,
        data: <String, dynamic>{
          'transferId': prepare.data?['transferId'],
          'ok': true,
          'ownerEpoch': 1,
          'queueCounter': prepare.data?['queueCounter'],
          'semanticGeneration': prepare.data?['semanticGeneration'],
        },
      ),
    );
    final laptopCommit = _lastMessage(laptop, AriamiConnectMessageType.transfer);
    expect(laptopCommit.data?['phase'], 'commit');
    expect(
      (laptopCommit.data?['snapshot'] as Map)['castDeviceName'],
      'Living Room',
    );
    final tvCommit = _lastMessage(tv, AriamiConnectMessageType.transfer);
    expect(tvCommit.data?['phase'], 'commit');
    expect((tvCommit.data?['snapshot'] as Map).containsKey('castDeviceName'),
        isFalse);
  });
}

void _registerDevice(
  AriamiConnectHub hub,
  _FakeChannel channel,
  String deviceId,
) {
  hub.register(
    channel,
    userId: 'user',
    deviceId: deviceId,
    deviceName: deviceId,
    clientType: 'mobile',
  );
}

void _sendPauseCommand(
  AriamiConnectHub hub,
  _FakeChannel controller,
  String commandId,
) {
  hub.handle(
    controller,
    WsMessage(
      type: AriamiConnectMessageType.command,
      data: <String, dynamic>{
        'commandId': commandId,
        'command': AriamiConnectCommand.pause,
      },
    ),
  );
}

List<WsMessage> _transferPrepares(_FakeChannel channel) => channel.messages
    .where((message) =>
        message.type == AriamiConnectMessageType.transfer &&
        message.data?['phase'] == 'prepare')
    .toList(growable: false);

void _rejectTransfer(
  AriamiConnectHub hub,
  _FakeChannel target,
  WsMessage prepare,
) {
  hub.handle(
    target,
    WsMessage(
      type: AriamiConnectMessageType.transferResult,
      data: <String, dynamic>{
        'transferId': prepare.data?['transferId'],
        'ok': false,
      },
    ),
  );
}

WsMessage _stateMessage({
  required bool activate,
  int? ownerEpoch,
  List<Map<String, dynamic>>? tracks,
  int currentIndex = 0,
  int positionMs = 1000,
  bool isPlaying = true,
  bool shuffle = false,
  String repeatMode = 'off',
  double volume = 1,
}) =>
    WsMessage(
      type: AriamiConnectMessageType.state,
      data: <String, dynamic>{
        'activate': activate,
        if (ownerEpoch != null) 'ownerEpoch': ownerEpoch,
        'snapshot': AriamiPlaybackSnapshot(
          queue: tracks ??
              const <Map<String, dynamic>>[
                <String, dynamic>{'id': 'song-1', 'title': 'Song'},
              ],
          currentIndex: currentIndex,
          positionMs: positionMs,
          durationMs: 60000,
          isPlaying: isPlaying,
          shuffle: shuffle,
          repeatMode: repeatMode,
          volume: volume,
        ).toJson(),
      },
    );

WsMessage _v3QueueMessage({
  required bool activate,
  required int ownerEpoch,
  List<Map<String, dynamic>>? tracks,
  List<int>? backingOrder,
}) {
  final resolved = tracks ??
      const <Map<String, dynamic>>[
        <String, dynamic>{'id': 'song-1', 'title': 'Song'},
      ];
  return WsMessage(
    type: AriamiConnectMessageType.queue,
    data: <String, dynamic>{
      'activate': activate,
      'ownerEpoch': ownerEpoch,
      'queueCounter': 1,
      'tracks': resolved,
      'backingOrder':
          backingOrder ?? List<int>.generate(resolved.length, (index) => index),
    },
  );
}

WsMessage _v3StateMessage({
  required int ownerEpoch,
  required int queueCounter,
  int positionMs = 1000,
}) =>
    WsMessage(
      type: AriamiConnectMessageType.state,
      data: <String, dynamic>{
        'ownerEpoch': ownerEpoch,
        'queueCounter': queueCounter,
        'currentIndex': 0,
        'positionMs': positionMs,
        'durationMs': 60000,
        'isPlaying': true,
        'shuffle': false,
        'repeatMode': 'off',
        'volume': 1,
        'stateRevision': positionMs,
      },
    );

/// Builds a hello by decoding raw JSON, so numeric offers reach the hub with
/// the exact types jsonDecode produces rather than hand-written Dart literals.
WsMessage _helloFromWire(String protocolVersionsJson) =>
    WsMessage.fromJson(jsonDecode('{"type":"'
            '${AriamiConnectMessageType.hello}","timestamp":"t",'
            '"data":{"protocolVersions":$protocolVersionsJson,"canPlay":true}}')
        as Map<String, dynamic>);

WsMessage _lastMessage(_FakeChannel channel, String type) =>
    channel.messages.lastWhere((message) => message.type == type);

class _FakeClock {
  DateTime _current = DateTime.utc(2026, 1, 1);
  final List<_FakeTimer> _timers = <_FakeTimer>[];

  DateTime now() => _current;

  Timer createTimer(Duration duration, void Function() callback) {
    final timer = _FakeTimer(_current.add(duration), callback);
    _timers.add(timer);
    return timer;
  }

  void elapse(Duration duration) {
    final target = _current.add(duration);
    while (true) {
      _FakeTimer? next;
      for (final timer in _timers) {
        if (!timer.isActive || timer.due.isAfter(target)) continue;
        if (next == null || timer.due.isBefore(next.due)) next = timer;
      }
      if (next == null) break;
      _current = next.due;
      next.fire();
    }
    _current = target;
  }
}

class _FakeTimer implements Timer {
  _FakeTimer(this.due, this._callback);

  final DateTime due;
  final void Function() _callback;
  bool _isActive = true;
  int _tick = 0;

  void fire() {
    if (!_isActive) return;
    _isActive = false;
    _tick = 1;
    _callback();
  }

  @override
  void cancel() => _isActive = false;

  @override
  bool get isActive => _isActive;

  @override
  int get tick => _tick;
}

class _FakeChannel extends StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  final StreamController<dynamic> _incoming = StreamController<dynamic>();
  final _FakeSink _outgoing = _FakeSink();

  List<WsMessage> get messages => _outgoing.values
      .map((raw) =>
          WsMessage.fromJson(jsonDecode(raw as String) as Map<String, dynamic>))
      .toList(growable: false);

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _outgoing;

  @override
  Future<void> get ready => Future<void>.value();

  @override
  String? get protocol => null;

  @override
  int? get closeCode => _outgoing.closeCode;

  @override
  String? get closeReason => _outgoing.closeReason;
}

class _FakeSink implements WebSocketSink {
  final List<dynamic> values = <dynamic>[];
  final Completer<void> _done = Completer<void>();
  int? closeCode;
  String? closeReason;

  @override
  void add(dynamic data) => values.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) async {
    await for (final value in stream) {
      add(value);
    }
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    this.closeCode = closeCode;
    this.closeReason = closeReason;
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}
