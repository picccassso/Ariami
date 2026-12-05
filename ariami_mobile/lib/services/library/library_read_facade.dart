import 'package:flutter/foundation.dart';
import '../../models/api_models.dart';
import '../sync/library_sync_engine.dart';
import 'library_genre_index.dart';
import 'library_repository.dart';

enum LibraryReadSource { v2LocalStore }

class LibraryReadDecision {
  const LibraryReadDecision({required this.source, required this.reason});

  final LibraryReadSource source;
  final String reason;
}

class LibraryReadBundle {
  const LibraryReadBundle({
    required this.albums,
    required this.songs,
    required this.serverPlaylists,
    required this.genreIndex,
    required this.durationsReady,
    required this.source,
    required this.sourceReason,
    this.syncHealth,
    this.isPartialRead = false,
  });

  final List<AlbumModel> albums;
  final List<SongModel> songs;
  final List<ServerPlaylist> serverPlaylists;
  final LibraryGenreIndex genreIndex;
  final bool durationsReady;
  final LibraryReadSource source;
  final String sourceReason;
  final LibrarySyncHealth? syncHealth;
  final bool isPartialRead;
}

class LibraryReadFacade {
  LibraryReadFacade({
    required Object? Function() apiClientProvider,
    LibraryRepository? libraryRepository,
    Future<LibrarySyncHealth> Function()? syncHealthProvider,
    Duration bootstrapWaitTimeout = const Duration(seconds: 2),
    Duration bootstrapPollInterval = const Duration(milliseconds: 100),
  })  : _apiClientProvider = apiClientProvider,
        _libraryRepository = libraryRepository ?? LibraryRepository(),
        _syncHealthProvider = syncHealthProvider,
        _bootstrapWaitTimeout = bootstrapWaitTimeout,
        _bootstrapPollInterval = bootstrapPollInterval;

  final Object? Function() _apiClientProvider;
  final LibraryRepository _libraryRepository;
  final Future<LibrarySyncHealth> Function()? _syncHealthProvider;
  final Duration _bootstrapWaitTimeout;
  final Duration _bootstrapPollInterval;

  Future<({LibraryReadDecision decision, bool bootstrapComplete})>
      _resolveSourceWithStatus({bool waitForBootstrap = false}) async {
    final complete = waitForBootstrap
        ? await _waitForBootstrapCompletion()
        : await _libraryRepository.hasCompletedBootstrap();
    return (
      decision: LibraryReadDecision(
        source: LibraryReadSource.v2LocalStore,
        reason: complete
            ? 'v2 local sync bootstrap is complete'
            : 'v2 local sync bootstrap is still in progress; serving the '
                'current local catalog snapshot',
      ),
      bootstrapComplete: complete,
    );
  }

  Future<LibraryReadDecision> resolveSource({
    bool waitForBootstrap = false,
  }) async =>
      (await _resolveSourceWithStatus(waitForBootstrap: waitForBootstrap))
          .decision;

  Future<T> _read<T>(String op, Future<T> Function() fetch) async {
    final decision = await resolveSource(waitForBootstrap: true);
    _logDecision(op, decision);
    return fetch();
  }

  Future<List<AlbumModel>> getAlbums() =>
      _read('getAlbums', _libraryRepository.getAlbums);

  Future<List<SongModel>> getSongs() =>
      _read('getSongs', _libraryRepository.getSongs);

  Future<AlbumModel?> getAlbumById(String albumId) =>
      _read('getAlbumById', () => _libraryRepository.getAlbumById(albumId));

  Future<List<SongModel>> getSongsByAlbumId(String albumId) => _read(
        'getSongsByAlbumId',
        () => _libraryRepository.getSongsByAlbumId(albumId),
      );

  Future<AlbumDetailResponse?> getAlbumDetail(String albumId) =>
      _read('getAlbumDetail', () async {
        final album = await _libraryRepository.getAlbumById(albumId);
        if (album == null) return null;
        return AlbumDetailResponse(
          id: album.id,
          title: album.title,
          artist: album.artist,
          coverArt: album.coverArt,
          year: null,
          songs: await _libraryRepository.getSongsByAlbumId(albumId),
        );
      });

  Future<List<ServerPlaylist>> getServerPlaylists() =>
      _read('getServerPlaylists', _libraryRepository.getServerPlaylists);

  Future<bool> hasCompletedBootstrap() =>
      _libraryRepository.hasCompletedBootstrap();

  Future<int?> getActiveLastAppliedToken() async {
    if (!await _libraryRepository.hasCompletedBootstrap()) return null;
    return (await _libraryRepository.getSyncState()).lastAppliedToken;
  }

  Future<LibrarySearchCatalog> getSearchCatalog() =>
      _read('getSearchCatalog', _libraryRepository.getSearchCatalog);

  Future<LibraryReadBundle> getLibraryBundle() async {
    final resolved = await _resolveSourceWithStatus(waitForBootstrap: true);
    _logDecision('getLibraryBundle', resolved.decision);

    final local = await _libraryRepository.getLibraryBundle();
    final syncHealth = _syncHealthProvider != null
        ? await _syncHealthProvider()
        : LibrarySyncHealth(
            isPartialBootstrap: !resolved.bootstrapComplete,
            bootstrapMismatchReason: resolved.bootstrapComplete
                ? null
                : await _libraryRepository.getBootstrapPendingReason(),
          );

    return LibraryReadBundle(
      albums: local.albums,
      songs: local.songs,
      serverPlaylists: local.serverPlaylists,
      genreIndex: local.genreIndex,
      durationsReady:
          local.songs.isEmpty || local.songs.every((s) => s.duration > 0),
      source: resolved.decision.source,
      sourceReason: resolved.decision.reason,
      syncHealth: syncHealth,
      isPartialRead: !resolved.bootstrapComplete || syncHealth.isPartialRead,
    );
  }

  Future<bool> _waitForBootstrapCompletion() async {
    if (await _libraryRepository.hasCompletedBootstrap()) return true;
    if (_bootstrapWaitTimeout <= Duration.zero ||
        _apiClientProvider() == null) {
      return false;
    }

    final deadline = DateTime.now().add(_bootstrapWaitTimeout);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(_bootstrapPollInterval);
      if (await _libraryRepository.hasCompletedBootstrap()) return true;
    }
    return false;
  }

  void _logDecision(String operation, LibraryReadDecision decision) {
    debugPrint(
      '[LibraryReadFacade][$operation] source=v2_local_store '
      'reason=${decision.reason}',
    );
  }
}
