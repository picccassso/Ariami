import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:ariami_cli/services/cli_reset_plan.dart';
import 'package:ariami_cli/services/cli_state_service.dart';
import 'package:ariami_cli/services/daemon_service.dart';
import 'package:ariami_cli/services/server_supervisor_service.dart';
import 'package:ariami_cli/services/server_watchdog_isolate.dart';
import 'package:ariami_core/ariami_core.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeProcess implements SupervisedProcess {
  _FakeProcess({
    required this.pid,
    this.exitOnSigterm = true,
    this.sigtermExitCode = 143,
  });

  @override
  final int pid;
  final bool exitOnSigterm;
  final int sigtermExitCode;

  final StreamController<List<int>> stdoutController =
      StreamController<List<int>>();
  final StreamController<List<int>> stderrController =
      StreamController<List<int>>();
  final Completer<int> exitCompleter = Completer<int>();
  final List<ProcessSignal> signalsReceived = [];

  @override
  Stream<List<int>> get stdout => stdoutController.stream;

  @override
  Stream<List<int>> get stderr => stderrController.stream;

  @override
  Future<int> get exitCode => exitCompleter.future;

  void emitStdout(String text) {
    if (!stdoutController.isClosed) {
      stdoutController.add(utf8.encode(text));
    }
  }

  void completeExit(int code) {
    if (!exitCompleter.isCompleted) {
      exitCompleter.complete(code);
    }
    if (!stdoutController.isClosed) stdoutController.close();
    if (!stderrController.isClosed) stderrController.close();
  }

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    signalsReceived.add(signal);
    if (signal == ProcessSignal.sigkill) {
      completeExit(137);
      return true;
    }
    if (signal == ProcessSignal.sigterm && exitOnSigterm) {
      completeExit(sigtermExitCode);
      return true;
    }
    return true;
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ariami_cli_sup_test_');
    CliStateService.configDirOverride = tempDir.path;
  });

  tearDown(() async {
    CliStateService.configDirOverride = null;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('CliStateService self-healing persistence', () {
    test('serializes concurrent mutations and recovers corrupt config from .bak',
        () async {
      final state = CliStateService();

      await Future.wait([
        state.markSetupComplete(),
        state.setMusicFolderPath('/mnt/music'),
        state.setServerPort(9090),
        state.setBindHost('127.0.0.1'),
      ]);

      expect(await state.isSetupComplete(), isTrue);
      expect(await state.getMusicFolderPath(), '/mnt/music');
      expect(await state.getServerPort(), 9090);
      expect(await state.getBindHost(), '127.0.0.1');

      // Trigger one more write so .bak holds the full config with all fields.
      await state.setServerPort(9091);
      final configFile = File(CliStateService.getConfigFilePath());
      final backupFile = File('${configFile.path}.bak');
      expect(await backupFile.exists(), isTrue);

      // Corrupt primary config.json as if truncated during power loss.
      await configFile.writeAsString('{"setup_completed": tru');

      // Reading should auto-heal from config.json.bak without wiping setup!
      expect(await state.isSetupComplete(), isTrue);
      expect(await state.getMusicFolderPath(), '/mnt/music');
      expect(await state.getServerPort(), 9090);

      // Primary file was restored and corrupt file was quarantined.
      final restored = jsonDecode(await configFile.readAsString())
          as Map<String, dynamic>;
      expect(restored['setup_completed'], isTrue);
      final quarantined = tempDir
          .listSync()
          .where((e) => e.path.contains('config.json.corrupt.'))
          .toList();
      expect(quarantined, isNotEmpty);
    });
  });

  group('ServerSupervisorService', () {
    test('exits cleanly on child exit code 0 without restarting', () async {
      var spawns = 0;
      final supervisor = ServerSupervisorService(
        registerSignalHandlers: false,
        supervisorPid: 42000,
        watchdogGracePeriod: const Duration(seconds: 10),
        processStarter: (exe, args, env) async {
          spawns++;
          expect(args, contains('--server-mode'));
          expect(args, contains('--supervised'));
          expect(env['ARIAMI_SUPERVISED'], '1');
          final child = _FakeProcess(pid: 50000 + spawns);
          scheduleMicrotask(() => child.completeExit(0));
          return child;
        },
      );

      final code = await supervisor.run(port: 8080);
      expect(code, 0);
      expect(spawns, 1);
      expect(File(CliStateService.getPidFilePath()).existsSync(), isFalse);
      expect(
        File(CliStateService.getSupervisorPidFilePath()).existsSync(),
        isFalse,
      );
    });

    test('auto-restarts on crash and records restart telemetry in server.json',
        () async {
      var spawns = 0;
      final supervisor = ServerSupervisorService(
        registerSignalHandlers: false,
        supervisorPid: 42001,
        backoffDelays: const [Duration(milliseconds: 10)],
        watchdogGracePeriod: const Duration(seconds: 10),
        processStarter: (exe, args, env) async {
          spawns++;
          final child = _FakeProcess(pid: 51000 + spawns);
          scheduleMicrotask(() => child.completeExit(spawns == 1 ? 1 : 0));
          return child;
        },
      );

      final code = await supervisor.run(port: 8081, host: '127.0.0.1');
      expect(code, 0);
      expect(spawns, 2);

      final state = jsonDecode(
        await File(CliStateService.getServerStateFilePath()).readAsString(),
      ) as Map<String, dynamic>;
      expect(state['supervised'], isTrue);
      expect(state['supervisor_pid'], 42001);
      expect(state['pid'], 51002);
      expect(state['restart_count'], 1);
      expect(state['last_restart_reason'], 'exit_code_1');
      expect(state['last_exit_code'], 1);
      expect(state['last_restart_at'], isNotNull);
    });

    test('triggers crash-loop cooldown after threshold crashes in window',
        () async {
      var spawns = 0;
      final supervisor = ServerSupervisorService(
        registerSignalHandlers: false,
        supervisorPid: 42002,
        backoffDelays: const [Duration(milliseconds: 5)],
        crashLoopThreshold: 3,
        crashLoopWindow: const Duration(seconds: 60),
        crashLoopCooldown: const Duration(milliseconds: 40),
        watchdogGracePeriod: const Duration(seconds: 10),
        processStarter: (exe, args, env) async {
          spawns++;
          final child = _FakeProcess(pid: 52000 + spawns);
          // Crash 3 times to hit crash-loop guard, then exit 0 on 4th start.
          scheduleMicrotask(() => child.completeExit(spawns <= 3 ? 2 : 0));
          return child;
        },
      );

      final code = await supervisor.run(port: 8082);
      expect(code, 0);
      expect(spawns, 4);

      final log = await File(CliStateService.getLogFilePath()).readAsString();
      expect(log, contains('Crash loop detected'));
      expect(log, contains('cooling down'));
    });

    test('hang watchdog kills hung child and restarts even if child exits 0',
        () async {
      var spawns = 0;
      late _FakeProcess hungChild;
      final supervisor = ServerSupervisorService(
        registerSignalHandlers: false,
        supervisorPid: 42003,
        backoffDelays: const [Duration(milliseconds: 10)],
        watchdogGracePeriod: const Duration(milliseconds: 10),
        watchdogInterval: const Duration(milliseconds: 10),
        watchdogTimeout: const Duration(milliseconds: 50),
        watchdogFailureThreshold: 3,
        watchdogKillGrace: const Duration(milliseconds: 50),
        healthProbe: (_, __) async => false,
        processStarter: (exe, args, env) async {
          spawns++;
          if (spawns == 1) {
            // Hung child ignores SIGTERM and requires SIGKILL.
            hungChild = _FakeProcess(
              pid: 53001,
              exitOnSigterm: false,
            );
            return hungChild;
          }
          if (spawns == 2) {
            // Second hung child handles SIGTERM with exit code 0; supervisor
            // must STILL restart it because the watchdog initiated termination.
            return _FakeProcess(
              pid: 53002,
              exitOnSigterm: true,
              sigtermExitCode: 0,
            );
          }
          final healthyReplacement = _FakeProcess(pid: 53003);
          scheduleMicrotask(() => healthyReplacement.completeExit(0));
          return healthyReplacement;
        },
      );

      final code = await supervisor.run(port: 8083);
      expect(code, 0);
      expect(spawns, 3);
      expect(
        hungChild.signalsReceived,
        containsAllInOrder([ProcessSignal.sigterm, ProcessSignal.sigkill]),
      );

      final state = jsonDecode(
        await File(CliStateService.getServerStateFilePath()).readAsString(),
      ) as Map<String, dynamic>;
      expect(state['restart_count'], 2);
      expect(state['last_restart_reason'], 'unresponsive_watchdog');

      final log = await File(CliStateService.getLogFilePath()).readAsString();
      expect(log, contains('unresponsive_watchdog'));
    });

    test('rotates server.log to server.log.1 when exceeding maxLogBytes',
        () async {
      final supervisor = ServerSupervisorService(
        registerSignalHandlers: false,
        supervisorPid: 42004,
        maxLogBytes: 200,
        watchdogGracePeriod: const Duration(seconds: 10),
        processStarter: (exe, args, env) async {
          final child = _FakeProcess(pid: 54001);
          scheduleMicrotask(() {
            for (var i = 0; i < 10; i++) {
              child.emitStdout('log-line-$i-${'x' * 40}\n');
            }
            child.completeExit(0);
          });
          return child;
        },
      );

      await supervisor.run(port: 8084);

      final logFile = File(CliStateService.getLogFilePath());
      final rotatedFile = File('${logFile.path}.1');
      expect(await logFile.exists(), isTrue);
      expect(await rotatedFile.exists(), isTrue);
      expect(await logFile.length(), lessThanOrEqualTo(400));
    });

    test('requestShutdown forwards SIGTERM to child and exits cleanly',
        () async {
      late _FakeProcess runningChild;
      final started = Completer<void>();

      final supervisor = ServerSupervisorService(
        registerSignalHandlers: false,
        supervisorPid: 42005,
        watchdogGracePeriod: const Duration(seconds: 10),
        processStarter: (exe, args, env) async {
          runningChild = _FakeProcess(pid: 55001);
          if (!started.isCompleted) started.complete();
          return runningChild;
        },
      );

      final runFuture = supervisor.run(port: 8085);
      await started.future;
      await supervisor.requestShutdown();
      final code = await runFuture;

      expect(code, 0);
      expect(runningChild.signalsReceived, contains(ProcessSignal.sigterm));
      expect(File(CliStateService.getPidFilePath()).existsSync(), isFalse);
      expect(
        File(CliStateService.getSupervisorPidFilePath()).existsSync(),
        isFalse,
      );
    });

    test('stops without restarting on fatalConfigExitCode (78)', () async {
      var spawns = 0;
      final supervisor = ServerSupervisorService(
        registerSignalHandlers: false,
        supervisorPid: 42006,
        watchdogGracePeriod: const Duration(seconds: 10),
        processStarter: (exe, args, env) async {
          spawns++;
          final child = _FakeProcess(pid: 56001);
          scheduleMicrotask(
            () => child.completeExit(ServerSupervisorService.fatalConfigExitCode),
          );
          return child;
        },
      );

      final code = await supervisor.run(port: 8086);
      expect(code, ServerSupervisorService.fatalConfigExitCode);
      expect(spawns, 1);

      final state = jsonDecode(
        await File(CliStateService.getServerStateFilePath()).readAsString(),
      ) as Map<String, dynamic>;
      expect(state['restart_count'], 0);
      expect(state['last_restart_reason'], 'fatal_config_error');
      expect(state['last_exit_code'], 78);
    });

    test('probes non-wildcard bind host and IPv6 addresses cleanly', () async {
      expect(
        buildLocalProbeUri(port: 8080, path: '/api/ping', bindHost: '0.0.0.0')
            .toString(),
        'http://127.0.0.1:8080/api/ping',
      );
      expect(
        buildLocalProbeUri(port: 8080, path: '/api/ping', bindHost: '::')
            .toString(),
        'http://[::1]:8080/api/ping',
      );
      expect(
        buildLocalProbeUri(port: 8080, path: '/api/ping', bindHost: '100.64.1.2')
            .toString(),
        'http://100.64.1.2:8080/api/ping',
      );

      Uri? probedUri;
      final probed = Completer<void>();
      late _FakeProcess child;

      final supervisor = ServerSupervisorService(
        registerSignalHandlers: false,
        supervisorPid: 42007,
        watchdogGracePeriod: const Duration(milliseconds: 5),
        watchdogInterval: const Duration(milliseconds: 20),
        healthProbe: (uri, _) async {
          probedUri = uri;
          if (!probed.isCompleted) probed.complete();
          return true;
        },
        processStarter: (exe, args, env) async {
          child = _FakeProcess(pid: 57001);
          return child;
        },
      );

      final runFuture = supervisor.run(port: 8087, host: '100.64.1.2');
      await probed.future.timeout(const Duration(seconds: 2));
      expect(probedUri.toString(), 'http://100.64.1.2:8087/api/ping');
      child.completeExit(0);
      expect(await runFuture, 0);
    });

    test('RotatingLogSink swallows write errors without crashing supervisor',
        () async {
      // Directory path cannot be opened as a regular file.
      final sink = RotatingLogSink(tempDir.path, maxBytes: 100);
      await sink.open();
      await sink.writeln('should not throw');
      await sink.close();
    });
  });

  group('ServerWatchdogIsolate', () {
    test('shouldEnable respects server mode, supervision, and env flags', () {
      expect(
        ServerWatchdogIsolate.shouldEnable(
          isServerMode: true,
          isSupervised: false,
          environment: const {},
        ),
        isTrue,
      );
      expect(
        ServerWatchdogIsolate.shouldEnable(
          isServerMode: false,
          isSupervised: false,
          environment: const {},
        ),
        isFalse,
      );
      expect(
        ServerWatchdogIsolate.shouldEnable(
          isServerMode: true,
          isSupervised: true,
          environment: const {},
        ),
        isFalse,
      );
      expect(
        ServerWatchdogIsolate.shouldEnable(
          isServerMode: true,
          isSupervised: false,
          environment: const {'ARIAMI_SUPERVISED': '1'},
        ),
        isFalse,
      );
      expect(
        ServerWatchdogIsolate.shouldEnable(
          isServerMode: true,
          isSupervised: false,
          environment: const {'ARIAMI_WATCHDOG': '0'},
        ),
        isFalse,
      );
    });

    test('triggers after 3 consecutive unhealthy /api/ping probes', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var probes = 0;
      server.listen((request) {
        probes++;
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'status': 'ok', 'healthy': false}))
          ..close();
      });

      final notifyPort = ReceivePort();
      final watchdog = ServerWatchdogIsolate(
        port: server.port,
        gracePeriod: const Duration(milliseconds: 10),
        probeInterval: const Duration(milliseconds: 15),
        probeTimeout: const Duration(seconds: 1),
        failureThreshold: 3,
        testNotifyPort: notifyPort.sendPort,
      );

      try {
        await watchdog.start();
        final event =
            await notifyPort.first.timeout(const Duration(seconds: 5));
        expect(event, 'triggered');
        expect(probes, 3);
      } finally {
        watchdog.stop();
        notifyPort.close();
        await server.close(force: true);
      }
    });
  });

  group('DaemonService', () {
    test('auto-cleans stale PID files when process is dead or not Ariami',
        () async {
      final daemon = DaemonService.custom(
        isOwnedProcessRunning: (_) => false,
      );
      await daemon.saveSupervisorPid(99998);
      await daemon.saveServerPid(99999);

      expect(await daemon.isRunning(), isFalse);
      expect(
        File(CliStateService.getSupervisorPidFilePath()).existsSync(),
        isFalse,
      );
      expect(File(CliStateService.getPidFilePath()).existsSync(), isFalse);
    });

    test('stopServer stops supervisor first, escalates to force kill, and cleans PIDs',
        () async {
      final alive = <int>{1001, 1002};
      final calls = <String>[];

      final daemon = DaemonService.custom(
        isOwnedProcessRunning: (pid) => alive.contains(pid),
        signalProcess: (pid, {bool force = false}) {
          calls.add('${force ? 'KILL' : 'TERM'}:$pid');
          // Supervisor ignores TERM and needs KILL; child exits on TERM.
          if (pid == 1001 && force) alive.remove(1001);
          if (pid == 1002) alive.remove(1002);
          return true;
        },
        stopPollInterval: const Duration(milliseconds: 10),
        stopGracePeriod: const Duration(milliseconds: 30),
        childStopGracePeriod: const Duration(milliseconds: 30),
        forceKillGracePeriod: const Duration(milliseconds: 30),
      );

      await daemon.saveSupervisorPid(1001);
      await daemon.saveServerPid(1002);

      expect(await daemon.isRunning(), isTrue);
      expect(await daemon.stopServer(), isTrue);

      expect(calls, ['TERM:1001', 'KILL:1001', 'TERM:1002']);
      expect(
        File(CliStateService.getSupervisorPidFilePath()).existsSync(),
        isFalse,
      );
      expect(File(CliStateService.getPidFilePath()).existsSync(), isFalse);
    });
  });

  group('buildCliResetPlan', () {
    test('includes supervisor pid, rotated log, and config backup files', () {
      final plan = buildCliResetPlan(ResetScope.setupOnly, null);
      expect(
        plan.files,
        containsAll([
          CliStateService.getSupervisorPidFilePath(),
          '${CliStateService.getLogFilePath()}.1',
          '${CliStateService.getConfigFilePath()}.bak',
        ]),
      );
    });
  });
}
