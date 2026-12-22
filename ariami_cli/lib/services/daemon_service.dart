import 'dart:convert';
import 'dart:io';

import 'package:ariami_core/ariami_core.dart';

import 'cli_state_service.dart';

typedef PidAliveChecker = bool Function(int pid);
typedef ProcessSignalSender = bool Function(int pid, {bool force});

class DaemonService {
  static final DaemonService _instance = DaemonService._internal();
  factory DaemonService() => _instance;

  DaemonService._internal()
      : _isOwnedProcessRunning = _defaultIsOwnedProcessRunning,
        _signalProcess = _defaultSignalProcess,
        _stopPollInterval = const Duration(milliseconds: 100),
        _stopGracePeriod = const Duration(seconds: 8),
        _childStopGracePeriod = const Duration(seconds: 5),
        _forceKillGracePeriod = const Duration(seconds: 2);

  DaemonService.custom({
    PidAliveChecker? isOwnedProcessRunning,
    ProcessSignalSender? signalProcess,
    Duration stopPollInterval = const Duration(milliseconds: 100),
    Duration stopGracePeriod = const Duration(seconds: 8),
    Duration childStopGracePeriod = const Duration(seconds: 5),
    Duration forceKillGracePeriod = const Duration(seconds: 2),
  })  : _isOwnedProcessRunning =
            isOwnedProcessRunning ?? _defaultIsOwnedProcessRunning,
        _signalProcess = signalProcess ?? _defaultSignalProcess,
        _stopPollInterval = stopPollInterval,
        _stopGracePeriod = stopGracePeriod,
        _childStopGracePeriod = childStopGracePeriod,
        _forceKillGracePeriod = forceKillGracePeriod;

  final CliStateService _stateService = CliStateService();
  final PidAliveChecker _isOwnedProcessRunning;
  final ProcessSignalSender _signalProcess;
  final Duration _stopPollInterval;
  final Duration _stopGracePeriod;
  final Duration _childStopGracePeriod;
  final Duration _forceKillGracePeriod;

  Future<bool> isRunning() async {
    await _stateService.ensureConfigDir();
    final supervisorPid =
        await _getLivePid(CliStateService.getSupervisorPidFilePath());
    if (supervisorPid != null) {
      return true;
    }
    final serverPid = await _getLivePid(CliStateService.getPidFilePath());
    return serverPid != null;
  }

  static bool matchesAriamiCommand(String command) {
    final normalized = command.toLowerCase();
    return normalized.contains('ariami_cli') || normalized.contains('dart');
  }

  static bool _defaultIsOwnedProcessRunning(int pid) {
    if (pid <= 0) return false;
    try {
      if (Platform.isLinux) {
        final cmdlineFile = File('/proc/$pid/cmdline');
        if (!cmdlineFile.existsSync()) return false;
        final bytes = cmdlineFile.readAsBytesSync();
        if (bytes.isEmpty) return false;
        final cmdline = utf8
            .decode(bytes, allowMalformed: true)
            .replaceAll('\x00', ' ')
            .trim();
        return matchesAriamiCommand(cmdline);
      } else if (Platform.isMacOS) {
        final result = Process.runSync(
          'ps',
          ['-p', pid.toString(), '-o', 'stat=,command='],
        );
        if (result.exitCode != 0) return false;
        final output = result.stdout.toString().trim();
        if (output.isEmpty) return false;
        final firstSpace = output.indexOf(RegExp(r'\s'));
        if (firstSpace < 0) return false;
        final stat = output.substring(0, firstSpace);
        if (stat.startsWith('Z')) return false;
        final command = output.substring(firstSpace).trim();
        return matchesAriamiCommand(command);
      } else if (Platform.isWindows) {
        final result = Process.runSync(
          'tasklist',
          ['/FI', 'PID eq $pid', '/FO', 'CSV', '/NH'],
        );
        if (result.exitCode != 0) return false;
        final output = result.stdout.toString();
        return output.contains('"$pid"') && matchesAriamiCommand(output);
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static bool _defaultSignalProcess(int pid, {bool force = false}) {
    try {
      if (Platform.isLinux || Platform.isMacOS) {
        final signal = force ? '-KILL' : '-TERM';
        final result = Process.runSync('kill', [signal, pid.toString()]);
        return result.exitCode == 0;
      } else if (Platform.isWindows) {
        final result = Process.runSync(
          'taskkill',
          ['/PID', pid.toString(), '/T', '/F'],
        );
        return result.exitCode == 0;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<int?> _getLivePid(String pidFilePath) async {
    final pidFile = File(pidFilePath);
    if (!await pidFile.exists()) {
      return null;
    }

    try {
      final pidString = await pidFile.readAsString();
      final pid = int.tryParse(pidString.trim());
      if (pid != null && _isOwnedProcessRunning(pid)) {
        return pid;
      }
    } catch (_) {
      // Treat unreadable PID file as stale.
    }

    await _deleteQuietly(pidFilePath);
    return null;
  }

  Future<int?> getServerPid() async {
    await _stateService.ensureConfigDir();
    return _getLivePid(CliStateService.getPidFilePath());
  }

  Future<int?> getSupervisorPid() async {
    await _stateService.ensureConfigDir();
    return _getLivePid(CliStateService.getSupervisorPidFilePath());
  }

  Future<void> saveServerPid(int pid) async {
    await _stateService.ensureConfigDir();
    await writeFileAtomically(
      CliStateService.getPidFilePath(),
      pid.toString(),
      flush: true,
    );
  }

  Future<void> saveSupervisorPid(int pid) async {
    await _stateService.ensureConfigDir();
    await writeFileAtomically(
      CliStateService.getSupervisorPidFilePath(),
      pid.toString(),
      flush: true,
    );
  }

  Future<void> removePidFile() async {
    await _deleteQuietly(CliStateService.getPidFilePath());
  }

  Future<void> removeSupervisorPidFile() async {
    await _deleteQuietly(CliStateService.getSupervisorPidFilePath());
  }

  Future<void> saveServerState(Map<String, dynamic> state) async {
    await _stateService.ensureConfigDir();
    await writeFileAtomically(
      CliStateService.getServerStateFilePath(),
      jsonEncode(state),
      flush: true,
    );
  }

  Future<Map<String, dynamic>?> getServerState() async {
    final stateFile = File(CliStateService.getServerStateFilePath());

    if (!await stateFile.exists()) {
      return null;
    }

    try {
      final content = await stateFile.readAsString();
      final decoded = jsonDecode(content);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> stopServer() async {
    final supervisorPid = await getSupervisorPid();
    final initialServerPid = await getServerPid();

    if (supervisorPid == null && initialServerPid == null) {
      await removeSupervisorPidFile();
      await removePidFile();
      return false;
    }

    try {
      if (supervisorPid != null) {
        await _stopPidWithEscalation(supervisorPid, grace: _stopGracePeriod);
      }

      // Check both the current PID file and any previously observed child PID
      // in case the supervisor was force-killed before stopping its child.
      final liveChildPids = <int>{};
      final currentChildPid = await getServerPid();
      if (currentChildPid != null && currentChildPid != supervisorPid) {
        liveChildPids.add(currentChildPid);
      }
      if (initialServerPid != null &&
          initialServerPid != supervisorPid &&
          _isOwnedProcessRunning(initialServerPid)) {
        liveChildPids.add(initialServerPid);
      }

      final childGrace =
          supervisorPid != null ? _childStopGracePeriod : _stopGracePeriod;
      for (final childPid in liveChildPids) {
        await _stopPidWithEscalation(childPid, grace: childGrace);
      }

      final stillRunning = (supervisorPid != null &&
              _isOwnedProcessRunning(supervisorPid)) ||
          liveChildPids.any(_isOwnedProcessRunning);

      if (!stillRunning) {
        await removeSupervisorPidFile();
        await removePidFile();
      }

      return !stillRunning;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _stopPidWithEscalation(
    int pid, {
    required Duration grace,
  }) async {
    if (!_isOwnedProcessRunning(pid)) return true;

    _signalProcess(pid, force: false);
    if (await _waitForExit(pid, grace)) {
      return true;
    }

    _signalProcess(pid, force: true);
    return _waitForExit(pid, _forceKillGracePeriod);
  }

  Future<bool> _waitForExit(int pid, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (!_isOwnedProcessRunning(pid)) {
        return true;
      }
      await Future<void>.delayed(_stopPollInterval);
    }
    return !_isOwnedProcessRunning(pid);
  }

  /// Detect if running as compiled executable or via dart run
  /// Returns (executable, args) tuple for spawning background process
  (String, List<String>) _buildBackgroundCommand(List<String> flags) {
    final script = Platform.script;
    final executable = Platform.resolvedExecutable;

    if (script.path.endsWith('.dart')) {
      return (executable, ['run', script.toFilePath(), ...flags]);
    } else {
      return (executable, flags);
    }
  }

  Future<int?> startServerInBackground(List<String> flags) async {
    try {
      final (executable, args) = _buildBackgroundCommand(flags);
      final isSupervisor = flags.contains('--supervisor-mode');

      // On Linux, use setsid for proper daemonization
      // ProcessStartMode.detached doesn't fully detach on Linux
      if (Platform.isLinux) {
        return await _startServerOnLinux(
          executable,
          args,
          isSupervisor: isSupervisor,
        );
      }

      // On macOS/Windows, ProcessStartMode.detached works correctly
      final process = await Process.start(
        executable,
        args,
        mode: ProcessStartMode.detached,
      );

      if (isSupervisor) {
        await saveSupervisorPid(process.pid);
      } else {
        await saveServerPid(process.pid);
      }

      return process.pid;
    } catch (e) {
      print('Error starting server in background: $e');
      return null;
    }
  }

  /// Linux-specific detached daemon spawning.
  /// Dart's [ProcessStartMode.detached] already calls setsid(2) in the child,
  /// so invoking `setsid` as a wrapper would fork a grandchild and return the
  /// short-lived wrapper PID instead of the supervisor/server PID.
  Future<int?> _startServerOnLinux(
    String executable,
    List<String> args, {
    required bool isSupervisor,
  }) async {
    try {
      final executableFile = File(executable);
      final workingDir = executableFile.parent.path;

      final process = await Process.start(
        executable,
        args,
        mode: ProcessStartMode.detached,
        workingDirectory: workingDir,
      );

      if (isSupervisor) {
        await saveSupervisorPid(process.pid);
      } else {
        await saveServerPid(process.pid);
      }

      return process.pid;
    } catch (e) {
      print('Error starting server on Linux: $e');
      return null;
    }
  }

  Future<void> _deleteQuietly(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
