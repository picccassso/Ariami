import 'package:ariami_core/services/catalog/catalog_migrations.dart';
import 'package:ariami_core/services/common/sqlite_recovery.dart';
import 'package:sqlite3/sqlite3.dart';

class CatalogDatabase {
  CatalogDatabase({required this.databasePath});

  final String databasePath;
  Database? _database;
  bool _wasRecoveredFromCorruption = false;

  bool get isInitialized => _database != null;

  bool get wasRecoveredFromCorruption => _wasRecoveredFromCorruption;

  Database get database {
    final db = _database;
    if (db == null) {
      throw StateError(
        'CatalogDatabase is not initialized. Call initialize() first.',
      );
    }

    return db;
  }

  /// Opens the database file and applies forward-only migrations.
  void initialize() {
    if (_database != null) {
      return;
    }

    _wasRecoveredFromCorruption = false;
    final result = openSqliteWithRecovery(
      databasePath,
      configurePragmas: _applyRuntimePragmas,
      onOpen: CatalogMigrations.migrate,
      recreateOnCorruption: true,
    );
    _database = result.database;
    _wasRecoveredFromCorruption = result.recreatedFromCorruption;
  }

  static void _applyRuntimePragmas(Database db) {
    db.execute('PRAGMA temp_store=MEMORY;');
    db.execute('PRAGMA cache_size=-8192;');
  }

  void close() {
    _database?.close();
    _database = null;
  }
}
