import 'dart:convert';

import 'package:path/path.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../models/download_task.dart';

class DownloadDatabase {
  static const _downloadQueueKey = 'download_queue';
  static const _autoResumeKey = 'download_auto_resume_interrupted_on_launch';
  static const _sqliteMigrationKey = 'download_queue_sqlite_migrated_v1';
  static const _databaseName = 'downloads.db';
  static const _databaseVersion = 5;
  static const _tasksTable = 'download_tasks';

  final SharedPreferences _prefs;
  Database? _database;

  DownloadDatabase._(this._prefs);

  static Future<DownloadDatabase> create() async {
    final database = DownloadDatabase._(await SharedPreferences.getInstance());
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
      CREATE TABLE $_tasksTable (
        id TEXT PRIMARY KEY,
        song_id TEXT NOT NULL,
        server_id TEXT,
        user_id TEXT,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        genre TEXT,
        album_id TEXT,
        album_name TEXT,
        album_artist TEXT,
        album_art TEXT NOT NULL,
        download_url TEXT NOT NULL,
        download_quality TEXT NOT NULL,
        download_original INTEGER NOT NULL DEFAULT 0,
        download_file_extension TEXT NOT NULL DEFAULT 'mp3',
        duration INTEGER NOT NULL DEFAULT 0,
        track_number INTEGER,
        status TEXT NOT NULL DEFAULT 'DownloadStatus.pending',
        progress REAL NOT NULL DEFAULT 0.0,
        bytes_downloaded INTEGER NOT NULL DEFAULT 0,
        total_bytes INTEGER NOT NULL DEFAULT 0,
        error_message TEXT,
        retry_count INTEGER NOT NULL DEFAULT 0,
        native_backend TEXT,
        native_task_id TEXT,
        download_etag TEXT
      )
    ''');
    await db.execute(
        'CREATE INDEX idx_download_tasks_status ON $_tasksTable(status)');
    await db.execute(
      'CREATE INDEX idx_download_tasks_server_user ON $_tasksTable(server_id, user_id)',
    );
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    const migrations = [
      (2, 'ALTER TABLE $_tasksTable ADD COLUMN native_backend TEXT'),
      (2, 'ALTER TABLE $_tasksTable ADD COLUMN native_task_id TEXT'),
      (3, 'ALTER TABLE $_tasksTable ADD COLUMN download_etag TEXT'),
      (4, 'ALTER TABLE $_tasksTable ADD COLUMN genre TEXT'),
      (
        5,
        "ALTER TABLE $_tasksTable ADD COLUMN download_file_extension TEXT NOT NULL DEFAULT 'mp3'"
      ),
    ];
    for (final (version, sql) in migrations) {
      if (oldVersion < version) await db.execute(sql);
    }
  }

  Future<void> _migrateFromSharedPreferencesIfNeeded(Database db) async {
    if (_prefs.getBool(_sqliteMigrationKey) == true) return;

    final existing = Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM $_tasksTable'),
        ) ??
        0;
    final legacyJsonList =
        existing == 0 ? (_prefs.getStringList(_downloadQueueKey) ?? const []) : const <String>[];
    if (legacyJsonList.isNotEmpty) {
      await db.transaction((txn) async {
        for (final json in legacyJsonList) {
          try {
            final task = DownloadTask.fromJson(
              jsonDecode(json) as Map<String, dynamic>,
            );
            await txn.insert(
              _tasksTable,
              _taskToRow(task),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          } catch (_) {}
        }
      });
    }

    await _prefs.remove(_downloadQueueKey);
    await _prefs.setBool(_sqliteMigrationKey, true);
  }

  Map<String, Object?> _taskToRow(DownloadTask task) => {
        'id': task.id,
        'song_id': task.songId,
        'server_id': task.serverId,
        'user_id': task.userId,
        'title': task.title,
        'artist': task.artist,
        'genre': task.genre,
        'album_id': task.albumId,
        'album_name': task.albumName,
        'album_artist': task.albumArtist,
        'album_art': task.albumArt,
        'download_url': task.downloadUrl,
        'download_quality': task.downloadQuality.name,
        'download_original': task.downloadOriginal ? 1 : 0,
        'download_file_extension': task.downloadFileExtension,
        'duration': task.duration,
        'track_number': task.trackNumber,
        'status': task.status.toString(),
        'progress': task.progress,
        'bytes_downloaded': task.bytesDownloaded,
        'total_bytes': task.totalBytes,
        'error_message': task.errorMessage,
        'retry_count': task.retryCount,
        'native_backend': task.nativeBackend,
        'native_task_id': task.nativeTaskId,
        'download_etag': task.downloadEtag,
      };

  DownloadTask _taskFromRow(Map<String, Object?> row) => DownloadTask.fromJson({
        'id': row['id'] as String,
        'songId': row['song_id'] as String,
        'serverId': row['server_id'] as String?,
        'userId': row['user_id'] as String?,
        'title': row['title'] as String,
        'artist': row['artist'] as String,
        'genre': row['genre'] as String?,
        'albumId': row['album_id'] as String?,
        'albumName': row['album_name'] as String?,
        'albumArtist': row['album_artist'] as String?,
        'albumArt': row['album_art'] as String,
        'downloadUrl': row['download_url'] as String,
        'downloadQuality': row['download_quality'] as String,
        'downloadOriginal': (row['download_original'] as int? ?? 0) == 1,
        'downloadFileExtension':
            row['download_file_extension'] as String? ?? 'mp3',
        'duration': row['duration'] as int? ?? 0,
        'trackNumber': row['track_number'] as int?,
        'status': row['status'] as String? ?? 'DownloadStatus.pending',
        'progress': (row['progress'] as num?)?.toDouble() ?? 0.0,
        'bytesDownloaded': row['bytes_downloaded'] as int? ?? 0,
        'totalBytes': row['total_bytes'] as int? ?? 0,
        'errorMessage': row['error_message'] as String?,
        'retryCount': row['retry_count'] as int? ?? 0,
        'nativeBackend': row['native_backend'] as String?,
        'nativeTaskId': row['native_task_id'] as String?,
        'downloadEtag': row['download_etag'] as String?,
      });

  Future<List<DownloadTask>> loadDownloadQueue() async {
    final rows =
        await (await _ensureDatabase()).query(_tasksTable, orderBy: 'id ASC');
    return rows.map(_taskFromRow).toList();
  }

  Future<void> upsertTask(DownloadTask task) async {
    await (await _ensureDatabase()).insert(
      _tasksTable,
      _taskToRow(task),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> applyTaskChanges({
    required List<DownloadTask> upserts,
    required List<String> deletedIds,
  }) async {
    if (upserts.isEmpty && deletedIds.isEmpty) return;
    final batch = (await _ensureDatabase()).batch();
    for (final task in upserts) {
      batch.insert(
        _tasksTable,
        _taskToRow(task),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    for (final id in deletedIds) {
      batch.delete(_tasksTable, where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  }

  Future<void> clearDownloadQueue() async {
    await (await _ensureDatabase()).delete(_tasksTable);
    await _prefs.remove(_downloadQueueKey);
  }

  Future<void> clearAllDownloads() => clearDownloadQueue();

  Future<void> setWifiOnly(bool wifiOnly) =>
      _prefs.setBool('download_wifi_only', wifiOnly);
  bool getWifiOnly() => _prefs.getBool('download_wifi_only') ?? true;

  Future<void> setAutoDownloadFavorites(bool auto) =>
      _prefs.setBool('download_auto_favorites', auto);
  bool getAutoDownloadFavorites() =>
      _prefs.getBool('download_auto_favorites') ?? false;

  Future<void> setStorageLimit(int? limitMB) => limitMB == null
      ? _prefs.remove('download_storage_limit')
      : _prefs.setInt('download_storage_limit', limitMB);
  int? getStorageLimit() => _prefs.getInt('download_storage_limit');

  Future<void> setCoolerDownloads(bool enabled) =>
      _prefs.setBool('download_cooler_mode', enabled);
  bool getCoolerDownloads() => _prefs.getBool('download_cooler_mode') ?? false;

  Future<void> setAutoResumeInterruptedOnLaunch(bool enabled) =>
      _prefs.setBool(_autoResumeKey, enabled);
  bool getAutoResumeInterruptedOnLaunch() =>
      _prefs.getBool(_autoResumeKey) ?? false;
}
