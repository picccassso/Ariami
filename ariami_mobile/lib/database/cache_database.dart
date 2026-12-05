import 'dart:convert';

import 'package:path/path.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../models/cache_entry.dart';

class CacheDatabase {
  static const _cacheEntriesKey = 'cache_entries';
  static const _sqliteMigrationKey = 'cache_entries_sqlite_migrated_v1';
  static const _sqliteMigrationVersionKey =
      'cache_entries_sqlite_migration_version';
  static const _currentSqliteMigrationVersion = 2;
  static const _cacheLimitKey = 'cache_limit_mb';
  static const _cacheEnabledKey = 'cache_enabled';
  static const _databaseName = 'cache_metadata.db';
  static const _databaseVersion = 2;
  static const _entriesTable = 'cache_entries';

  final SharedPreferences _prefs;
  Database? _database;

  CacheDatabase._(this._prefs);

  static Future<CacheDatabase> create() async {
    final database = CacheDatabase._(await SharedPreferences.getInstance());
    await database._ensureDatabase();
    return database;
  }

  Future<Database> _ensureDatabase() async {
    if (_database != null) return _database!;
    final db = await openDatabase(
      join(await getDatabasesPath(), _databaseName),
      version: _databaseVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    await _migrateFromSharedPreferencesIfNeeded(db);
    return _database = db;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $_entriesTable (
        id TEXT NOT NULL,
        type TEXT NOT NULL,
        path TEXT NOT NULL,
        size INTEGER NOT NULL,
        last_accessed TEXT NOT NULL,
        created_at TEXT NOT NULL,
        etag TEXT,
        PRIMARY KEY (id, type)
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_cache_entries_type ON $_entriesTable(type)');
    await db.execute(
      'CREATE INDEX idx_cache_entries_last_accessed ON $_entriesTable(last_accessed)',
    );
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('ALTER TABLE $_entriesTable ADD COLUMN etag TEXT');
    }
  }

  Future<void> _migrateFromSharedPreferencesIfNeeded(Database db) async {
    final legacyMigrated = _prefs.getBool(_sqliteMigrationKey) == true;
    final migrationVersion =
        _prefs.getInt(_sqliteMigrationVersionKey) ?? (legacyMigrated ? 1 : 0);
    final legacyJsonList = _prefs.getStringList(_cacheEntriesKey) ?? const [];
    if (migrationVersion >= _currentSqliteMigrationVersion &&
        legacyJsonList.isEmpty) {
      return;
    }

    if (legacyJsonList.isNotEmpty) {
      await db.transaction((txn) async {
        for (final json in legacyJsonList) {
          try {
            final entry = CacheEntry.fromJson(
              jsonDecode(json) as Map<String, dynamic>,
            );
            await txn.insert(
              _entriesTable,
              _entryToRow(entry),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          } catch (_) {}
        }
      });
    }

    await _prefs.remove(_cacheEntriesKey);
    await _prefs.setBool(_sqliteMigrationKey, true);
    await _prefs.setInt(
      _sqliteMigrationVersionKey,
      _currentSqliteMigrationVersion,
    );
  }

  Map<String, Object?> _entryToRow(CacheEntry entry) => {
        'id': entry.id,
        'type': entry.type.toString(),
        'path': entry.path,
        'size': entry.size,
        'last_accessed': entry.lastAccessed.toIso8601String(),
        'created_at': entry.createdAt.toIso8601String(),
        'etag': entry.etag,
      };

  CacheEntry _entryFromRow(Map<String, Object?> row) => CacheEntry(
        id: row['id'] as String,
        type: CacheType.values.firstWhere(
          (t) => t.toString() == row['type'],
          orElse: () => CacheType.artwork,
        ),
        path: row['path'] as String,
        size: row['size'] as int? ?? 0,
        lastAccessed: DateTime.parse(row['last_accessed'] as String),
        createdAt: DateTime.parse(row['created_at'] as String),
        etag: row['etag'] as String?,
      );

  Future<List<CacheEntry>> loadCacheEntries() async {
    final rows =
        await (await _ensureDatabase()).query(_entriesTable, orderBy: 'id ASC');
    return rows.map(_entryFromRow).toList();
  }

  Future<CacheEntry?> getCacheEntry(String id, CacheType type) async {
    final rows = await (await _ensureDatabase()).query(
      _entriesTable,
      where: 'id = ? AND type = ?',
      whereArgs: [id, type.toString()],
      limit: 1,
    );
    return rows.isEmpty ? null : _entryFromRow(rows.first);
  }

  Future<void> upsertCacheEntry(CacheEntry entry) async {
    await (await _ensureDatabase()).insert(
      _entriesTable,
      _entryToRow(entry),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeCacheEntry(String id, CacheType type) async {
    await (await _ensureDatabase()).delete(
      _entriesTable,
      where: 'id = ? AND type = ?',
      whereArgs: [id, type.toString()],
    );
  }

  Future<void> touchCacheEntry(String id, CacheType type) async {
    await (await _ensureDatabase()).update(
      _entriesTable,
      {'last_accessed': DateTime.now().toIso8601String()},
      where: 'id = ? AND type = ?',
      whereArgs: [id, type.toString()],
    );
  }

  Future<List<CacheEntry>> getEntriesByType(CacheType type) async {
    final rows = await (await _ensureDatabase()).query(
      _entriesTable,
      where: 'type = ?',
      whereArgs: [type.toString()],
      orderBy: 'last_accessed ASC',
    );
    return rows.map(_entryFromRow).toList();
  }

  Future<void> clearAllCacheEntries() async {
    await (await _ensureDatabase()).delete(_entriesTable);
    await _prefs.remove(_cacheEntriesKey);
  }

  Future<void> clearEntriesByType(CacheType type) async {
    await (await _ensureDatabase()).delete(
      _entriesTable,
      where: 'type = ?',
      whereArgs: [type.toString()],
    );
  }

  Future<int> _aggregate(String expr, {CacheType? type}) async {
    final db = await _ensureDatabase();
    final where = type != null ? ' WHERE type = ?' : '';
    final rows = await db.rawQuery(
      'SELECT $expr AS value FROM $_entriesTable$where',
      type != null ? [type.toString()] : null,
    );
    return (rows.first['value'] as int?) ?? 0;
  }

  Future<int> getTotalCacheSize() => _aggregate('COALESCE(SUM(size), 0)');
  Future<int> getCacheSizeByType(CacheType type) =>
      _aggregate('COALESCE(SUM(size), 0)', type: type);
  Future<double> getTotalCacheSizeMB() async =>
      (await getTotalCacheSize()) / (1024 * 1024);
  Future<int> getCacheCount() => _aggregate('COUNT(*)');
  Future<int> getCacheCountByType(CacheType type) =>
      _aggregate('COUNT(*)', type: type);

  Future<void> setCacheLimit(int limitMB) =>
      _prefs.setInt(_cacheLimitKey, limitMB);
  int getCacheLimit() => _prefs.getInt(_cacheLimitKey) ?? 500;
  int getCacheLimitBytes() => getCacheLimit() * 1024 * 1024;
  Future<void> setCacheEnabled(bool enabled) =>
      _prefs.setBool(_cacheEnabledKey, enabled);
  bool isCacheEnabled() => _prefs.getBool(_cacheEnabledKey) ?? true;
  Future<bool> isCached(String id, CacheType type) async =>
      await getCacheEntry(id, type) != null;

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
