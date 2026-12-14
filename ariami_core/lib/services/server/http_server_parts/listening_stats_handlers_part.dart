part of '../http_server.dart';

/// Handlers for the per-account listening statistics API.
///
/// All endpoints require an authenticated session; the user and device are
/// always derived from the validated session, never from the payload, so a
/// client cannot write to (or read) another account's stats.
extension AriamiHttpServerListeningStatsMethods on AriamiHttpServer {
  static const int _defaultDailyDays = 120;
  static const int _maxDailyDays = 400;
  static const int _defaultTopLimit = 50;
  static const int _maxTopLimit = 200;

  /// Longest allowed day/period range — generous enough for multi-year
  /// recaps while bounding the query.
  static const int _maxPeriodDays = 1100;

  static final RegExp _localDayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Validates a `yyyy-mm-dd` local-day query value; returns its parsed
  /// DateTime or null when malformed (including non-round-tripping dates
  /// like 2026-02-31).
  DateTime? _parseLocalDay(String? raw) {
    if (raw == null || !_localDayPattern.hasMatch(raw)) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return null;
    final formatted = '${parsed.year.toString().padLeft(4, '0')}-'
        '${parsed.month.toString().padLeft(2, '0')}-'
        '${parsed.day.toString().padLeft(2, '0')}';
    return formatted == raw ? parsed : null;
  }

  /// Parses an optional positive-int query parameter with an upper bound.
  /// Returns [fallback] when absent, -1 when present but invalid.
  int _parseBoundedInt(Request request, String name,
      {required int fallback, required int max}) {
    final raw = request.url.queryParameters[name];
    if (raw == null) return fallback;
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed <= 0 || parsed > max) return -1;
    return parsed;
  }

  /// Parses the top-list `limit` parameter. Absent falls back to
  /// [_defaultTopLimit] (old clients keep their capped behavior); `0` is the
  /// explicit "no limit — return everything" request; other values must be
  /// positive. Returns -1 when present but invalid.
  int _parseTopLimit(Request request) {
    final raw = request.url.queryParameters['limit'];
    if (raw == null) return _defaultTopLimit;
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < 0 || parsed > _maxTopLimit) return -1;
    return parsed;
  }

  Response _invalidTopLimit() => _invalidParam(
      'limit must be an integer between 1 and $_maxTopLimit, or 0 for all');

  Response _invalidParam(String message) {
    return _jsonError(HttpStatus.badRequest, 'INVALID_REQUEST', message);
  }

  ListeningStatsStore? get _statsStoreIfReady {
    final store = _listeningStatsStore;
    if (store == null || !store.isInitialized) return null;
    return store;
  }

  /// Catalog songs are normalized around albumId, while listening events keep
  /// denormalized names so history remains readable after library changes.
  /// Fill missing names at the trusted server boundary: old or lightweight
  /// clients then cannot create another "Unknown Album" rollup.
  List<ListeningEvent> _enrichListeningAlbumMetadata(
    List<ListeningEvent> events,
  ) {
    if (events.isEmpty) return events;

    final repository = _libraryManager.createCatalogRepository();
    final albumIdBySongId = <String, String>{};
    if (repository != null) {
      final missingAlbumSongIds = events
          .where((event) => event.albumId?.trim().isEmpty ?? true)
          .map((event) => event.songId)
          .toSet()
          .toList();
      for (final song in repository.getSongsByIds(missingAlbumSongIds)) {
        final albumId = song.albumId?.trim();
        if (albumId != null && albumId.isNotEmpty) {
          albumIdBySongId[song.id] = albumId;
        }
      }
    }

    final albumIds = <String>{};
    for (final event in events) {
      final albumId = event.albumId?.trim().isNotEmpty == true
          ? event.albumId!.trim()
          : albumIdBySongId[event.songId] ??
              _libraryManager.getSongAlbumId(event.songId);
      if (albumId != null && albumId.isNotEmpty) albumIds.add(albumId);
    }

    final catalogAlbums = repository?.getAlbumsByIds(albumIds.toList()) ??
        const <CatalogAlbumRecord>[];
    final albumsById = {
      for (final album in catalogAlbums) album.id: album,
    };

    return [
      for (final event in events)
        (() {
          final albumId = event.albumId?.trim().isNotEmpty == true
              ? event.albumId!.trim()
              : albumIdBySongId[event.songId] ??
                  _libraryManager.getSongAlbumId(event.songId);
          if (albumId == null || albumId.isEmpty) return event;
          final catalogAlbum = albumsById[albumId];
          final memoryAlbum = _libraryManager.library?.albums[albumId];
          final title = catalogAlbum?.title ?? memoryAlbum?.title;
          final artist = catalogAlbum?.artist ?? memoryAlbum?.artist;
          if (title == null && artist == null && event.albumId == albumId) {
            return event;
          }
          return event.withAlbumMetadata(
            albumId: albumId,
            album: event.album?.trim().isNotEmpty == true ? event.album : title,
            albumArtist: event.albumArtist?.trim().isNotEmpty == true
                ? event.albumArtist
                : artist,
          );
        })(),
    ];
  }

  Response _statsUnavailable() {
    return _jsonError(HttpStatus.serviceUnavailable, 'STATS_UNAVAILABLE',
        'Listening stats storage is not initialized');
  }

  /// POST /api/v2/listening/events — idempotent batch upload.
  Future<Response> _handleListeningEventsPost(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    Map<String, dynamic> data;
    try {
      data = jsonDecode(await request.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return _jsonError(HttpStatus.badRequest, 'INVALID_REQUEST',
          'Body must be a JSON object');
    }

    final rawEvents = data['events'];
    if (rawEvents is! List) {
      return _jsonError(
          HttpStatus.badRequest, 'INVALID_REQUEST', 'events must be a list');
    }
    if (rawEvents.length > ListeningStatsStore.maxEventsPerBatch) {
      return _jsonError(HttpStatus.badRequest, 'INVALID_REQUEST',
          'events exceeds the batch limit of ${ListeningStatsStore.maxEventsPerBatch}');
    }

    final events = <ListeningEvent>[];
    var rejected = 0;
    for (final raw in rawEvents) {
      final event =
          raw is Map<String, dynamic> ? ListeningEvent.tryFromJson(raw) : null;
      if (event == null) {
        rejected++;
        continue;
      }
      events.add(event);
    }

    final enrichedEvents = _enrichListeningAlbumMetadata(events);
    final result =
        store.applyEvents(session.userId, session.deviceId, enrichedEvents);

    // Wake the account's other online clients so their stats views refresh in
    // real time. The uploading device already knows.
    if (result.accepted > 0) {
      _invalidateWrappedCache(session.userId);
      _connectHub.sendToUser(
        session.userId,
        WsMessage(
          type: WsMessageType.listeningStatsUpdated,
          data: {'reason': 'events', 'sourceDeviceId': session.deviceId},
        ),
        exceptDeviceId: session.deviceId,
      );
    }

    return _jsonOk({
      'accepted': result.accepted,
      'duplicates': result.duplicates,
      'rejected': result.rejected + rejected,
    });
  }

  /// GET /api/v2/listening/summary — account-wide per-song rollups.
  Future<Response> _handleListeningSummaryGet(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    return _jsonOk(store.getSummary(session.userId).toJson());
  }

  /// GET /api/v2/listening/daily?days=N — listened ms per local day.
  Future<Response> _handleListeningDailyGet(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    var days = _defaultDailyDays;
    final rawDays = request.url.queryParameters['days'];
    if (rawDays != null) {
      final parsed = int.tryParse(rawDays);
      if (parsed == null || parsed <= 0 || parsed > _maxDailyDays) {
        return _jsonError(HttpStatus.badRequest, 'INVALID_REQUEST',
            'days must be an integer between 1 and $_maxDailyDays');
      }
      days = parsed;
    }

    return _jsonOk({
      'days': store.getDailyListenedMs(session.userId, days: days),
      // Additive: same local days with play counts included. Old clients
      // ignore this field; new clients get plays without a second request.
      'totals': store
          .getDailyTotals(session.userId, days: days)
          .map((day, total) => MapEntry(day, total.toJson())),
      'generatedAtMs': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
  }

  /// GET /api/v2/listening/day?date=yyyy-mm-dd&limit=N — totals plus top
  /// songs / credited artists / albums for one local day.
  Future<Response> _handleListeningDayGet(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    final rawDate = request.url.queryParameters['date'];
    final date = _parseLocalDay(rawDate);
    if (rawDate == null || date == null) {
      return _invalidParam('date must be a valid yyyy-mm-dd day');
    }
    final limit = _parseTopLimit(request);
    if (limit < 0) return _invalidTopLimit();

    final stats = store.getPeriodStats(
      session.userId,
      fromDay: rawDate,
      toDay: rawDate,
      limit: limit,
    );
    return _jsonOk({
      'date': rawDate,
      ...stats.toJson(),
      'generatedAtMs': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
  }

  /// GET /api/v2/listening/period?from=yyyy-mm-dd&to=yyyy-mm-dd&limit=N —
  /// totals, per-day breakdown and top items for an arbitrary local-day
  /// range (a month or year view is just a wider range).
  Future<Response> _handleListeningPeriodGet(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    final rawFrom = request.url.queryParameters['from'];
    final rawTo = request.url.queryParameters['to'];
    final from = _parseLocalDay(rawFrom);
    final to = _parseLocalDay(rawTo);
    if (rawFrom == null || from == null || rawTo == null || to == null) {
      return _invalidParam('from and to must be valid yyyy-mm-dd days');
    }
    if (to.isBefore(from)) {
      return _invalidParam('to must not be before from');
    }
    if (to.difference(from).inDays > _maxPeriodDays) {
      return _invalidParam('period must not exceed $_maxPeriodDays days');
    }
    final limit = _parseTopLimit(request);
    if (limit < 0) return _invalidTopLimit();

    final stats = store.getPeriodStats(
      session.userId,
      fromDay: rawFrom,
      toDay: rawTo,
      limit: limit,
    );
    return _jsonOk({
      ...stats.toJson(),
      'generatedAtMs': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
  }

  /// GET /api/v2/listening/artists?days=N&limit=N — top credited artists,
  /// all-time when days is omitted. Multi-artist strings are split
  /// server-side, so "Mercy" credits Kanye West, Big Sean, Pusha T and
  /// 2 Chainz individually — each with the full play and full time.
  Future<Response> _handleListeningArtistsGet(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    final days =
        _parseBoundedInt(request, 'days', fallback: 0, max: _maxDailyDays);
    if (days < 0) {
      return _invalidParam(
          'days must be an integer between 1 and $_maxDailyDays');
    }
    final limit = _parseTopLimit(request);
    if (limit < 0) return _invalidTopLimit();

    final artists = store.getTopArtists(
      session.userId,
      days: days == 0 ? null : days,
      limit: limit,
    );
    return _jsonOk({
      'artists': artists.map((rollup) => rollup.toJson()).toList(),
      if (days > 0) 'days': days,
      'generatedAtMs': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
  }

  /// GET /api/v2/listening/albums?days=N&limit=N — top albums, all-time when
  /// days is omitted.
  Future<Response> _handleListeningAlbumsGet(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    final days =
        _parseBoundedInt(request, 'days', fallback: 0, max: _maxDailyDays);
    if (days < 0) {
      return _invalidParam(
          'days must be an integer between 1 and $_maxDailyDays');
    }
    final limit = _parseTopLimit(request);
    if (limit < 0) return _invalidTopLimit();

    final albums = store.getTopAlbums(
      session.userId,
      days: days == 0 ? null : days,
      limit: limit,
    );
    return _jsonOk({
      'albums': albums.map((rollup) => rollup.toJson()).toList(),
      if (days > 0) 'days': days,
      'generatedAtMs': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
  }

  /// GET /api/v2/listening/recent?days=N — per-song totals in the window.
  Future<Response> _handleListeningRecentGet(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    var days = 7;
    final rawDays = request.url.queryParameters['days'];
    if (rawDays != null) {
      final parsed = int.tryParse(rawDays);
      if (parsed == null || parsed <= 0 || parsed > _maxDailyDays) {
        return _jsonError(HttpStatus.badRequest, 'INVALID_REQUEST',
            'days must be an integer between 1 and $_maxDailyDays');
      }
      days = parsed;
    }

    final songs = store.getRecentSongTotals(session.userId, days: days);
    return _jsonOk({
      'songs': songs.map((rollup) => rollup.toJson()).toList(),
      'days': days,
      'generatedAtMs': DateTime.now().toUtc().millisecondsSinceEpoch,
    });
  }

  /// GET /api/v2/listening/import-status — what this account's Spotify
  /// import holds: play count, when it last landed and the span of history
  /// it covers. Deliberately its own endpoint rather than more fields on the
  /// summary, which every client polls; only the dashboards need this.
  Future<Response> _handleListeningImportStatusGet(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    return _jsonOk(store.getSpotifyImportStatus(session.userId).toJson());
  }

  /// POST /api/v2/listening/reset — wipes this account's listening history.
  /// An optional body {"source":"spotify"} removes only that import's
  /// events instead, so a bad import can be undone without touching real
  /// tracked history. An empty body keeps the original full-wipe behaviour.
  Future<Response> _handleListeningResetPost(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    final body = (await request.readAsString()).trim();
    Map<String, dynamic> data = const {};
    if (body.isNotEmpty) {
      try {
        final decoded = jsonDecode(body);
        if (decoded is! Map<String, dynamic>) throw const FormatException();
        data = decoded;
      } catch (_) {
        return _invalidParam('Body must be a JSON object');
      }
    }

    int? deleted;
    if (data.isEmpty) {
      store.resetUser(session.userId);
    } else if (data['source'] == 'spotify') {
      deleted = store.resetUserBySource(session.userId, 'spotify:');
    } else {
      return _invalidParam(
          'Unknown source "${data['source']}"; supported: "spotify"');
    }

    _invalidateWrappedCache(session.userId);
    _connectHub.sendToUser(
      session.userId,
      WsMessage(
        type: WsMessageType.listeningStatsUpdated,
        data: {'reason': 'reset', 'sourceDeviceId': session.deviceId},
      ),
      exceptDeviceId: session.deviceId,
    );

    return _jsonOk({'success': true, if (deleted != null) 'deleted': deleted});
  }

  static const int _wrappedCacheTtlMs = 5 * 60 * 1000;

  void _invalidateWrappedCache(String userId) {
    final prefix = '$userId|';
    _wrappedCache.removeWhere((key, _) => key.startsWith(prefix));
  }

  /// GET /api/v2/listening/wrapped/years?includeImported=true|false
  Future<Response> _handleListeningWrappedYearsGet(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    final includeImported =
        request.url.queryParameters['includeImported'] != 'false';
    final summary = store.getAvailableWrappedYears(
      session.userId,
      includeImported: includeImported,
    );
    return _jsonOk(summary.toJson());
  }

  /// GET /api/v2/listening/wrapped?scope=year|all_time&year=YYYY&includeImported=true|false
  Future<Response> _handleListeningWrappedGet(Request request) async {
    final session = request.context['session'] as Session?;
    if (session == null) return _authRequiredResponse();
    final store = _statsStoreIfReady;
    if (store == null) return _statsUnavailable();

    final rawScope = request.url.queryParameters['scope'] ?? 'year';
    if (rawScope != 'year' && rawScope != 'all_time') {
      return _invalidParam('scope must be "year" or "all_time"');
    }
    final scope = WrappedScope.fromWire(rawScope);
    final includeImported =
        request.url.queryParameters['includeImported'] != 'false';

    int? year;
    if (scope == WrappedScope.year) {
      final rawYear = request.url.queryParameters['year'];
      year = rawYear == null ? DateTime.now().year : int.tryParse(rawYear);
      if (year == null || year < 1970 || year > 2100) {
        return _invalidParam('year must be a 4-digit calendar year');
      }
    }

    final cacheKey = '${session.userId}|${scope.wire}|${year ?? 'all'}|$includeImported';
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final cached = _wrappedCache[cacheKey];
    if (cached != null && (nowMs - cached.cachedAtMs) < _wrappedCacheTtlMs) {
      return _jsonOk(cached.payload);
    }

    final fromDay = scope == WrappedScope.year ? '$year-01-01' : null;
    final toDay = scope == WrappedScope.year ? '$year-12-31' : null;
    final events = store.getEventsForWrapped(
      session.userId,
      fromDay: fromDay,
      toDay: toDay,
      includeImported: includeImported,
    );
    final hasSpotifyImport =
        store.getSpotifyImportStatus(session.userId).hasImport;
    final trackMeta = _buildWrappedTrackMeta();
    final calculator = WrappedCalculator();

    WrappedPreviousBaseline? previousBaseline;
    if (scope == WrappedScope.year && year != null) {
      final prevYear = year - 1;
      final prevEvents = store.getEventsForWrapped(
        session.userId,
        fromDay: '$prevYear-01-01',
        toDay: '$prevYear-12-31',
        includeImported: includeImported,
      );
      if (prevEvents.isNotEmpty) {
        previousBaseline = calculator.buildBaseline(
          events: prevEvents,
          trackMetaById: trackMeta,
          includeImported: includeImported,
        );
      }
    }

    final report = calculator.compute(
      events: events,
      trackMetaById: trackMeta,
      scope: scope,
      year: year,
      includeImported: includeImported,
      hasSpotifyImport: hasSpotifyImport,
      previousBaseline: previousBaseline,
      nowMs: nowMs,
    );
    final payload = report.toJson();
    _wrappedCache[cacheKey] = (cachedAtMs: nowMs, payload: payload);
    return _jsonOk(payload);
  }

  Map<String, WrappedTrackMeta> _buildWrappedTrackMeta() {
    final result = <String, WrappedTrackMeta>{};
    final repository = _libraryManager.createCatalogRepository();
    if (repository != null) {
      final songs = repository.listSongsPage(limit: 1 << 30).items;
      final albums = repository.listAlbumsPage(limit: 1 << 30).items;
      final albumById = {for (final album in albums) album.id: album};
      final trackCounts = <String, int>{};
      for (final song in songs) {
        final albumId = song.albumId;
        if (albumId != null && albumId.isNotEmpty) {
          trackCounts.update(albumId, (v) => v + 1, ifAbsent: () => 1);
        }
      }
      final genreIndex = LibraryGenreIndex.build(
        songs.map((s) => LibraryGenreSource(albumId: s.albumId, genre: s.genre)),
      );
      for (final song in songs) {
        final album = song.albumId == null ? null : albumById[song.albumId!];
        final rawGenre = song.genre?.trim().isNotEmpty == true
            ? song.genre
            : (song.albumId == null
                ? null
                : genreIndex.albumGenres[song.albumId!]?.firstOrNull);
        result[song.id] = WrappedTrackMeta(
          songId: song.id,
          title: song.title,
          artist: song.artist,
          genre: rawGenre,
          albumId: song.albumId,
          albumTitle: album?.title,
          albumYear: album?.year,
          albumTrackCount:
              song.albumId == null ? 0 : (trackCounts[song.albumId!] ?? 0),
          isPlayable: true,
        );
      }
      return result;
    }

    final library = _libraryManager.library;
    if (library == null) return result;
    for (final album in library.albums.values) {
      final albumGenres = <String, int>{};
      for (final song in album.songs) {
        for (final tag in musicGenreTags(song.genre)) {
          albumGenres.update(tag, (v) => v + 1, ifAbsent: () => 1);
        }
      }
      String? fallbackGenre;
      var best = 0;
      for (final e in albumGenres.entries) {
        if (e.value > best) {
          best = e.value;
          fallbackGenre = e.key;
        }
      }
      for (final song in album.songs) {
        final id = generateSongId(song.filePath);
        result[id] = WrappedTrackMeta(
          songId: id,
          title: song.title,
          artist: song.artist,
          genre: song.genre?.trim().isNotEmpty == true ? song.genre : fallbackGenre,
          albumId: album.id,
          albumTitle: album.title,
          albumYear: song.year ?? album.year,
          albumTrackCount: album.songs.length,
          isPlayable: true,
        );
      }
    }
    for (final song in library.standaloneSongs) {
      final id = generateSongId(song.filePath);
      result[id] = WrappedTrackMeta(
        songId: id,
        title: song.title,
        artist: song.artist,
        genre: song.genre,
        albumYear: song.year,
        isPlayable: true,
      );
    }
    return result;
  }
}
