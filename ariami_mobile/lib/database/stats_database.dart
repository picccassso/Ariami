import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/song_stats.dart';

class StatsDatabase {
  static const _databaseName = 'streaming_stats.db';
  static const _databaseVersion = 2;
  static const _tableName = 'song_stats';

  Database? _database;

  Future<Database> get database async => _database ??= await openDatabase(
        join(await getDatabasesPath(), _databaseName),
        version: _databaseVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      );

  static Future<StatsDatabase> create() async {
    final db = StatsDatabase();
    await db.database;
    return db;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $_tableName (
        song_id TEXT PRIMARY KEY,
        song_title TEXT,
        song_artist TEXT,
        play_count INTEGER NOT NULL DEFAULT 0,
        total_seconds INTEGER NOT NULL DEFAULT 0,
        first_played INTEGER,
        last_played INTEGER,
        album_id TEXT,
        album TEXT,
        album_artist TEXT
      )
    ''');
    await db.execute(
      'CREATE INDEX idx_play_count ON $_tableName (play_count DESC)',
    );
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      for (final col in const ['album_id', 'album', 'album_artist']) {
        await db.execute('ALTER TABLE $_tableName ADD COLUMN $col TEXT');
      }
    }
  }

  Future<void> saveAllStats(List<SongStats> statsList) async {
    final db = await database;
    try {
      await db.transaction((txn) async {
        final batch = txn.batch();
        for (final s in statsList) {
          batch.insert(
            _tableName,
            {
              'song_id': s.songId,
              'song_title': s.songTitle,
              'song_artist': s.songArtist,
              'play_count': s.playCount,
              'total_seconds': s.totalTime.inSeconds,
              'first_played': s.firstPlayed?.millisecondsSinceEpoch,
              'last_played': s.lastPlayed?.millisecondsSinceEpoch,
              'album_id': s.albumId,
              'album': s.album,
              'album_artist': s.albumArtist,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        await batch.commit(noResult: true);
      });
    } catch (e) {
      debugPrint('Error saving all stats: $e');
    }
  }

  Future<SongStats?> getSongStats(String songId) async {
    try {
      final rows = await (await database).query(
        _tableName,
        where: 'song_id = ?',
        whereArgs: [songId],
        limit: 1,
      );
      return rows.isEmpty ? null : _songStatsFromMap(rows.first);
    } catch (e) {
      debugPrint('Error getting song stats: $e');
      return null;
    }
  }

  Future<List<SongStats>> _queryStats({int? limit}) async {
    try {
      final rows = await (await database).query(
        _tableName,
        where: 'play_count > 0',
        orderBy: 'play_count DESC',
        limit: limit,
      );
      return rows.map(_songStatsFromMap).toList();
    } catch (e) {
      debugPrint('Error getting stats: $e');
      return [];
    }
  }

  Future<List<SongStats>> getAllStats() => _queryStats();
  Future<List<SongStats>> getTopSongs({int limit = 20}) =>
      _queryStats(limit: limit);

  Future<({int totalSongsPlayed, Duration totalTimeStreamed})>
      getTotalStats() async {
    try {
      final result = await (await database).rawQuery('''
        SELECT COUNT(*) as song_count, SUM(total_seconds) as total_seconds
        FROM $_tableName
        WHERE play_count > 0
      ''');
      if (result.isEmpty) {
        return (totalSongsPlayed: 0, totalTimeStreamed: Duration.zero);
      }
      final row = result.first;
      return (
        totalSongsPlayed: row['song_count'] as int? ?? 0,
        totalTimeStreamed: Duration(seconds: row['total_seconds'] as int? ?? 0),
      );
    } catch (e) {
      debugPrint('Error getting total stats: $e');
      return (totalSongsPlayed: 0, totalTimeStreamed: Duration.zero);
    }
  }

  Future<void> resetAllStats() async {
    try {
      await (await database).delete(_tableName);
    } catch (e) {
      debugPrint('Error resetting all stats: $e');
    }
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }

  SongStats _songStatsFromMap(Map<String, dynamic> map) => SongStats(
        songId: map['song_id'] as String,
        playCount: map['play_count'] as int? ?? 0,
        totalTime: Duration(seconds: map['total_seconds'] as int? ?? 0),
        firstPlayed: map['first_played'] != null
            ? DateTime.fromMillisecondsSinceEpoch(map['first_played'] as int)
            : null,
        lastPlayed: map['last_played'] != null
            ? DateTime.fromMillisecondsSinceEpoch(map['last_played'] as int)
            : null,
        songTitle: map['song_title'] as String?,
        songArtist: map['song_artist'] as String?,
        albumId: map['album_id'] as String?,
        album: map['album'] as String?,
        albumArtist: map['album_artist'] as String?,
      );
}
