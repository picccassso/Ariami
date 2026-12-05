import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

part 'library_sync_database_models.dart';
part 'library_sync_database_reads.dart';
part 'library_sync_database_schema.dart';
part 'library_sync_database_writes.dart';

class LibrarySyncDatabase with _LibrarySyncReads, _LibrarySyncWrites {
  static const _databaseName = 'library_sync.db';
  static const _databaseVersion = 10;

  static const _albumsTable = 'albums';
  static const _songsTable = 'songs';
  static const _playlistsTable = 'playlists';
  static const _playlistSongsTable = 'playlist_songs';
  static const _syncStateTable = 'sync_state';
  static const _bootstrapAlbumsTable = 'bootstrap_staging_albums';
  static const _bootstrapSongsTable = 'bootstrap_staging_songs';
  static const _bootstrapPlaylistsTable = 'bootstrap_staging_playlists';
  static const _bootstrapPlaylistSongsTable = 'bootstrap_staging_playlist_songs';

  Database? _database;

  @override
  Future<Database> get database async => _database ??= await openDatabase(
        join(await getDatabasesPath(), _databaseName),
        version: _databaseVersion,
        onCreate: _createLibrarySyncSchema,
        onUpgrade: _upgradeLibrarySyncSchema,
      );

  static Future<LibrarySyncDatabase> create() async {
    final db = LibrarySyncDatabase();
    await db.database;
    return db;
  }

  Future<void> runInTransaction(
    Future<void> Function(Transaction txn) action,
  ) async =>
      (await database).transaction(action);

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
