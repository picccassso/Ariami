import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:ariami_core/ariami_core.dart';

import 'cli_state_service.dart';
import 'server_watchdog_isolate.dart';

/// Minimal abstraction over [Process] so supervisor tests run without spawning
/// real long-lived OS processes.
abstract class SupervisedProcess {
  int get pid;
  Stream<List<int>> get stdout;
  Stream<List<int>> get stderr;
  Future<int> get exitCode;
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]);
}

class _IoSupervisedProcess implements SupervisedProcess {
  _IoSupervisedProcess(this._process);

  final Process _process;

  @override
  int get pid => _process.pid;

  @override
  Stream<List<int>> get stdout => _process.stdout;

  @override
  Stream<List<int>> get stderr => _process.stderr;

  @override
  Future<int> get exitCode => _process.exitCode;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) =>
      _process.kill(signal);
}

typedef SupervisedProcessStarter = Future<SupervisedProcess> Function(
  String executable,
  List<String> arguments,
  Map<String, String> environment,
);

typedef SupervisorHealthProbe = Future<bool> Function(
  Uri uri,
  Duration timeout,
);

/// Size-capped append-only log file rotating `<path>` -> `<path>.1`.
class RotatingLogSink {
  RotatingLogSink(
    this.logPath, {
    this.maxBytes = 5 * 1024 * 1024,
  });

  final String logPath;
  final int maxBytes;

  RandomAccessFile? _handle;
  int _currentSize = 0;
  Future<void> _writeQueue = Future<void>.value();
  bool _closed = false;

  Future<void> open() async {
    try {
      final file = File(logPath);
      await file.parent.create(recursive: true);
      _currentSize = await file.exists() ? await file.length() : 0;
      _handle = await file.open(mode: FileMode.append);
    } catch (_) {
      _handle = null;
    }
  }

  Future<void> addBytes(List<int> bytes) {
    if (_closed || bytes.isEmpty) return Future<void>.value();
    _writeQueue = _writeQueue
        .then((_) => _writeBytes(bytes))
        .catchError((_) {});
    return _writeQueue;
  }

  Future<void> writeln(String line) => addBytes(utf8.encode('$line\n'));

  Future<void> _writeBytes(List<int> bytes) async {
    if (_closed) return;
    try {
      if (_handle == null) {
        final file = File(logPath);
        await file.parent.create(recursive: true);
        _currentSize = await file.exists() ? await file.length() : 0;
        _handle = await file.open(mode: FileMode.append);
      }

      if (_currentSize > 0 && _currentSize + bytes.length > maxBytes) {
        await _rotate();
      }

      await _handle!.writeFrom(bytes);
      _currentSize += bytes.length;
    } catch (_) {
      try {
        await _handle?.close();
      } catch (_) {}
      _handle = null;
    }
  }

  Future<void> _rotate() async {
    try {
      await _handle?.flush();
      await _handle?.close();
    } catch (_) {}
    _handle = null;

    final backup = File('$logPath.1');
    if (await backup.exists()) {
      await backup.delete();
    }
    final current = File(logPath);
    if (await current.exists()) {
      await current.rename(backup.path);
    }

    _handle = await current.open(mode: FileMode.append);
    _currentSize = 0;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _writeQueue.catchError((_) {});
    try {
      await _handle?.flush();
      await _handle?.close();
    } catch (_) {}
    _handle = null;
  }
}

/// Supervises the background `ariami_cli --server-mode` child process with
/// crash auto-restart, crash-loop cooldown, HTTP hang watchdog, rotating logs,
/// and clean signal forwarding.
class ServerSupervisorService {
  ServerSupervisorService({
    SupervisedProcessStarter? processStarter,
    SupervisorHealthProbe? healthProbe,
    DateTime Function()? now,
    int? supervisorPid,
    Future<void> Function(int pid)? forceKillWindows,
    this.registerSignalHandlers = true,
    this.backoffDelays = defaultBackoffDelays,
    this.healthyResetDuration = const Duration(seconds: 60),
    this.crashLoopWindow = const Duration(seconds: 60),
    this.crashLoopThreshold = 5,
    this.crashLoopCooldown = const Duration(seconds: 60),
    this.watchdogGracePeriod = const Duration(seconds: 30),
    this.watchdogInterval = const Duration(seconds: 30),
    this.watchdogTimeout = const Duration(seconds: 5),
    this.watchdogFailureThreshold = 3,
    this.watchdogKillGrace = const Duration(seconds: 5),
    this.shutdownGracePeriod = const Duration(seconds: 5),
    this.maxLogBytes = 5 * 1024 * 1024,
  })  : _processStarter = processStarter ?? _defaultProcessStarter,
        _healthProbe = healthProbe ?? defaultHealthProbe,
        _now = now ?? DateTime.now,
        _supervisorPid = supervisorPid ?? pid,
        _forceKillWindows = forceKillWindows ?? _defaultForceKillWindows;

  /// Exit code returned by `--server-mode` for non-recoverable configuration or
  /// auth-store corruption errors (BSD `EX_CONFIG`) that must not crash-loop.
  static const int fatalConfigExitCode = 78;

  static const List<Duration> defaultBackoffDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  final SupervisedProcessStarter _processStarter;
  final SupervisorHealthProbe _healthProbe;
  final DateTime Function() _now;
  final int _supervisorPid;
  final Future<void> Function(int pid) _forceKillWindows;

  final bool registerSignalHandlers;
  final List<Duration> backoffDelays;
  final Duration healthyResetDuration;
  final Duration crashLoopWindow;
  final int crashLoopThreshold;
  final Duration crashLoopCooldown;
  final Duration watchdogGracePeriod;
  final Duration watchdogInterval;
  final Duration watchdogTimeout;
  final int watchdogFailureThreshold;
  final Duration watchdogKillGrace;
  final Duration shutdownGracePeriod;
  final int maxLogBytes;

  final CliStateService _stateService = CliStateService();
  final Completer<void> _shutdownCompleter = Completer<void>();

  bool _shuttingDown = false;
  SupervisedProcess? _activeChild;
  RotatingLogSink? _logSink;
  StreamSubscription<ProcessSignal>? _sigtermSub;
  StreamSubscription<ProcessSignal>? _sigintSub;

  int _restartCount = 0;
  DateTime? _lastRestartAt;
  String? _lastRestartReason;
  int? _lastExitCode;
  int _backoffIndex = 0;
  final List<DateTime> _recentCrashTimes = [];

  Future<int> run({
    required int port,
    String host = '0.0.0.0',
    bool verbose = false,
  }) async {
    await _stateService.ensureConfigDir();
    await writeFileAtomically(
      CliStateService.getSupervisorPidFilePath(),
      _supervisorPid.toString(),
      flush: true,
    );

    final logSink = RotatingLogSink(
      CliStateService.getLogFilePath(),
      maxBytes: maxLogBytes,
    );
    await logSink.open();
    _logSink = logSink;

    if (registerSignalHandlers) {
      _setupSignalHandlers();
    }

    final supervisorStartedAt = _now();
    await _log(
      'Supervisor started (PID $_supervisorPid, port $port, host $host).',
    );
    var supervisorExitCode = 0;

    try {
      while (!_shuttingDown) {
        final (executable, args) = _buildChildCommand(
          port: port,
          host: host,
          verbose: verbose,
        );
        final childStartedAt = _now();
        final child = await _processStarter(
          executable,
          args,
          const {'ARIAMI_SUPERVISED': '1'},
        );
        _activeChild = child;

        if (_shuttingDown) {
          await _terminateChild(child, grace: shutdownGracePeriod);
          _activeChild = null;
          break;
        }

        await writeFileAtomically(
          CliStateService.getPidFilePath(),
          child.pid.toString(),
          flush: true,
        );
        await _persistServerState(
          port: port,
          host: host,
          childPid: child.pid,
          supervisorStartedAt: supervisorStartedAt,
          childStartedAt: childStartedAt,
        );
        await _log('Started server child (PID ${child.pid}).');

        final stdoutSub = child.stdout.listen(
          (chunk) => unawaited(logSink.addBytes(chunk)),
          onError: (_) {},
        );
        final stderrSub = child.stderr.listen(
          (chunk) => unawaited(logSink.addBytes(chunk)),
          onError: (_) {},
        );

        final childDone = Completer<void>();
        var watchdogTriggered = false;
        final watchdogFuture = _runWatchdog(
          child: child,
          port: port,
          host: host,
          childStartedAt: childStartedAt,
          childDone: childDone,
          onTriggered: () => watchdogTriggered = true,
        );

        final exitCode = await child.exitCode;
        if (!childDone.isCompleted) childDone.complete();
        await watchdogFuture;
        await Future.wait([
          stdoutSub
              .asFuture<void>()
              .timeout(const Duration(milliseconds: 250), onTimeout: () {}),
          stderrSub
              .asFuture<void>()
              .timeout(const Duration(milliseconds: 250), onTimeout: () {}),
        ]);
        await Future.wait([
          stdoutSub.cancel(),
          stderrSub.cancel(),
        ]);
        _activeChild = null;

        if (_shuttingDown) {
          await _log('Server child (PID ${child.pid}) stopped for shutdown.');
          break;
        }

        if (exitCode == 0 && !watchdogTriggered) {
          await _log(
            'Server child (PID ${child.pid}) exited cleanly (code 0); '
            'supervisor exiting.',
          );
          break;
        }

        if (exitCode == fatalConfigExitCode && !watchdogTriggered) {
          _lastRestartReason = 'fatal_config_error';
          _lastExitCode = exitCode;
          await _persistServerState(
            port: port,
            host: host,
            childPid: child.pid,
            supervisorStartedAt: supervisorStartedAt,
            childStartedAt: childStartedAt,
          );
          await _log(
            'Server child (PID ${child.pid}) exited with non-recoverable '
            'config/auth error (code $exitCode); supervisor stopping without '
            'restarting.',
          );
          supervisorExitCode = exitCode;
          break;
        }

        final exitTime = _now();
        final reason =
            watchdogTriggered ? 'unresponsive_watchdog' : 'exit_code_$exitCode';

        if (exitTime.difference(childStartedAt) >= healthyResetDuration) {
          _backoffIndex = 0;
        }

        _restartCount++;
        _lastRestartAt = exitTime;
        _lastRestartReason = reason;
        _lastExitCode = exitCode;

        await _persistServerState(
          port: port,
          host: host,
          childPid: child.pid,
          supervisorStartedAt: supervisorStartedAt,
          childStartedAt: childStartedAt,
        );

        _recentCrashTimes.add(exitTime);
        _recentCrashTimes.removeWhere(
          (t) => exitTime.difference(t) > crashLoopWindow,
        );

        final isCrashLoop = _recentCrashTimes.length >= crashLoopThreshold;
        final Duration delay;
        if (isCrashLoop) {
          delay = crashLoopCooldown;
          _backoffIndex = 0;
          await _log(
            'Crash loop detected (${_recentCrashTimes.length} crashes in '
            '${crashLoopWindow.inSeconds}s); cooling down for '
            '${crashLoopCooldown.inSeconds}s before retrying.',
          );
        } else {
          final idx = math.min(_backoffIndex, backoffDelays.length - 1);
          delay = backoffDelays[idx];
          _backoffIndex++;
          await _log(
            'Server child (PID ${child.pid}) exited ($reason, code $exitCode); '
            'restarting in ${delay.inMilliseconds}ms (restart #$_restartCount).',
          );
        }

        await _sleepCancellable(delay);
        if (isCrashLoop) {
          _recentCrashTimes.clear();
        }
      }
    } finally {
      await _cancelSignalHandlers();
      await _deleteQuietly(CliStateService.getPidFilePath());
      await _deleteQuietly(CliStateService.getSupervisorPidFilePath());
      await _logSink?.close();
      _logSink = null;
    }

    return supervisorExitCode;
  }

  /// Request a clean shutdown (forwarding SIGTERM to child and escalating to
  /// SIGKILL after [shutdownGracePeriod]).
  Future<void> requestShutdown() async {
    if (_shuttingDown) return;
    _shuttingDown = true;
    if (!_shutdownCompleter.isCompleted) {
      _shutdownCompleter.complete();
    }

    final child = _activeChild;
    if (child != null) {
      await _log(
        'Shutdown requested; stopping child (PID ${child.pid})...',
      );
      await _terminateChild(child, grace: shutdownGracePeriod);
    }
  }

  Future<void> _runWatchdog({
    required SupervisedProcess child,
    required int port,
    required String host,
    required DateTime childStartedAt,
    required Completer<void> childDone,
    required void Function() onTriggered,
  }) async {
    if (await _sleepUntilOrCancel(watchdogGracePeriod, childDone)) return;

    final uri = buildLocalProbeUri(port: port, path: '/api/ping', bindHost: host);
    var consecutiveFailures = 0;

    while (!_shuttingDown && !childDone.isCompleted) {
      final healthy = await _healthProbe(uri, watchdogTimeout);
      if (_shuttingDown || childDone.isCompleted) return;

      if (healthy) {
        consecutiveFailures = 0;
        if (_now().difference(childStartedAt) >= healthyResetDuration) {
          _backoffIndex = 0;
        }
      } else {
        consecutiveFailures++;
        if (consecutiveFailures >= watchdogFailureThreshold) {
          onTriggered();
          await _log(
            'unresponsive_watchdog: child PID ${child.pid} failed '
            '$consecutiveFailures consecutive health probes on port $port; '
            'terminating for restart.',
          );
          await _terminateChild(child, grace: watchdogKillGrace);
          return;
        }
      }

      if (await _sleepUntilOrCancel(watchdogInterval, childDone)) return;
    }
  }

  Future<void> _terminateChild(
    SupervisedProcess child, {
    required Duration grace,
  }) async {
    if (Platform.isWindows) {
      await _forceKillWindows(child.pid);
      return;
    }

    child.kill(ProcessSignal.sigterm);
    final exited = await child.exitCode
        .then((_) => true)
        .timeout(grace, onTimeout: () => false);
    if (!exited) {
      await _log(
        'Child PID ${child.pid} did not exit within ${grace.inMilliseconds}ms; '
        'sending SIGKILL.',
      );
      child.kill(ProcessSignal.sigkill);
      await child.exitCode
          .then((_) => true)
          .timeout(const Duration(seconds: 2), onTimeout: () => false);
    }
  }

  Future<void> _persistServerState({
    required int port,
    required String host,
    required int childPid,
    required DateTime supervisorStartedAt,
    required DateTime childStartedAt,
  }) async {
    final state = <String, dynamic>{
      'port': port,
      'host': host,
      'pid': childPid,
      'supervisor_pid': _supervisorPid,
      'supervised': true,
      'started_at': supervisorStartedAt.toIso8601String(),
      'child_started_at': childStartedAt.toIso8601String(),
      'restart_count': _restartCount,
      if (_lastRestartAt != null)
        'last_restart_at': _lastRestartAt!.toIso8601String(),
      if (_lastRestartReason != null) 'last_restart_reason': _lastRestartReason,
      if (_lastExitCode != null) 'last_exit_code': _lastExitCode,
    };

    await writeFileAtomically(
      CliStateService.getServerStateFilePath(),
      jsonEncode(state),
      flush: true,
    );
  }

  Future<void> _sleepCancellable(Duration delay) async {
    if (_shuttingDown || delay <= Duration.zero) return;
    final timerDone = Completer<void>();
    final timer = Timer(delay, () {
      if (!timerDone.isCompleted) timerDone.complete();
    });
    await Future.any([timerDone.future, _shutdownCompleter.future]);
    timer.cancel();
  }

  /// Returns true if cancelled by shutdown or [childDone].
  Future<bool> _sleepUntilOrCancel(
    Duration delay,
    Completer<void> childDone,
  ) async {
    if (_shuttingDown || childDone.isCompleted) return true;
    if (delay <= Duration.zero) return false;
    final timerDone = Completer<void>();
    final timer = Timer(delay, () {
      if (!timerDone.isCompleted) timerDone.complete();
    });
    await Future.any([
      timerDone.future,
      childDone.future,
      _shutdownCompleter.future,
    ]);
    timer.cancel();
    return _shuttingDown || childDone.isCompleted;
  }

  void _setupSignalHandlers() {
    if (!Platform.isWindows) {
      _sigtermSub = ProcessSignal.sigterm.watch().listen((_) {
        unawaited(requestShutdown());
      });
    }
    _sigintSub = ProcessSignal.sigint.watch().listen((_) {
      unawaited(requestShutdown());
    });
  }

  Future<void> _cancelSignalHandlers() async {
    await _sigtermSub?.cancel();
    await _sigintSub?.cancel();
    _sigtermSub = null;
    _sigintSub = null;
  }

  Future<void> _log(String message) async {
    try {
      final line = '[${_now().toUtc().toIso8601String()}] [supervisor] $message';
      await _logSink?.writeln(line);
    } catch (_) {}
  }

  (String, List<String>) _buildChildCommand({
    required int port,
    required String host,
    required bool verbose,
  }) {
    final childFlags = <String>[
      '--server-mode',
      '--supervised',
      '--port',
      port.toString(),
      '--host',
      host,
      if (verbose) '--verbose',
    ];
    final script = Platform.script;
    final executable = Platform.resolvedExecutable;
    if (script.path.endsWith('.dart')) {
      return (executable, ['run', script.toFilePath(), ...childFlags]);
    }
    return (executable, childFlags);
  }

  static Future<SupervisedProcess> _defaultProcessStarter(
    String executable,
    List<String> arguments,
    Map<String, String> environment,
  ) async {
    final process = await Process.start(
      executable,
      arguments,
      environment: environment,
      includeParentEnvironment: true,
    );
    return _IoSupervisedProcess(process);
  }

  static Future<void> _defaultForceKillWindows(int pid) async {
    try {
      await Process.run('taskkill', ['/PID', pid.toString(), '/T', '/F']);
    } catch (_) {}
  }

  static Future<bool> defaultHealthProbe(Uri uri, Duration timeout) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      final response = await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        return false;
      }
      final body =
          await response.transform(utf8.decoder).join().timeout(timeout);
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

  static Future<void> _deleteQuietly(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
