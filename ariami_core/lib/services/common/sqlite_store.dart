import 'package:sqlite3/sqlite3.dart';

import 'sqlite_recovery.dart';

/// Shared open/close lifecycle for the account-scoped SQLite stores: parent
/// directory, WAL pragmas, corruption recovery, backup refresh, and schema.
abstract class SqliteStore {
  SqliteStore({required this.databasePath, required String storeName})
      : _storeName = storeName;

  final String databasePath;
  final String _storeName;
  Database? _database;

  bool get isInitialized => _database != null;

  Database get db {
    final database = _database;
    if (database == null) {
      throw StateError('$_storeName is not initialized');
    }
    return database;
  }

  /// Creates the store's tables and indexes on a freshly opened [database].
  void createSchema(Database database);

  void initialize() {
    if (_database != null) return;
    final result = openSqliteWithRecovery(
      databasePath,
      configurePragmas: (database) {
        database.execute('PRAGMA cache_size=-512;');
      },
      onOpen: createSchema,
      allowBackupRestore: true,
      recreateOnCorruption: true,
    );
    _database = result.database;
    if (!result.recreatedFromCorruption) {
      backupSqliteDatabase(result.database, databasePath);
    }
  }

  void close() {
    _database?.close();
    _database = null;
  }
}
