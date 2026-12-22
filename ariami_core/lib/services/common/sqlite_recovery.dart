import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import '../../utils/atomic_file_write.dart';

const List<String> sqliteSidecarSuffixes = <String>[
  '-wal',
  '-shm',
  '-journal',
];

typedef SqliteOpenResult = ({
  Database database,
  bool recoveredFromBackup,
  bool recreatedFromCorruption,
  String? quarantinedPath,
});

/// Opens [databasePath] with WAL + busy_timeout pragmas, verifies integrity
/// via `PRAGMA quick_check(1)`, and runs [onOpen].
///
/// On SQLite corruption/IO/format errors (not programming errors like
/// [StateError]), optionally restores from `$databasePath.bak` and/or
/// quarantines the corrupt files and recreates a fresh database.
SqliteOpenResult openSqliteWithRecovery(
  String databasePath, {
  required void Function(Database db) onOpen,
  void Function(Database db)? configurePragmas,
  bool allowBackupRestore = false,
  bool recreateOnCorruption = false,
}) {
  final parent = File(databasePath).parent;
  if (!parent.existsSync()) {
    parent.createSync(recursive: true);
  }

  Database openAndCheck() {
    final db = sqlite3.open(databasePath);
    try {
      db.execute('PRAGMA busy_timeout=5000;');
      db.execute('PRAGMA journal_mode=WAL;');
      db.execute('PRAGMA synchronous=NORMAL;');
      configurePragmas?.call(db);

      final rows = db.select('PRAGMA quick_check(1);');
      final status = rows.isEmpty
          ? null
          : rows.first.values.first?.toString().toLowerCase();
      if (status != 'ok') {
        throw _SqliteIntegrityException('PRAGMA quick_check failed: $status');
      }

      onOpen(db);
      return db;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  try {
    final db = openAndCheck();
    return (
      database: db,
      recoveredFromBackup: false,
      recreatedFromCorruption: false,
      quarantinedPath: null,
    );
  } catch (error) {
    if (!_isRecoverableSqliteError(error)) rethrow;

    String? quarantinedPath;
    if (allowBackupRestore) {
      final backupFile = File('$databasePath.bak');
      if (backupFile.existsSync()) {
        quarantinedPath = quarantineFileSync(
          databasePath,
          sidecarSuffixes: sqliteSidecarSuffixes,
        );
        _deleteLeftoverSidecars(databasePath);
        backupFile.copySync(databasePath);
        try {
          final db = openAndCheck();
          print('[SqliteRecovery] Restored $databasePath from backup');
          return (
            database: db,
            recoveredFromBackup: true,
            recreatedFromCorruption: false,
            quarantinedPath: quarantinedPath,
          );
        } catch (backupError) {
          if (!_isRecoverableSqliteError(backupError)) rethrow;
          quarantineFileSync(backupFile.path);
          _deleteFileAndSidecars(databasePath);
        }
      }
    }

    if (recreateOnCorruption) {
      quarantinedPath ??= quarantineFileSync(
        databasePath,
        sidecarSuffixes: sqliteSidecarSuffixes,
      );
      _deleteFileAndSidecars(databasePath);
      final db = openAndCheck();
      print(
        '[SqliteRecovery] Recreated $databasePath after corruption '
        '(quarantined: $quarantinedPath)',
      );
      return (
        database: db,
        recoveredFromBackup: false,
        recreatedFromCorruption: true,
        quarantinedPath: quarantinedPath,
      );
    }

    rethrow;
  }
}

/// Writes a consistent online snapshot of [db] via `VACUUM INTO` and atomically
/// renames it to `$dbPath.bak`. Best-effort; never throws.
bool backupSqliteDatabase(Database db, String dbPath) {
  final bakPath = '$dbPath.bak';
  final tmpPath =
      '$bakPath.tmp.$pid.${DateTime.now().microsecondsSinceEpoch}';
  try {
    db.execute('VACUUM INTO ?;', <Object?>[tmpPath]);
    File(tmpPath).renameSync(bakPath);
    return true;
  } catch (e) {
    try {
      final tmp = File(tmpPath);
      if (tmp.existsSync()) tmp.deleteSync();
    } catch (_) {}
    print('[SqliteRecovery] Backup failed for $dbPath: $e');
    return false;
  }
}

bool _isRecoverableSqliteError(Object error) {
  if (error is _SqliteIntegrityException) return true;
  if (error is! SqliteException) return false;

  const recoverableCodes = <int>{
    10, // SQLITE_IOERR
    11, // SQLITE_CORRUPT
    24, // SQLITE_FORMAT
    26, // SQLITE_NOTADB
  };
  final primaryCode = error.extendedResultCode & 0xFF;
  if (recoverableCodes.contains(primaryCode)) return true;

  final message = error.message.toLowerCase();
  return message.contains('malformed') ||
      message.contains('not a database') ||
      message.contains('disk i/o error');
}

void _deleteLeftoverSidecars(String databasePath) {
  for (final suffix in sqliteSidecarSuffixes) {
    final file = File('$databasePath$suffix');
    if (file.existsSync()) {
      try {
        file.deleteSync();
      } catch (_) {}
    }
  }
}

void _deleteFileAndSidecars(String databasePath) {
  final mainFile = File(databasePath);
  if (mainFile.existsSync()) {
    try {
      mainFile.deleteSync();
    } catch (_) {}
  }
  _deleteLeftoverSidecars(databasePath);
}

class _SqliteIntegrityException implements Exception {
  _SqliteIntegrityException(this.message);
  final String message;

  @override
  String toString() => message;
}
