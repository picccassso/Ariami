part of 'library_sync_database.dart';

mixin _LibrarySyncReads {
  Future<Database> get database;

  Future<T?> _getById<T>(
    String table,
    String id,
    T Function(Map<String, Object?>) fromMap,
  ) async {
    final rows = await (await database).query(
      table,
      where: 'id = ? AND is_deleted = 0',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : fromMap(rows.first);
  }

  Future<List<T>> _queryList<T>(
    String table,
    T Function(Map<String, Object?>) fromMap, {
    List<String>? columns,
    String where = 'is_deleted = 0',
    List<Object?>? whereArgs,
    required String orderBy,
  }) async {
    final rows = await (await database).query(
      table,
      columns: columns,
      where: where,
      whereArgs: whereArgs,
      orderBy: orderBy,
    );
    return rows.map(fromMap).toList();
  }

  Future<LibraryAlbumRow?> getAlbumById(String id) =>
      _getById(LibrarySyncDatabase._albumsTable, id, _albumFromMap);

  Future<LibrarySongRow?> getSongById(String id) =>
      _getById(LibrarySyncDatabase._songsTable, id, _songFromMap);

  Future<List<LibraryAlbumRow>> listAlbums() => _queryList(
        LibrarySyncDatabase._albumsTable,
        _albumFromMap,
        orderBy: 'title COLLATE NOCASE ASC, id ASC',
      );

  Future<List<LibrarySongRow>> listSongs() => _queryList(
        LibrarySyncDatabase._songsTable,
        _songFromMap,
        orderBy: 'title COLLATE NOCASE ASC, id ASC',
      );

  Future<List<LibrarySongRow>> listSongsByAlbumId(String albumId) => _queryList(
        LibrarySyncDatabase._songsTable,
        _songFromMap,
        where: 'album_id = ? AND is_deleted = 0',
        whereArgs: [albumId],
        orderBy: 'track_number ASC, title COLLATE NOCASE ASC, id ASC',
      );

  Future<List<LibraryAlbumGenreRow>> listAlbumGenres() => _queryList(
        LibrarySyncDatabase._songsTable,
        (row) => LibraryAlbumGenreRow(
          albumId: row['album_id'] as String,
          genre: row['genre'] as String,
        ),
        columns: const ['album_id', 'genre'],
        where: "is_deleted = 0 AND album_id IS NOT NULL "
            "AND genre IS NOT NULL AND TRIM(genre) != ''",
        orderBy: 'album_id ASC, id ASC',
      );

  Future<List<LibraryPlaylistRow>> listPlaylists() => _queryList(
        LibrarySyncDatabase._playlistsTable,
        _playlistFromMap,
        orderBy: 'name COLLATE NOCASE ASC, id ASC',
      );

  Future<List<LibraryPlaylistSongRow>> listPlaylistSongs(String playlistId) =>
      _queryList(
        LibrarySyncDatabase._playlistSongsTable,
        _playlistSongFromMap,
        where: 'playlist_id = ? AND is_deleted = 0',
        whereArgs: [playlistId],
        orderBy: 'position ASC, song_id ASC',
      );

  Future<LibrarySyncState> getSyncState({DatabaseExecutor? executor}) async {
    final db = executor ?? await database;
    final rows = await db.query(
      LibrarySyncDatabase._syncStateTable,
      where: 'id = 1',
      limit: 1,
    );
    if (rows.isEmpty) {
      return const LibrarySyncState(
        lastAppliedToken: 0,
        bootstrapComplete: false,
        lastSyncEpochMs: 0,
      );
    }
    final row = rows.first;
    return LibrarySyncState(
      lastAppliedToken: row['last_applied_token'] as int? ?? 0,
      bootstrapComplete: (row['bootstrap_complete'] as int? ?? 0) == 1,
      lastSyncEpochMs: row['last_sync_epoch_ms'] as int? ?? 0,
    );
  }

  Future<List<AlbumSongCountIssue>> listAlbumSongCountIssues({
    int limit = 10,
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await database;
    final rows = await db.rawQuery('''
      SELECT
        albums.id AS album_id,
        albums.title AS album_title,
        albums.song_count AS expected_song_count,
        COALESCE(album_songs.active_song_count, 0) AS active_song_count
      FROM ${LibrarySyncDatabase._albumsTable} albums
      LEFT JOIN (
        SELECT album_id, COUNT(*) AS active_song_count
        FROM ${LibrarySyncDatabase._songsTable}
        WHERE is_deleted = 0 AND album_id IS NOT NULL
        GROUP BY album_id
      ) album_songs ON album_songs.album_id = albums.id
      WHERE albums.is_deleted = 0
        AND albums.song_count != COALESCE(album_songs.active_song_count, 0)
      ORDER BY albums.title COLLATE NOCASE ASC, albums.id ASC
      LIMIT ?
    ''', <Object?>[limit]);

    return rows
        .map(
          (row) => AlbumSongCountIssue(
            albumId: row['album_id'] as String,
            albumTitle: row['album_title'] as String? ?? '',
            expectedSongCount: row['expected_song_count'] as int? ?? 0,
            activeSongCount: row['active_song_count'] as int? ?? 0,
          ),
        )
        .toList();
  }

  Future<List<PlaylistMembershipBackfillIssue>>
      listPlaylistMembershipBackfillIssues({
    int limit = 10,
    DatabaseExecutor? executor,
  }) async {
    final db = executor ?? await database;
    final rows = await db.rawQuery('''
      SELECT
        playlists.id AS playlist_id,
        playlists.name AS playlist_name,
        playlists.song_count AS expected_song_count,
        COALESCE(playlist_songs.active_song_count, 0) AS active_song_count
      FROM ${LibrarySyncDatabase._playlistsTable} playlists
      LEFT JOIN (
        SELECT playlist_id, COUNT(*) AS active_song_count
        FROM ${LibrarySyncDatabase._playlistSongsTable}
        WHERE is_deleted = 0
        GROUP BY playlist_id
      ) playlist_songs ON playlist_songs.playlist_id = playlists.id
      WHERE playlists.is_deleted = 0
        AND playlists.song_count != COALESCE(playlist_songs.active_song_count, 0)
      ORDER BY playlists.name COLLATE NOCASE ASC, playlists.id ASC
      LIMIT ?
    ''', <Object?>[limit]);

    return rows
        .map(
          (row) => PlaylistMembershipBackfillIssue(
            playlistId: row['playlist_id'] as String,
            playlistName: row['playlist_name'] as String? ?? '',
            expectedSongCount: row['expected_song_count'] as int? ?? 0,
            activeSongCount: row['active_song_count'] as int? ?? 0,
          ),
        )
        .toList();
  }

  LibraryAlbumRow _albumFromMap(Map<String, Object?> row) => LibraryAlbumRow(
        id: row['id'] as String,
        title: row['title'] as String,
        artist: row['artist'] as String,
        coverArt: row['cover_art'] as String?,
        songCount: row['song_count'] as int? ?? 0,
        duration: row['duration'] as int? ?? 0,
        isDeleted: (row['is_deleted'] as int? ?? 0) == 1,
        createdAt: row['created_at'] != null
            ? DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int)
            : null,
        modifiedAt: row['modified_at'] != null
            ? DateTime.fromMillisecondsSinceEpoch(row['modified_at'] as int)
            : null,
      );

  LibrarySongRow _songFromMap(Map<String, Object?> row) => LibrarySongRow(
        id: row['id'] as String,
        title: row['title'] as String,
        artist: row['artist'] as String,
        genre: row['genre'] as String?,
        albumId: row['album_id'] as String?,
        duration: row['duration'] as int? ?? 0,
        trackNumber: row['track_number'] as int?,
        isDeleted: (row['is_deleted'] as int? ?? 0) == 1,
        hasLyrics: (row['has_lyrics'] as int? ?? 0) == 1,
        isInstrumental: (row['is_instrumental'] as int? ?? 0) == 1,
        lyrics: row['lyrics'] as String?,
      );

  LibraryPlaylistRow _playlistFromMap(Map<String, Object?> row) =>
      LibraryPlaylistRow(
        id: row['id'] as String,
        name: row['name'] as String,
        songCount: row['song_count'] as int? ?? 0,
        duration: row['duration'] as int? ?? 0,
        isDeleted: (row['is_deleted'] as int? ?? 0) == 1,
      );

  LibraryPlaylistSongRow _playlistSongFromMap(Map<String, Object?> row) =>
      LibraryPlaylistSongRow(
        playlistId: row['playlist_id'] as String,
        songId: row['song_id'] as String,
        position: row['position'] as int? ?? 0,
        isDeleted: (row['is_deleted'] as int? ?? 0) == 1,
      );
}
