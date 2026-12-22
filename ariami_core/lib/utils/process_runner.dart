import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Injectable stand-in for `Process.run`, so external-tool callers can be
/// faked in tests.
typedef ProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

/// Runs an external process with a hard [timeout], killing the child OS process
/// if it does not exit in time so timed-out tools never leak zombies.
///
/// Throws [TimeoutException] after terminating and reaping the child process.
Future<ProcessResult> runProcessWithTimeout(
  String executable,
  List<String> arguments, {
  Duration timeout = const Duration(seconds: 15),
  bool stdoutAsBytes = false,
  Duration killGracePeriod = const Duration(milliseconds: 250),
  String? workingDirectory,
  Map<String, String>? environment,
}) async {
  final process = await Process.start(
    executable,
    arguments,
    workingDirectory: workingDirectory,
    environment: environment,
  );
  unawaited(process.stdin.close().catchError((_) {}));

  final stdoutBuilder = BytesBuilder(copy: false);
  final stderrBuilder = BytesBuilder(copy: false);
  final stdoutDone = Completer<void>();
  final stderrDone = Completer<void>();

  final stdoutSub = process.stdout.listen(
    stdoutBuilder.add,
    onError: (_, __) {
      if (!stdoutDone.isCompleted) stdoutDone.complete();
    },
    onDone: () {
      if (!stdoutDone.isCompleted) stdoutDone.complete();
    },
  );
  final stderrSub = process.stderr.listen(
    stderrBuilder.add,
    onError: (_, __) {
      if (!stderrDone.isCompleted) stderrDone.complete();
    },
    onDone: () {
      if (!stderrDone.isCompleted) stderrDone.complete();
    },
  );

  try {
    final exitCode = await process.exitCode.timeout(timeout);
    try {
      await Future.wait([stdoutDone.future, stderrDone.future])
          .timeout(const Duration(seconds: 2));
    } on TimeoutException {
      await Future.wait([
        stdoutSub.cancel().catchError((_) {}),
        stderrSub.cancel().catchError((_) {}),
      ]);
    }

    final stdoutBytes = stdoutBuilder.takeBytes();
    final stderrBytes = stderrBuilder.takeBytes();
    return ProcessResult(
      process.pid,
      exitCode,
      stdoutAsBytes
          ? stdoutBytes
          : utf8.decode(stdoutBytes, allowMalformed: true),
      utf8.decode(stderrBytes, allowMalformed: true),
    );
  } on TimeoutException {
    await _terminateProcess(process, killGracePeriod);
    await Future.wait([
      stdoutSub.cancel().catchError((_) {}),
      stderrSub.cancel().catchError((_) {}),
    ]);
    throw TimeoutException(
      'Process "$executable" timed out after $timeout',
      timeout,
    );
  } catch (_) {
    await _terminateProcess(process, Duration.zero);
    await Future.wait([
      stdoutSub.cancel().catchError((_) {}),
      stderrSub.cancel().catchError((_) {}),
    ]);
    rethrow;
  }
}

Future<void> _terminateProcess(Process process, Duration gracePeriod) async {
  if (Platform.isWindows || gracePeriod <= Duration.zero) {
    process.kill(ProcessSignal.sigkill);
  } else {
    process.kill(ProcessSignal.sigterm);
    try {
      await process.exitCode.timeout(gracePeriod);
      return;
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
    }
  }
  try {
    await process.exitCode.timeout(const Duration(seconds: 1));
  } catch (_) {}
}
