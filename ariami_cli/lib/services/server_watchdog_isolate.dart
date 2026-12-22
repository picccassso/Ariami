import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

/// Resolves a local loopback/bind host suitable for probing a locally running
/// server bound to [bindHost]. Wildcard addresses map to loopback; IPv6 hosts
/// are returned unbracketed for [Uri].
String resolveProbeHost(String? bindHost) {
  final trimmed = bindHost?.trim() ?? '';
  if (trimmed.isEmpty || trimmed == '0.0.0.0' || trimmed == '*') {
    return '127.0.0.1';
  }
  if (trimmed == '::' || trimmed == '[::]') {
    return '::1';
  }
  if (trimmed.startsWith('[') && trimmed.endsWith(']')) {
    return trimmed.substring(1, trimmed.length - 1);
  }
  return trimmed;
}

Uri buildLocalProbeUri({
  required int port,
  required String path,
  String? bindHost,
}) {
  return Uri(
    scheme: 'http',
    host: resolveProbeHost(bindHost),
    port: port,
    path: path,
  );
}

/// In-process hang watchdog running on its own Dart isolate for standalone
/// `--server-mode` (e.g. Docker / systemd). Exits the process with code 1 if
/// `/api/ping` fails repeatedly so the container or init system restarts it.
class ServerWatchdogIsolate {
  ServerWatchdogIsolate({
    required this.port,
    this.host = '0.0.0.0',
    this.gracePeriod = const Duration(seconds: 45),
    this.probeInterval = const Duration(seconds: 30),
    this.probeTimeout = const Duration(seconds: 5),
    this.failureThreshold = 3,
    this.testNotifyPort,
  });

  final int port;
  final String host;
  final Duration gracePeriod;
  final Duration probeInterval;
  final Duration probeTimeout;
  final int failureThreshold;
  final SendPort? testNotifyPort;

  Isolate? _isolate;

  bool get isRunning => _isolate != null;

  static bool shouldEnable({
    required bool isServerMode,
    required bool isSupervised,
    Map<String, String>? environment,
  }) {
    if (!isServerMode || isSupervised) return false;
    final env = environment ?? Platform.environment;
    final supervisedEnv = env['ARIAMI_SUPERVISED']?.trim().toLowerCase();
    if (supervisedEnv == '1' || supervisedEnv == 'true') return false;
    final watchdogEnv = env['ARIAMI_WATCHDOG']?.trim().toLowerCase();
    if (watchdogEnv == '0' || watchdogEnv == 'false') return false;
    return true;
  }

  Future<void> start() async {
    if (_isolate != null) return;
    _isolate = await Isolate.spawn<Map<String, Object?>>(
      _watchdogEntryPoint,
      {
        'port': port,
        'host': host,
        'graceMs': gracePeriod.inMilliseconds,
        'intervalMs': probeInterval.inMilliseconds,
        'timeoutMs': probeTimeout.inMilliseconds,
        'failureThreshold': failureThreshold,
        'testNotifyPort': testNotifyPort,
      },
      debugName: 'ariami_watchdog',
    );
  }

  void stop() {
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
  }
}

Future<void> _watchdogEntryPoint(Map<String, Object?> config) async {
  final port = config['port'] as int;
  final host = config['host'] as String?;
  final graceMs = config['graceMs'] as int;
  final intervalMs = config['intervalMs'] as int;
  final timeout = Duration(milliseconds: config['timeoutMs'] as int);
  final failureThreshold = config['failureThreshold'] as int;
  final testNotifyPort = config['testNotifyPort'] as SendPort?;

  if (graceMs > 0) {
    await Future<void>.delayed(Duration(milliseconds: graceMs));
  }

  final uri = buildLocalProbeUri(port: port, path: '/api/ping', bindHost: host);
  var consecutiveFailures = 0;

  while (true) {
    final healthy = await _probeHealth(uri, timeout);
    if (healthy) {
      consecutiveFailures = 0;
    } else {
      consecutiveFailures++;
      if (consecutiveFailures >= failureThreshold) {
        stderr.writeln(
          '[Ariami Watchdog] Server unresponsive on port $port after '
          '$consecutiveFailures consecutive health probe failures; exiting.',
        );
        if (testNotifyPort != null) {
          testNotifyPort.send('triggered');
          return;
        }
        exit(1);
      }
    }

    await Future<void>.delayed(Duration(milliseconds: intervalMs));
  }
}

Future<bool> _probeHealth(Uri uri, Duration timeout) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(uri).timeout(timeout);
    final response = await request.close().timeout(timeout);
    if (response.statusCode != HttpStatus.ok) {
      return false;
    }
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      return false;
    }
    return decoded['status'] == 'ok' && decoded['healthy'] != false;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}
