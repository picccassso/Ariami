import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import '../../database/library_sync_database.dart';
import '../../models/api_models.dart';
import 'library_genre_index.dart';

class LibraryRepositoryBundle {
  const LibraryRepositoryBundle({
    required this.albums,
    required this.songs,
    required this.serverPlaylists,
    this.genreIndex = LibraryGenreIndex.empty,
  });

  final List<AlbumModel> albums;
  final List<SongModel> songs;
  final List<ServerPlaylist> serverPlaylists;
  final LibraryGenreIndex genreIndex;
}

class LibrarySearchCatalog {
  const LibrarySearchCatalog({required this.albums, required this.songs});

  final List<AlbumModel> albums;
  final List<SongModel> songs;
}

class LibraryRepository {
  LibraryRepository({LibrarySyncDatabase? database})
      : _databaseFuture = database != null
            ? Future<LibrarySyncDatabase>.value(database)
            : null;

  Future<LibrarySyncDatabase>? _databaseFuture;
  String? _lastBootstrapDiagnosticSignature;

  Future<LibrarySyncDatabase> get _database => _databaseFuture ??=
      Zone.root.run<Future<LibrarySyncDatabase>>(LibrarySyncDatabase.create);

  Future<LibrarySyncState> getSyncState() async =>
      (await _database).getSyncState();

  Future<String?> getBootstrapPendingReason() async =>
      (await _inspectBootstrapStatus()).reason;

  Future<bool> hasCompletedBootstrap() async {
    final status = await _inspectBootstrapStatus();
    if (status.reason != null) {
      _logBootstrapPending(
        reason: status.reason!,
        syncState: status.syncState,
        detail: status.detail,
      );
      return false;
    }

    if (_lastBootstrapDiagnosticSignature != null) {
      debugPrint(
        '[LibraryRepository] bootstrap_ready token=${status.syncState.lastAppliedToken}',
      );
      _lastBootstrapDiagnosticSignature = null;
    }
    return true;
  }

  Future<({LibrarySyncState syncState, String? reason, String detail})>
      _inspectBootstrapStatus() async {
    final db = await _database;
    final syncState = await db.getSyncState();
    if (!syncState.bootstrapComplete) {
      return (
        syncState: syncState,
        reason: 'sync_state_incomplete',
        detail: '',
      );
    }

    final albumIssues = await db.listAlbumSongCountIssues();
    if (albumIssues.isNotEmpty) {
      final detail = albumIssues
          .map((i) =>
              '${i.albumTitle}(${i.albumId}): expected=${i.expectedSongCount} actual=${i.activeSongCount}')
          .join(' | ');
      return (
        syncState: syncState,
        reason: 'album_song_count_mismatch',
        detail: detail,
      );
    }

    final playlistIssues = await db.listPlaylistMembershipBackfillIssues();
    if (playlistIssues.isNotEmpty) {
      final detail = playlistIssues
          .map((i) =>
              '${i.playlistName}(${i.playlistId}): expected=${i.expectedSongCount} actual=${i.activeSongCount}')
          .join(' | ');
      return (
        syncState: syncState,
        reason: 'playlist_membership_backfill_pending',
        detail: detail,
      );
    }

    return (syncState: syncState, reason: null, detail: '');
  }

  Future<LibraryRepositoryBundle> getLibraryBundle() async {
    final (albums, songs, serverPlaylists, genreIndex) = await (
      getAlbums(),
      getSongs(),
      getServerPlaylists(),
      getGenreIndex(),
    ).wait;
    return LibraryRepositoryBundle(
      albums: albums,
      songs: songs,
      serverPlaylists: serverPlaylists,
      genreIndex: genreIndex,
    );
  }

  Future<LibrarySearchCatalog> getSearchCatalog() async {
    final (albums, songs) = await (getAlbums(), getSongs()).wait;
    return LibrarySearchCatalog(albums: albums, songs: songs);
  }

  Future<void> resetForBootstrap() async {
    final db = await _database;
    await db.runInTransaction(
      (txn) => db.clearBootstrapStagingData(executor: txn),
    );
  }

  Future<void> applyBootstrapPage(V2BootstrapResponse page) async {
    final db = await _database;
    await db.runInTransaction((txn) async {
      await db.upsertBootstrapStagingAlbums(
        page.albums.map(_toAlbumRow).toList(),
        executor: txn,
      );
      await db.upsertBootstrapStagingSongs(
        page.songs.map(_toSongRow).toList(),
        executor: txn,
      );
      await db.upsertBootstrapStagingPlaylists(
        page.playlists.map(_toPlaylistRow).toList(),
        executor: txn,
      );
      await db.upsertBootstrapStagingPlaylistSongs(
        page.playlists.expand(_toPlaylistSongRows).toList(),
        executor: txn,
      );
    });
  }

  Future<void> completeBootstrap({required int lastAppliedToken}) async {
    final db = await _database;
    await db.runInTransaction((txn) async {
      await db.replacePrimaryWithBootstrapStaging(executor: txn);
      await db.saveSyncState(
        LibrarySyncState(
          lastAppliedToken: lastAppliedToken,
          bootstrapComplete: true,
          lastSyncEpochMs: DateTime.now().millisecondsSinceEpoch,
        ),
        executor: txn,
      );
      await db.clearBootstrapStagingData(executor: txn);
    });
  }

  Future<void> abortBootstrap() async {
    await (await _database).clearBootstrapStagingData();
  }

  Future<void> applyChangesResponse(V2ChangesResponse response) async {
    final db = await _database;
    await db.runInTransaction((txn) async {
      for (final event in response.events) {
        await _applyChangeEvent(db, txn, event);
      }
      await db.saveSyncState(
        LibrarySyncState(
          lastAppliedToken:
              response.toToken > 0 ? response.toToken : response.syncToken,
          bootstrapComplete: true,
          lastSyncEpochMs: DateTime.now().millisecondsSinceEpoch,
        ),
        executor: txn,
      );
    });
  }

  Future<void> updateSyncState({
    required int lastAppliedToken,
    required bool bootstrapComplete,
  }) async {
    await (await _database).saveSyncState(
      LibrarySyncState(
        lastAppliedToken: lastAppliedToken,
        bootstrapComplete: bootstrapComplete,
        lastSyncEpochMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<List<AlbumModel>> getAlbums() async =>
      (await (await _database).listAlbums()).map(_fromAlbumRow).toList();

  Future<AlbumModel?> getAlbumById(String albumId) async {
    final row = await (await _database).getAlbumById(albumId);
    return row == null ? null : _fromAlbumRow(row);
  }

  Future<List<SongModel>> getSongs() async =>
      (await (await _database).listSongs()).map(_fromSongRow).toList();

  Future<SongModel?> getSongById(String songId) async {
    final row = await (await _database).getSongById(songId);
    return row == null ? null : _fromSongRow(row);
  }

  Future<List<SongModel>> getSongsByAlbumId(String albumId) async =>
      (await (await _database).listSongsByAlbumId(albumId))
          .map(_fromSongRow)
          .toList();

  Future<LibraryGenreIndex> getGenreIndex() async {
    final rows = await (await _database).listAlbumGenres();
    return LibraryGenreIndex.build(
      rows.map((r) => LibraryGenreSource(albumId: r.albumId, genre: r.genre)),
    );
  }

  Future<List<ServerPlaylist>> getServerPlaylists() async {
    final db = await _database;
    final playlistRows = await db.listPlaylists();
    return [
      for (final row in playlistRows)
        ServerPlaylist(
          id: row.id,
          name: row.name,
          songIds: (await db.listPlaylistSongs(row.id))
              .map((s) => s.songId)
              .toList(),
          songCount: row.songCount,
        ),
    ];
  }

  Future<void> close() async => (await _database).close();

  void _logBootstrapPending({
    required String reason,
    required LibrarySyncState syncState,
    String detail = '',
  }) {
    final signature =
        '$reason::${syncState.lastAppliedToken}::${syncState.bootstrapComplete}::$detail';
    if (_lastBootstrapDiagnosticSignature == signature) return;
    _lastBootstrapDiagnosticSignature = signature;
    debugPrint(
      '[LibraryRepository][hasCompletedBootstrap] pending reason=$reason '
      'token=${syncState.lastAppliedToken} '
      'bootstrapComplete=${syncState.bootstrapComplete} '
      'lastSyncEpochMs=${syncState.lastSyncEpochMs}'
      '${detail.isEmpty ? '' : ' issues=$detail'}',
    );
  }

  Future<void> _applyChangeEvent(
    LibrarySyncDatabase db,
    DatabaseExecutor executor,
    V2ChangeEvent event,
  ) async {
    if (event.op == V2ChangeOp.delete) {
      await _applyDeleteEvent(db, executor, event);
    } else if (event.op == V2ChangeOp.upsert) {
      await _applyUpsertEvent(db, executor, event);
    }
  }

  Future<void> _applyDeleteEvent(
    LibrarySyncDatabase db,
    DatabaseExecutor executor,
    V2ChangeEvent event,
  ) async {
    switch (event.entityType) {
      case V2EntityType.album:
        await db.softDeleteAlbum(event.entityId, executor: executor);
      case V2EntityType.song:
        await db.softDeleteSong(event.entityId, executor: executor);
      case V2EntityType.playlist:
        await db.softDeletePlaylist(event.entityId, executor: executor);
      case V2EntityType.playlistSong:
        final id = _playlistSongIdentity(event);
        if (id == null) return;
        if (id.position != null) {
          await db.softDeletePlaylistSong(
            id.playlistId,
            id.position!,
            executor: executor,
          );
        } else if (id.songId != null) {
          await db.softDeletePlaylistSongsBySongId(
            id.playlistId,
            id.songId!,
            executor: executor,
          );
        }
      default:
        return;
    }
  }

  Future<void> _applyUpsertEvent(
    LibrarySyncDatabase db,
    DatabaseExecutor executor,
    V2ChangeEvent event,
  ) async {
    final payload = event.payload;
    if (payload == null) return;

    switch (event.entityType) {
      case V2EntityType.album:
        await db.upsertAlbums(
          [_toAlbumRow(AlbumModel.fromJson(payload))],
          executor: executor,
        );
      case V2EntityType.song:
        await db.upsertSongs(
          [_toSongRow(SongModel.fromJson(payload))],
          executor: executor,
        );
      case V2EntityType.playlist:
        final playlist = V2PlaylistModel.fromJson(payload);
        await db.upsertPlaylists([_toPlaylistRow(playlist)], executor: executor);
        if (playlist.songIds.isNotEmpty || playlist.songCount == 0) {
          await db.replacePlaylistSongs(
            playlist.id,
            _toPlaylistSongRows(playlist),
            executor: executor,
          );
        }
      case V2EntityType.playlistSong:
        final id = _playlistSongIdentity(event);
        if (id == null || id.songId == null || id.position == null) return;
        await db.upsertPlaylistSongs(
          [
            LibraryPlaylistSongRow(
              playlistId: id.playlistId,
              songId: id.songId!,
              position: id.position!,
            ),
          ],
          executor: executor,
        );
      default:
        return;
    }
  }

  static LibraryAlbumRow _toAlbumRow(AlbumModel a) => LibraryAlbumRow(
        id: a.id,
        title: a.title,
        artist: a.artist,
        coverArt: a.coverArt,
        songCount: a.songCount,
        duration: a.duration,
      );

  static AlbumModel _fromAlbumRow(LibraryAlbumRow r) => AlbumModel(
        id: r.id,
        title: r.title,
        artist: r.artist,
        coverArt: r.coverArt,
        songCount: r.songCount,
        duration: r.duration,
        createdAt: r.createdAt,
        modifiedAt: r.modifiedAt,
      );

  static LibrarySongRow _toSongRow(SongModel s) => LibrarySongRow(
        id: s.id,
        title: s.title,
        artist: s.artist,
        genre: s.genre,
        albumId: s.albumId,
        duration: s.duration,
        trackNumber: s.trackNumber,
        hasLyrics: s.hasLyrics,
        isInstrumental: s.isInstrumental,
        lyrics: s.lyrics,
      );

  static SongModel _fromSongRow(LibrarySongRow r) => SongModel(
        id: r.id,
        title: r.title,
        artist: r.artist,
        genre: r.genre,
        albumId: r.albumId,
        duration: r.duration,
        trackNumber: r.trackNumber,
        hasLyrics: r.hasLyrics,
        isInstrumental: r.isInstrumental,
        lyrics: r.lyrics,
      );

  static LibraryPlaylistRow _toPlaylistRow(V2PlaylistModel p) =>
      LibraryPlaylistRow(
        id: p.id,
        name: p.name,
        songCount: p.songCount,
        duration: p.duration,
      );

  static Iterable<LibraryPlaylistSongRow> _toPlaylistSongRows(
    V2PlaylistModel p,
  ) =>
      p.songIds.asMap().entries.map(
            (e) => LibraryPlaylistSongRow(
              playlistId: p.id,
              songId: e.value,
              position: e.key,
            ),
          );

  ({String playlistId, String? songId, int? position})? _playlistSongIdentity(
    V2ChangeEvent event,
  ) {
    final payload = event.payload;
    final playlistId =
        _nonEmptyString(payload?['playlistId'] ?? payload?['playlist_id']);
    final songId = _nonEmptyString(payload?['songId'] ?? payload?['song_id']);
    final position = _toNullableInt(
      payload?['position'] ?? payload?['itemOrder'] ?? payload?['item_order'],
    );
    if (playlistId != null && (songId != null || position != null)) {
      return (playlistId: playlistId, songId: songId, position: position);
    }

    final sep = event.entityId.indexOf(':');
    if (sep <= 0 || sep >= event.entityId.length - 1) return null;
    final suffix = event.entityId.substring(sep + 1);
    final parsedPosition = int.tryParse(suffix);
    return (
      playlistId: event.entityId.substring(0, sep),
      songId: parsedPosition == null ? _nonEmptyString(suffix) : null,
      position: parsedPosition,
    );
  }

  static int? _toNullableInt(dynamic v) => switch (v) {
        int i => i,
        num n => n.toInt(),
        String s => int.tryParse(s),
        _ => null,
      };

  static String? _nonEmptyString(dynamic v) =>
      v is String && v.isNotEmpty ? v : null;
}
