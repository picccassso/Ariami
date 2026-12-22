import 'dart:io';

import 'secure_file_permissions.dart';

int _tempFileSequence = 0;

String _uniqueTempPath(String filePath) {
  final seq = _tempFileSequence++;
  return '$filePath.tmp.$pid.${DateTime.now().microsecondsSinceEpoch}.$seq';
}

/// Writes [contents] to a unique temp file beside [filePath] and atomically
/// renames it into place so a crash mid-write never leaves a torn file.
///
/// When [keepBackup] is true and [filePath] already exists, the current file
/// is copied atomically to `$filePath.bak` before replacing [filePath].
Future<void> writeFileAtomically(
  String filePath,
  String contents, {
  bool flush = true,
  bool ownerOnly = false,
  bool keepBackup = false,
}) async {
  final tempFile = File(_uniqueTempPath(filePath));
  try {
    await tempFile.writeAsString(contents, flush: flush);
    if (ownerOnly) await SecureFilePermissions.restrictFile(tempFile.path);

    if (keepBackup) {
      final target = File(filePath);
      if (await target.exists()) {
        final bakPath = '$filePath.bak';
        final bakTemp = File(_uniqueTempPath(bakPath));
        try {
          await target.copy(bakTemp.path);
          if (ownerOnly) {
            await SecureFilePermissions.restrictFile(bakTemp.path);
          }
          await bakTemp.rename(bakPath);
        } catch (_) {
          await _deleteQuietly(bakTemp);
          rethrow;
        }
      }
    }

    await tempFile.rename(filePath);
  } catch (_) {
    await _deleteQuietly(tempFile);
    rethrow;
  }
}

/// Reads [filePath], falling back to `$filePath.bak` when the primary file is
/// missing, unreadable, or fails [validate].
///
/// When recovery succeeds from `.bak`, any corrupt primary file is quarantined
/// first (`$filePath.corrupt.<epochMs>`) and [filePath] is restored atomically.
/// Returns `null` if neither file exists or validates (leaving any corrupt
/// primary file untouched so callers can decide whether to fail closed or
/// quarantine).
Future<String?> readFileWithBackupFallback(
  String filePath, {
  bool Function(String content)? validate,
  bool ownerOnly = false,
}) async {
  final primary = File(filePath);
  final primaryExists = await primary.exists();
  if (primaryExists) {
    final content = await _tryReadValid(primary, validate);
    if (content != null) return content;
  }

  final backup = File('$filePath.bak');
  if (!await backup.exists()) return null;

  final backupContent = await _tryReadValid(backup, validate);
  if (backupContent == null) return null;

  if (primaryExists) {
    await quarantineFile(filePath);
  }
  await writeFileAtomically(
    filePath,
    backupContent,
    flush: true,
    ownerOnly: ownerOnly,
  );
  return backupContent;
}

/// Renames [filePath] (and any existing [sidecarSuffixes] such as `-wal`,
/// `-shm`, `-journal`) to `*.corrupt.<epochMs>` and returns the quarantined
/// base path, or `null` if [filePath] did not exist.
Future<String?> quarantineFile(
  String filePath, {
  List<String> sidecarSuffixes = const [],
}) async {
  final file = File(filePath);
  if (!await file.exists()) return null;

  final stamp = _uniqueCorruptStamp(filePath);
  final quarantinedBase = '$filePath.$stamp';
  await file.rename(quarantinedBase);

  for (final suffix in sidecarSuffixes) {
    final sidecar = File('$filePath$suffix');
    if (await sidecar.exists()) {
      try {
        await sidecar.rename('$filePath$suffix.$stamp');
      } catch (_) {
        // Best-effort sidecar quarantine.
      }
    }
  }
  return quarantinedBase;
}

/// Synchronous counterpart to [quarantineFile] for SQLite open paths.
String? quarantineFileSync(
  String filePath, {
  List<String> sidecarSuffixes = const [],
}) {
  final file = File(filePath);
  if (!file.existsSync()) return null;

  final stamp = _uniqueCorruptStamp(filePath);
  final quarantinedBase = '$filePath.$stamp';
  file.renameSync(quarantinedBase);

  for (final suffix in sidecarSuffixes) {
    final sidecar = File('$filePath$suffix');
    if (sidecar.existsSync()) {
      try {
        sidecar.renameSync('$filePath$suffix.$stamp');
      } catch (_) {
        // Best-effort sidecar quarantine.
      }
    }
  }
  return quarantinedBase;
}

String _uniqueCorruptStamp(String filePath) {
  final epochMs = DateTime.now().millisecondsSinceEpoch;
  var stamp = 'corrupt.$epochMs';
  var attempt = 1;
  while (File('$filePath.$stamp').existsSync()) {
    stamp = 'corrupt.$epochMs.$attempt';
    attempt++;
  }
  return stamp;
}

Future<String?> _tryReadValid(
  File file,
  bool Function(String content)? validate,
) async {
  try {
    final content = await file.readAsString();
    if (validate != null && !validate(content)) return null;
    return content;
  } catch (_) {
    return null;
  }
}

Future<void> _deleteQuietly(File file) async {
  try {
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}
