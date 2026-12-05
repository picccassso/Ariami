part of 'library_sync_database.dart';

Future<void> _createLibrarySyncSchema(Database db, int version) async {
  await _createLibraryTables(db, staging: false);
  await db.execute('''
    CREATE TABLE ${LibrarySyncDatabase._syncStateTable} (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      last_applied_token INTEGER NOT NULL DEFAULT 0,
      bootstrap_complete INTEGER NOT NULL DEFAULT 0,
      last_sync_epoch_ms INTEGER NOT NULL DEFAULT 0
    )
  ''');
  await db.insert(LibrarySyncDatabase._syncStateTable, {
    'id': 1,
    'last_applied_token': 0,
    'bootstrap_complete': 0,
    'last_sync_epoch_ms': 0,
  });

  const indexes = [
    'CREATE INDEX idx_albums_is_deleted ON ${LibrarySyncDatabase._albumsTable} (is_deleted, id)',
    'CREATE INDEX idx_songs_is_deleted ON ${LibrarySyncDatabase._songsTable} (is_deleted, id)',
    'CREATE INDEX idx_songs_album ON ${LibrarySyncDatabase._songsTable} (album_id, is_deleted, id)',
    'CREATE INDEX idx_playlists_is_deleted ON ${LibrarySyncDatabase._playlistsTable} (is_deleted, id)',
    'CREATE INDEX idx_playlist_songs_playlist ON ${LibrarySyncDatabase._playlistSongsTable} (playlist_id, is_deleted, position)',
  ];
  for (final sql in indexes) {
    await db.execute(sql);
  }
  await _createLibraryTables(db, staging: true);
}

Future<void> _upgradeLibrarySyncSchema(
  Database db,
  int oldVersion,
  int newVersion,
) async {
  if (oldVersion < 2) await _createLibraryTables(db, staging: true);
  if (oldVersion < 3) {
    for (final table in const [
      LibrarySyncDatabase._albumsTable,
      LibrarySyncDatabase._bootstrapAlbumsTable,
    ]) {
      await db.execute('ALTER TABLE $table ADD COLUMN created_at INTEGER');
      await db.execute('ALTER TABLE $table ADD COLUMN modified_at INTEGER');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
      LibrarySyncDatabase._albumsTable,
      {'created_at': now, 'modified_at': now},
    );
  }
  if (oldVersion < 4) {
    await _createPlaylistSongsTable(
      db,
      LibrarySyncDatabase._bootstrapPlaylistSongsTable,
    );
  }
  if (oldVersion < 5) {
    for (final table in const [
      LibrarySyncDatabase._playlistSongsTable,
      LibrarySyncDatabase._bootstrapPlaylistSongsTable,
    ]) {
      await _rebuildPlaylistSongTable(db, table);
    }
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_playlist_songs_playlist '
      'ON ${LibrarySyncDatabase._playlistSongsTable} '
      '(playlist_id, is_deleted, position)',
    );
  }

  const songColumns = [
    (6, 'genre', 'TEXT'),
    (7, 'has_lyrics', 'INTEGER NOT NULL DEFAULT 0'),
    (8, 'is_instrumental', 'INTEGER NOT NULL DEFAULT 0'),
    (10, 'lyrics', 'TEXT'),
  ];
  for (final (version, column, sqlType) in songColumns) {
    if (oldVersion >= version) continue;
    for (final table in const [
      LibrarySyncDatabase._songsTable,
      LibrarySyncDatabase._bootstrapSongsTable,
    ]) {
      await _addColumnIfMissing(db, table, column, sqlType);
    }
  }

  // Discard sync cursor on any schema upgrade so new fields get refetched.
  await db.insert(
    LibrarySyncDatabase._syncStateTable,
    const {
      'id': 1,
      'last_applied_token': 0,
      'bootstrap_complete': 0,
      'last_sync_epoch_ms': 0,
    },
    conflictAlgorithm: ConflictAlgorithm.replace,
  );
}

Future<void> _addColumnIfMissing(
  Database db,
  String table,
  String column,
  String sqlType,
) async {
  final columns = await db.rawQuery('PRAGMA table_info($table)');
  if (columns.isEmpty || columns.any((c) => c['name'] == column)) return;
  await db.execute('ALTER TABLE $table ADD COLUMN $column $sqlType');
}

Future<void> _createLibraryTables(Database db, {required bool staging}) async {
  final albums = staging
      ? LibrarySyncDatabase._bootstrapAlbumsTable
      : LibrarySyncDatabase._albumsTable;
  final songs = staging
      ? LibrarySyncDatabase._bootstrapSongsTable
      : LibrarySyncDatabase._songsTable;
  final playlists = staging
      ? LibrarySyncDatabase._bootstrapPlaylistsTable
      : LibrarySyncDatabase._playlistsTable;
  final playlistSongs = staging
      ? LibrarySyncDatabase._bootstrapPlaylistSongsTable
      : LibrarySyncDatabase._playlistSongsTable;

  await db.execute('''
    CREATE TABLE IF NOT EXISTS $albums (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      artist TEXT NOT NULL,
      cover_art TEXT,
      song_count INTEGER NOT NULL DEFAULT 0,
      duration INTEGER NOT NULL DEFAULT 0,
      is_deleted INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER,
      modified_at INTEGER
    )
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS $songs (
      id TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      artist TEXT NOT NULL,
      genre TEXT,
      album_id TEXT,
      duration INTEGER NOT NULL DEFAULT 0,
      track_number INTEGER,
      is_deleted INTEGER NOT NULL DEFAULT 0,
      has_lyrics INTEGER NOT NULL DEFAULT 0,
      is_instrumental INTEGER NOT NULL DEFAULT 0,
      lyrics TEXT
    )
  ''');
  await db.execute('''
    CREATE TABLE IF NOT EXISTS $playlists (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      song_count INTEGER NOT NULL DEFAULT 0,
      duration INTEGER NOT NULL DEFAULT 0,
      is_deleted INTEGER NOT NULL DEFAULT 0
    )
  ''');
  await _createPlaylistSongsTable(db, playlistSongs);
}

Future<void> _createPlaylistSongsTable(Database db, String table) =>
    db.execute('''
      CREATE TABLE IF NOT EXISTS $table (
        playlist_id TEXT NOT NULL,
        song_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (playlist_id, position)
      )
    ''');

Future<void> _rebuildPlaylistSongTable(Database db, String table) async {
  final tmp = '${table}_v5';
  await db.execute('DROP TABLE IF EXISTS $tmp');
  await _createPlaylistSongsTable(db, tmp);
  await db.execute('''
    INSERT INTO $tmp (playlist_id, song_id, position, is_deleted)
    SELECT playlist_id, song_id, position, is_deleted
    FROM $table
    ORDER BY playlist_id ASC, position ASC, song_id ASC
  ''');
  await db.execute('DROP TABLE $table');
  await db.execute('ALTER TABLE $tmp RENAME TO $table');
}
