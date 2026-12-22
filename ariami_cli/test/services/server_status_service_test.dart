import 'package:ariami_cli/services/server_status_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ServerStatusService.formatStatus', () {
    test('formats running and reachable server', () {
      final lines = ServerStatusService.formatStatus(_snapshot(
        isRunning: true,
        isReachable: true,
        pid: 1234,
        uptime: const Duration(hours: 3, minutes: 12),
        lanIp: '192.168.1.20',
        tailscaleIp: '100.101.102.103',
        accountCount: 2,
        hasOwnerAccount: true,
      ));

      expect(lines, [
        'Ariami CLI 5.0.1',
        'Server:    running (PID 1234, up 3h 12m)',
        'Reachable: yes — dashboard responding on port 8080',
        'Dashboard: http://192.168.1.20:8080',
        'Local:     http://127.0.0.1:8080',
        'Tailscale: http://100.101.102.103:8080',
        'Setup:     complete',
        'Music:     /home/pi/Music',
        'Auth:      enabled — 2 accounts',
        'Data:      /home/pi/.ariami_cli',
        '  Config:    config.json',
        '  Database:  catalog.db, metadata_cache.json',
        '  Caches:    artwork_cache/, transcoded_cache/',
        'Backup:    back up the data directory above. Your music files live '
            'separately in the music folder.',
      ]);
    });

    test('formats stopped server', () {
      final lines = ServerStatusService.formatStatus(_snapshot(
        isRunning: false,
        isReachable: false,
        accountCount: 1,
        hasOwnerAccount: true,
      ));

      expect(lines, contains('Server:    stopped'));
      expect(lines, contains('Start it with: ariami_cli start'));
      expect(lines.any((line) => line.startsWith('Reachable:')), isFalse);
      expect(lines.any((line) => line.startsWith('Dashboard:')), isFalse);
      expect(lines.any((line) => line.startsWith('Local:')), isFalse);
      expect(lines.any((line) => line.startsWith('Tailscale:')), isFalse);
    });

    test('formats running server when HTTP health check fails', () {
      final lines = ServerStatusService.formatStatus(_snapshot(
        isRunning: true,
        isReachable: false,
        pid: 1234,
        accountCount: 1,
        hasOwnerAccount: true,
      ));

      expect(
        lines,
        contains(
          'Reachable: NO — process is running but the dashboard did not '
          'respond on port 8080. Try "ariami_cli stop" then '
          '"ariami_cli start".',
        ),
      );
      expect(lines.any((line) => line.startsWith('Dashboard:')), isFalse);
      expect(lines, contains('Local:     http://127.0.0.1:8080'));
    });

    test('formats missing owner account', () {
      final lines = ServerStatusService.formatStatus(_snapshot(
        isRunning: true,
        isReachable: true,
        accountCount: 0,
        hasOwnerAccount: false,
      ));

      expect(
        lines,
        contains(
          'Auth:      enabled — no owner account yet. Create one in the '
          'dashboard.',
        ),
      );
    });

    test('formats missing music folder', () {
      final lines = ServerStatusService.formatStatus(_snapshot(
        isRunning: true,
        isReachable: true,
        musicFolderExists: false,
        accountCount: 1,
        hasOwnerAccount: true,
      ));

      expect(lines, contains('Music:     /home/pi/Music (folder missing!)'));
    });

    test('formats version mismatch', () {
      final lines = ServerStatusService.formatStatus(_snapshot(
        isRunning: true,
        isReachable: true,
        serverVersion: '4.9.0',
        accountCount: 1,
        hasOwnerAccount: true,
      ));

      expect(
        lines,
        contains('Version:   server reports 4.9.0 (CLI is 5.0.1)'),
      );
    });

    test('formats supervised status, restart telemetry, log path, and health',
        () {
      final lines = ServerStatusService.formatStatus(_snapshot(
        isRunning: true,
        isReachable: true,
        pid: 4321,
        uptime: const Duration(minutes: 15),
        accountCount: 1,
        hasOwnerAccount: true,
        supervised: true,
        restartCount: 2,
        lastRestartReason: 'unresponsive_watchdog',
        lastRestartAt: '2026-12-22T21:00:00Z',
        logFilePath: '/home/pi/.ariami_cli/server.log',
        healthy: false,
        degradedStores: const ['listening_stats'],
      ));

      expect(lines, contains('Server:    running (PID 4321, supervised, up 15m)'));
      expect(lines, contains('Health:    UNHEALTHY (degraded: listening_stats)'));
      expect(
        lines,
        contains(
          'Restarts:  2 (last: unresponsive_watchdog at 2026-12-22T21:00:00Z)',
        ),
      );
      expect(lines, contains('  Logs:      /home/pi/.ariami_cli/server.log'));
    });

    test('omits Health and Restarts lines when healthy with zero restarts', () {
      final lines = ServerStatusService.formatStatus(_snapshot(
        isRunning: true,
        isReachable: true,
        pid: 4321,
        accountCount: 1,
        hasOwnerAccount: true,
        supervised: true,
        restartCount: 0,
        healthy: true,
        degradedStores: const [],
      ));

      expect(lines.any((l) => l.startsWith('Health:')), isFalse);
      expect(lines.any((l) => l.startsWith('Restarts:')), isFalse);
    });
  });

  group('ServerStatusService.collectSnapshot', () {
    test('collects /api/ping health and supervisor telemetry', () async {
      final service = ServerStatusService(
        isRunning: () async => true,
        getServerPid: () async => 2222,
        getServerState: () async => {
          'port': 8080,
          'pid': 2222,
          'supervisor_pid': 1111,
          'supervised': true,
          'started_at': '2026-12-22T20:00:00Z',
          'restart_count': 1,
          'last_restart_reason': 'exit_code_1',
          'last_restart_at': '2026-12-22T20:30:00Z',
        },
        getServerPort: () async => 8080,
        getLanIp: () async => '192.168.1.50',
        getTailscaleIp: () async => null,
        isSetupComplete: () async => true,
        getMusicFolderPath: () async => '/music',
        pathExists: (_) async => true,
        getConfigDir: () => '/data',
        getConfigFilePath: () => '/data/config.json',
        getCatalogDbFilePath: () => '/data/catalog.db',
        getMetadataCacheFilePath: () => '/data/metadata_cache.json',
        getArtworkCacheDirPath: () => '/data/artwork_cache',
        getTranscodedCacheDirPath: () => '/data/transcoded_cache',
        getLogFilePath: () => '/data/server.log',
        now: () => DateTime.parse('2026-12-22T21:00:00Z'),
        fetchServerInfo: (uri, _) async {
          if (uri.path == '/api/server-info') {
            return {
              'port': 8080,
              'version': ServerStatusService.cliVersion,
              'registeredUsers': 1,
              'hasUsers': true,
            };
          }
          if (uri.path == '/api/ping') {
            return {
              'status': 'ok',
              'healthy': true,
              'catalogReady': true,
              'degradedStores': ['pins'],
            };
          }
          return null;
        },
      );

      final snapshot = await service.collectSnapshot();
      expect(snapshot.supervised, isTrue);
      expect(snapshot.supervisorPid, 1111);
      expect(snapshot.restartCount, 1);
      expect(snapshot.lastRestartReason, 'exit_code_1');
      expect(snapshot.logFilePath, '/data/server.log');
      expect(snapshot.healthy, isTrue);
      expect(snapshot.degradedStores, ['pins']);
    });
  });
}

StatusSnapshot _snapshot({
  required bool isRunning,
  required bool isReachable,
  int? pid,
  Duration? uptime,
  String? serverVersion,
  String? lanIp,
  String? tailscaleIp,
  bool setupComplete = true,
  String? musicFolderPath = '/home/pi/Music',
  bool? musicFolderExists = true,
  int? accountCount,
  bool? hasOwnerAccount,
  bool supervised = false,
  int? supervisorPid,
  int restartCount = 0,
  String? lastRestartAt,
  String? lastRestartReason,
  String? logFilePath,
  bool? healthy,
  List<String> degradedStores = const [],
}) {
  return StatusSnapshot(
    cliVersion: '5.0.1',
    isRunning: isRunning,
    pid: pid,
    uptime: uptime,
    port: 8080,
    isReachable: isReachable,
    serverVersion: serverVersion,
    lanIp: lanIp,
    tailscaleIp: tailscaleIp,
    setupComplete: setupComplete,
    musicFolderPath: musicFolderPath,
    musicFolderExists: musicFolderExists,
    accountCount: accountCount,
    hasOwnerAccount: hasOwnerAccount,
    dataDir: '/home/pi/.ariami_cli',
    configFilePath: '/home/pi/.ariami_cli/config.json',
    catalogDbFilePath: '/home/pi/.ariami_cli/catalog.db',
    metadataCacheFilePath: '/home/pi/.ariami_cli/metadata_cache.json',
    artworkCacheDirPath: '/home/pi/.ariami_cli/artwork_cache',
    transcodedCacheDirPath: '/home/pi/.ariami_cli/transcoded_cache',
    supervised: supervised,
    supervisorPid: supervisorPid,
    restartCount: restartCount,
    lastRestartAt: lastRestartAt,
    lastRestartReason: lastRestartReason,
    logFilePath: logFilePath,
    healthy: healthy,
    degradedStores: degradedStores,
  );
}
