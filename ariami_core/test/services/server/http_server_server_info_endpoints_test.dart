import 'dart:convert';
import 'dart:io';

import 'package:ariami_core/ariami_core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Regression: CLI/Desktop must pass [tailscaleIp] and [lanIp] into [AriamiHttpServer.start]
/// so `/api/server-info` exposes both for mobile LAN preference.
void main() {
  group('HTTP server /api/server-info endpoint fields', () {
    late AriamiHttpServer server;
    late Directory testDir;

    setUp(() async {
      server = AriamiHttpServer();
      await server.stop();
      // The server is a singleton: without this, a discovery callback
      // registered by an earlier test re-probes on the next start() and
      // overwrites this test's endpoints with stale values.
      server.clearEndpointDiscoveryCallback();
      server.setPublicOrigin(null);
      server.libraryManager.clear();

      testDir = await Directory.systemTemp.createTemp('ariami_server_info_ep_');
      await server.initializeAuth(
        usersFilePath: p.join(testDir.path, 'users.json'),
        sessionsFilePath: p.join(testDir.path, 'sessions.json'),
        forceReinitialize: true,
      );
    });

    tearDown(() async {
      await server.stop();
      server.libraryManager.clear();
      if (await testDir.exists()) {
        await testDir.delete(recursive: true);
      }
    });

    test('getServerInfo is safe before auth initialization', () async {
      final info = server.getServerInfo();

      expect(info['hasUsers'], isFalse);
      expect(info['registeredUsers'], 0);
    });

    test('includes lanServer and tailscaleServer when both are set', () async {
      const tsIp = '100.64.10.20';
      const lan = '192.168.1.50';

      await server.start(
        advertisedIp: tsIp,
        tailscaleIp: tsIp,
        lanIp: lan,
        bindAddress: '127.0.0.1',
        port: 0,
      );
      final port = server.getServerInfo()['port'] as int;

      final (status, body) = await _httpGet(
        Uri.parse('http://127.0.0.1:$port/api/server-info'),
      );
      expect(status, 200);

      final json = jsonDecode(body) as Map<String, dynamic>;
      expect(json['server'], tsIp);
      expect(json['tailscaleServer'], tsIp);
      expect(json['lanServer'], lan);
      expect(json['port'], port);
      expect(json['hasUsers'], isFalse);
      expect(json['registeredUsers'], 0);
    });

    test('advertises supportsListeningSourceReset as true', () async {
      expect(server.getServerInfo()['supportsListeningSourceReset'], isTrue);

      const lan = '10.0.0.2';
      await server.start(
        advertisedIp: lan,
        tailscaleIp: null,
        lanIp: lan,
        bindAddress: '127.0.0.1',
        port: 0,
      );
      final port = server.getServerInfo()['port'] as int;

      final (status, body) = await _httpGet(
        Uri.parse('http://127.0.0.1:$port/api/server-info'),
      );
      expect(status, 200);

      final json = jsonDecode(body) as Map<String, dynamic>;
      expect(json['supportsListeningSourceReset'], isTrue);
    });

    test('advertises only a validated HTTPS public origin', () async {
      server.setPublicOrigin(' HTTPS://Review.Ariami.XYZ/ ');

      expect(
        server.getServerInfo()['publicOrigin'],
        'https://review.ariami.xyz',
      );
      expect(
        () => server.setPublicOrigin('http://review.ariami.xyz'),
        throwsArgumentError,
      );
      expect(
        () => server.setPublicOrigin(
          'https://review.ariami.xyz/api?redirect=evil',
        ),
        throwsArgumentError,
      );
    });

    test('LAN-only start exposes lanServer and null tailscaleServer', () async {
      const lan = '10.0.0.2';

      await server.start(
        advertisedIp: lan,
        tailscaleIp: null,
        lanIp: lan,
        bindAddress: '127.0.0.1',
        port: 0,
      );
      final port = server.getServerInfo()['port'] as int;

      final (status, body) = await _httpGet(
        Uri.parse('http://127.0.0.1:$port/api/server-info'),
      );
      expect(status, 200);

      final json = jsonDecode(body) as Map<String, dynamic>;
      expect(json['server'], lan);
      expect(json['lanServer'], lan);
      expect(json['tailscaleServer'], isNull);
    });

    test('updateAdvertisedEndpoints updates /api/server-info', () async {
      const lan = '192.168.1.50';
      const tsIp = '100.64.10.20';

      await server.start(
        advertisedIp: lan,
        tailscaleIp: null,
        lanIp: lan,
        bindAddress: '127.0.0.1',
        port: 0,
      );
      final port = server.getServerInfo()['port'] as int;

      final changed = server.updateAdvertisedEndpoints(
        tailscaleIp: tsIp,
        lanIp: lan,
      );
      expect(changed, isTrue);

      final (status, body) = await _httpGet(
        Uri.parse('http://127.0.0.1:$port/api/server-info'),
      );
      expect(status, 200);

      final json = jsonDecode(body) as Map<String, dynamic>;
      expect(json['server'], tsIp);
      expect(json['tailscaleServer'], tsIp);
      expect(json['lanServer'], lan);
    });

    test('an explicit primary endpoint survives a Tailscale refresh', () async {
      const hostname = 'docker-media-vm.infra.example.com';
      const lan = '192.168.1.50';
      const tsIp = '100.64.10.20';

      await server.start(
        advertisedIp: hostname,
        tailscaleIp: null,
        lanIp: hostname,
        bindAddress: '127.0.0.1',
        port: 0,
      );

      server.updateAdvertisedEndpoints(
        advertisedIp: hostname,
        tailscaleIp: tsIp,
        lanIp: lan,
      );

      final info = server.getServerInfo();
      expect(info['server'], hostname);
      expect(info['tailscaleServer'], tsIp);
      expect(info['lanServer'], lan);
    });

    test('updateAdvertisedEndpoints emits onEndpointsChanged', () async {
      const lan = '10.0.0.2';

      await server.start(
        advertisedIp: lan,
        tailscaleIp: null,
        lanIp: lan,
        bindAddress: '127.0.0.1',
        port: 0,
      );

      final events = <Map<String, dynamic>>[];
      final subscription = server.onEndpointsChanged.listen(events.add);

      server.updateAdvertisedEndpoints(
        tailscaleIp: '100.64.10.20',
        lanIp: lan,
      );

      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      expect(events.first['tailscaleServer'], '100.64.10.20');

      await subscription.cancel();
    });

    test('endpoint discovery callback updates stored endpoints', () async {
      const lan = '192.168.1.50';
      var tailscaleIp = '100.64.10.20';

      server.setEndpointDiscoveryCallback(() async {
        return NetworkEndpoints(
          tailscaleIp: tailscaleIp,
          lanIp: lan,
        );
      });

      // start() fires an immediate unawaited discovery probe; let it land
      // before changing values, or its stale result overwrites the update.
      final initialProbe = server.onEndpointsChanged.first;
      await server.start(
        advertisedIp: lan,
        tailscaleIp: null,
        lanIp: lan,
        bindAddress: '127.0.0.1',
        port: 0,
      );
      await initialProbe;

      tailscaleIp = '100.64.10.99';
      server.updateAdvertisedEndpoints(
        tailscaleIp: tailscaleIp,
        lanIp: lan,
      );

      final info = server.getServerInfo();
      expect(info['tailscaleServer'], '100.64.10.99');
      expect(info['server'], '100.64.10.99');
    });

    test('server-info refresh endpoint runs endpoint discovery immediately',
        () async {
      const initialLan = '192.168.1.50';
      var lan = initialLan;

      server.setEndpointDiscoveryCallback(() async {
        return NetworkEndpoints(lanIp: lan);
      });

      await server.start(
        advertisedIp: initialLan,
        tailscaleIp: null,
        lanIp: initialLan,
        bindAddress: '127.0.0.1',
        port: 0,
      );
      final port = server.getServerInfo()['port'] as int;
      final sessionToken = await _registerAndLogin(port);

      lan = '192.168.1.88';
      final (status, body) = await _httpPost(
        Uri.parse('http://127.0.0.1:$port/api/server-info/refresh'),
        headers: <String, String>{
          'Authorization': 'Bearer $sessionToken',
        },
      );
      expect(status, 200);

      final json = jsonDecode(body) as Map<String, dynamic>;
      expect(json['server'], lan);
      expect(json['lanServer'], lan);
      expect(json['tailscaleServer'], isNull);
    });

    test('server-info refresh honors the callback primary endpoint', () async {
      const hostname = 'docker-media-vm.infra.example.com';

      server.setEndpointDiscoveryCallback(() async {
        return const NetworkEndpoints(
          advertisedIp: hostname,
          tailscaleIp: '100.64.10.20',
          lanIp: hostname,
        );
      });

      await server.start(
        advertisedIp: hostname,
        tailscaleIp: null,
        lanIp: hostname,
        bindAddress: '127.0.0.1',
        port: 0,
      );

      final info = await server.refreshAdvertisedEndpoints();
      expect(info['server'], hostname);
      expect(info['tailscaleServer'], '100.64.10.20');
      expect(info['lanServer'], hostname);
    });

    test('exposes isContainerized and resets it on stop', () async {
      expect(server.getServerInfo()['isContainerized'], isFalse);

      server.setContainerized(true);
      await server.start(
        advertisedIp: '10.0.0.2',
        tailscaleIp: null,
        lanIp: '10.0.0.2',
        bindAddress: '127.0.0.1',
        port: 0,
      );
      final port = server.getServerInfo()['port'] as int;

      final (status, body) = await _httpGet(
        Uri.parse('http://127.0.0.1:$port/api/server-info'),
      );
      expect(status, 200);
      expect(
        (jsonDecode(body) as Map<String, dynamic>)['isContainerized'],
        isTrue,
      );

      await server.stop();
      expect(server.getServerInfo()['isContainerized'], isFalse);
    });
  });
}

Future<(int status, String body)> _httpGet(Uri url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(url);
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    return (response.statusCode, body);
  } finally {
    client.close(force: true);
  }
}

Future<String> _registerAndLogin(int port) async {
  final registerUrl = Uri.parse('http://127.0.0.1:$port/api/auth/register');
  final (registerStatus, _) = await _httpPost(
    registerUrl,
    jsonBody: <String, dynamic>{
      'username': 'server-info-owner',
      'password': 'server-info-pass',
    },
  );
  expect(registerStatus, 200);

  final loginUrl = Uri.parse('http://127.0.0.1:$port/api/auth/login');
  final (loginStatus, loginBody) = await _httpPost(
    loginUrl,
    jsonBody: <String, dynamic>{
      'username': 'server-info-owner',
      'password': 'server-info-pass',
      'deviceId': 'server-info-device',
      'deviceName': 'Server Info Device',
    },
  );
  expect(loginStatus, 200);

  final json = jsonDecode(loginBody) as Map<String, dynamic>;
  return json['sessionToken'] as String;
}

Future<(int status, String body)> _httpPost(
  Uri url, {
  Map<String, String>? headers,
  Map<String, dynamic>? jsonBody,
}) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(url);
    request.headers.contentType = ContentType.json;
    headers?.forEach(request.headers.set);
    if (jsonBody != null) {
      request.write(jsonEncode(jsonBody));
    }
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    return (response.statusCode, body);
  } finally {
    client.close(force: true);
  }
}
