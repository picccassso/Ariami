part of 'library_sync_database.dart';

mixin _LibrarySyncWrites {
  Future<Database> get database;

  Future<void> _clearTables(
    List<String> tables, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await database;
    for (final table in tables) {
      await db.delete(table);
    }
  }

  Future<void> _upsertRows<T>(
    String table,
    Iterable<T> items,
    Map<String, Object?> Function(T) toMap, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await database;
    for (final item in items) {
      await db.insert(
        table,
        toMap(item),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<void> _softDelete(
    String table,
    String where,
    List<Object?> whereArgs, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await database;
    await db.update(table, {'is_deleted': 1}, where: where, whereArgs: whereArgs);
  }

  Future<void> clearLibraryData({DatabaseExecutor? executor}) => _clearTables(
        const [
          LibrarySyncDatabase._playlistSongsTable,
          LibrarySyncDatabase._playlistsTable,
          LibrarySyncDatabase._songsTable,
          LibrarySyncDatabase._albumsTable,
        ],
        executor: executor,
      );

  Future<void> clearBootstrapStagingData({DatabaseExecutor? executor}) =>
      _clearTables(
        const [
          LibrarySyncDatabase._bootstrapPlaylistSongsTable,
          LibrarySyncDatabase._bootstrapPlaylistsTable,
          LibrarySyncDatabase._bootstrapSongsTable,
          LibrarySyncDatabase._bootstrapAlbumsTable,
        ],
        executor: executor,
      );

  Future<void> clearAllData({DatabaseExecutor? executor}) async {
    final db = executor ?? await database;
    await clearLibraryData(executor: db);
    await clearBootstrapStagingData(executor: db);
    await db.delete(LibrarySyncDatabase._syncStateTable);
  }

  Future<void> upsertAlbums(
    Iterable<LibraryAlbumRow> albums, {
    DatabaseExecutor? executor,
  }) =>
      _upsertRows(
        LibrarySyncDatabase._albumsTable,
        albums,
        _albumToMap,
        executor: executor,
      );

  Future<void> upsertSongs(
    Iterable<LibrarySongRow> songs, {
    DatabaseExecutor? executor,
  }) =>
      _upsertRows(
        LibrarySyncDatabase._songsTable,
        songs,
        _songToMap,
        executor: executor,
      );

  Future<void> upsertPlaylists(
    Iterable<LibraryPlaylistRow> playlists, {
    DatabaseExecutor? executor,
  }) =>
      _upsertRows(
        LibrarySyncDatabase._playlistsTable,
        playlists,
        _playlistToMap,
        executor: executor,
      );

  Future<void> upsertPlaylistSongs(
    Iterable<LibraryPlaylistSongRow> playlistSongs, {
    DatabaseExecutor? executor,
  }) =>
      _upsertRows(
        LibrarySyncDatabase._playlistSongsTable,
        playlistSongs,
        _playlistSongToMap,
        executor: executor,
      );

  Future<void> upsertBootstrapStagingAlbums(
    Iterable<LibraryAlbumRow> albums, {
    DatabaseExecutor? executor,
  }) =>
      _upsertRows(
        LibrarySyncDatabase._bootstrapAlbumsTable,
        albums,
        _albumToMap,
        executor: executor,
      );

  Future<void> upsertBootstrapStagingSongs(
    Iterable<LibrarySongRow> songs, {
    DatabaseExecutor? executor,
  }) =>
      _upsertRows(
        LibrarySyncDatabase._bootstrapSongsTable,
        songs,
        _songToMap,
        executor: executor,
      );

  Future<void> upsertBootstrapStagingPlaylists(
    Iterable<LibraryPlaylistRow> playlists, {
    DatabaseExecutor? executor,
  }) =>
      _upsertRows(
        LibrarySyncDatabase._bootstrapPlaylistsTable,
        playlists,
        _playlistToMap,
        executor: executor,
      );

  Future<void> upsertBootstrapStagingPlaylistSongs(
    Iterable<LibraryPlaylistSongRow> playlistSongs, {
    DatabaseExecutor? executor,
  }) =>
      _upsertRows(
        LibrarySyncDatabase._bootstrapPlaylistSongsTable,
        playlistSongs,
        _playlistSongToMap,
        executor: executor,
      );

  Future<void> replacePrimaryWithBootstrapStaging({
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await database;
    await clearLibraryData(executor: db);

    const copies = [
      (
        LibrarySyncDatabase._albumsTable,
        LibrarySyncDatabase._bootstrapAlbumsTable,
        'id, title, artist, cover_art, song_count, duration, is_deleted',
      ),
      (
        LibrarySyncDatabase._songsTable,
        LibrarySyncDatabase._bootstrapSongsTable,
        'id, title, artist, genre, album_id, duration, track_number, is_deleted, has_lyrics, is_instrumental, lyrics',
      ),
      (
        LibrarySyncDatabase._playlistsTable,
        LibrarySyncDatabase._bootstrapPlaylistsTable,
        'id, name, song_count, duration, is_deleted',
      ),
      (
        LibrarySyncDatabase._playlistSongsTable,
        LibrarySyncDatabase._bootstrapPlaylistSongsTable,
        'playlist_id, song_id, position, is_deleted',
      ),
    ];
    for (final (target, source, cols) in copies) {
      await db.rawInsert('INSERT INTO $target ($cols) SELECT $cols FROM $source');
    }

    const activeCount = '''
      SELECT COUNT(*) FROM ${LibrarySyncDatabase._playlistSongsTable} ps
      WHERE ps.playlist_id = ${LibrarySyncDatabase._playlistsTable}.id
        AND ps.is_deleted = 0
    ''';
    await db.rawUpdate('''
      UPDATE ${LibrarySyncDatabase._playlistsTable}
      SET song_count = ($activeCount)
      WHERE is_deleted = 0 AND song_count != ($activeCount)
    ''');
  }

  Future<void> replacePlaylistSongs(
    String playlistId,
    Iterable<LibraryPlaylistSongRow> playlistSongs, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await database;
    await db.delete(
      LibrarySyncDatabase._playlistSongsTable,
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
    );
    await upsertPlaylistSongs(playlistSongs, executor: db);
  }

  Future<void> softDeleteAlbum(String id, {DatabaseExecutor? executor}) =>
      _softDelete(LibrarySyncDatabase._albumsTable, 'id = ?', [id],
          executor: executor);

  Future<void> softDeleteSong(String id, {DatabaseExecutor? executor}) =>
      _softDelete(LibrarySyncDatabase._songsTable, 'id = ?', [id],
          executor: executor);

  Future<void> softDeletePlaylist(
    String id, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await database;
    await _softDelete(LibrarySyncDatabase._playlistsTable, 'id = ?', [id],
        executor: db);
    await _softDelete(
        LibrarySyncDatabase._playlistSongsTable, 'playlist_id = ?', [id],
        executor: db);
  }

  Future<void> softDeletePlaylistSong(
    String playlistId,
    int position, {
    DatabaseExecutor? executor,
  }) =>
      _softDelete(
        LibrarySyncDatabase._playlistSongsTable,
        'playlist_id = ? AND position = ?',
        [playlistId, position],
        executor: executor,
      );

  Future<void> softDeletePlaylistSongsBySongId(
    String playlistId,
    String songId, {
    DatabaseExecutor? executor,
  }) =>
      _softDelete(
        LibrarySyncDatabase._playlistSongsTable,
        'playlist_id = ? AND song_id = ?',
        [playlistId, songId],
        executor: executor,
      );

  Future<void> saveSyncState(
    LibrarySyncState state, {
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await database;
    await db.insert(
      LibrarySyncDatabase._syncStateTable,
      {
        'id': 1,
        'last_applied_token': state.lastAppliedToken,
        'bootstrap_complete': state.bootstrapComplete ? 1 : 0,
        'last_sync_epoch_ms': state.lastSyncEpochMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Map<String, Object?> _albumToMap(LibraryAlbumRow album) => {
        'id': album.id,
        'title': album.title,
        'artist': album.artist,
        'cover_art': album.coverArt,
        'song_count': album.songCount,
        'duration': album.duration,
        'is_deleted': album.isDeleted ? 1 : 0,
        'created_at': album.createdAt?.millisecondsSinceEpoch,
        'modified_at': album.modifiedAt?.millisecondsSinceEpoch,
      };

  Map<String, Object?> _songToMap(LibrarySongRow song) => {
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        'genre': song.genre,
        'album_id': song.albumId,
        'duration': song.duration,
        'track_number': song.trackNumber,
        'is_deleted': song.isDeleted ? 1 : 0,
        'has_lyrics': song.hasLyrics ? 1 : 0,
        'is_instrumental': song.isInstrumental ? 1 : 0,
        'lyrics': song.lyrics,
      };

  Map<String, Object?> _playlistToMap(LibraryPlaylistRow playlist) => {
        'id': playlist.id,
        'name': playlist.name,
        'song_count': playlist.songCount,
        'duration': playlist.duration,
        'is_deleted': playlist.isDeleted ? 1 : 0,
      };

  Map<String, Object?> _playlistSongToMap(LibraryPlaylistSongRow item) => {
        'playlist_id': item.playlistId,
        'song_id': item.songId,
        'position': item.position,
        'is_deleted': item.isDeleted ? 1 : 0,
      };
}
