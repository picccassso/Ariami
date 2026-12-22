import 'dart:async';
import 'dart:convert';

import 'package:ariami_core/services/search/search.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/api_models.dart';
import 'settings/search_settings_service.dart';

class SearchService {
  static const String recentSongsKey = SearchSettingsService.recentSongsKey;

  final SearchSettingsService _settingsService;
  LibrarySearchWorker? _worker;
  Future<void>? _setCatalogInFlight;
  int _catalogRequestGen = 0;
  bool _disposed = false;
  Map<String, SongModel> _songsById = const {};
  Map<String, AlbumModel> _albumsById = const {};
  Map<String, PlaylistModel> _playlistsById = const {};

  SearchService({SearchSettingsService? settingsService})
      : _settingsService = settingsService ?? SearchSettingsService();

  int get maxRecentSongs {
    _settingsService.initialize();
    return _settingsService.recentSearchesLimit;
  }

  Future<void> setCatalog({
    required List<SongModel> songs,
    required List<AlbumModel> albums,
    List<PlaylistModel> playlists = const [],
    bool deduplicated = false,
  }) async {
    if (_disposed) return;
    final gen = ++_catalogRequestGen;
    await Future<void>.value();
    if (_disposed || gen != _catalogRequestGen) return;

    final uniqueSongs = deduplicated ? songs : deduplicateSongs(songs);
    final uniqueAlbums = deduplicated ? albums : deduplicateAlbums(albums);
    final albumsById = {for (final a in uniqueAlbums) a.id: a};
    _songsById = {for (final s in uniqueSongs) s.id: s};
    _albumsById = albumsById;
    _playlistsById = {for (final p in playlists) p.id: p};

    if (uniqueSongs.isEmpty &&
        uniqueAlbums.isEmpty &&
        playlists.isEmpty &&
        _worker == null) {
      return;
    }

    final worker = _worker ??= LibrarySearchWorker();
    final future = worker.setCatalog(
      songs: [
        for (final song in uniqueSongs)
          SearchableSongEntry(
            id: song.id,
            title: song.title,
            artist: song.artist,
            albumId: song.albumId,
            albumTitle: albumsById[song.albumId]?.title,
            albumArtist: albumsById[song.albumId]?.artist,
            lyrics: song.lyrics,
          ),
      ],
      albums: [
        for (final album in uniqueAlbums)
          SearchableAlbumEntry(
            id: album.id,
            title: album.title,
            artist: album.artist,
          ),
      ],
      playlists: [
        for (final playlist in playlists)
          SearchablePlaylistEntry(id: playlist.id, name: playlist.name),
      ],
    );
    _setCatalogInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_setCatalogInFlight, future)) _setCatalogInFlight = null;
    }
  }

  Future<SearchResults> searchAsync(
    String query, {
    int? songLimit,
    int? albumLimit,
    int? playlistLimit,
  }) async {
    final worker = _worker;
    if (_disposed || worker == null || query.trim().isEmpty) {
      return SearchResults(songs: [], albums: []);
    }

    final songsById = _songsById;
    final albumsById = _albumsById;
    final playlistsById = _playlistsById;
    final res = await worker.search(
      query,
      songLimit: songLimit,
      albumLimit: albumLimit,
      playlistLimit: playlistLimit,
    );
    if (res.isEmpty) return SearchResults(songs: [], albums: []);

    final songs = [
      for (final id in res.songIds)
        if (songsById[id] case final song?) song,
    ];
    final lyricSnippets = Map<String, String>.of(res.lyricSnippets);
    return SearchResults(
      songs: _deduplicateDisplaySongs(songs, lyricSnippets: lyricSnippets),
      albums: [
        for (final id in res.albumIds)
          if (albumsById[id] case final album?) album,
      ],
      playlists: [
        for (final id in res.playlistIds)
          if (playlistsById[id] case final playlist?) playlist,
      ],
      lyricSnippets: lyricSnippets,
    );
  }

  Future<void> dispose() async {
    _disposed = true;
    try {
      await _setCatalogInFlight;
    } catch (_) {}
    final worker = _worker;
    _worker = null;
    await worker?.dispose();
  }

  SearchResults search(
    String query,
    List<SongModel> songs,
    List<AlbumModel> albums, {
    List<PlaylistModel> playlists = const [],
    bool deduplicated = false,
  }) {
    final parsed = SearchQuery.parse(query);
    if (parsed.isEmpty) return SearchResults(songs: [], albums: []);

    final uniqueSongs = deduplicated ? songs : deduplicateSongs(songs);
    final uniqueAlbums = deduplicated ? albums : deduplicateAlbums(albums);
    final albumById = {for (final a in uniqueAlbums) a.id: a};

    final rankedSongs = LibrarySearchEngine.rankWithLyrics(
      parsed,
      uniqueSongs,
      idOf: (s) => s.id,
      fieldsOf: (s) {
        final album = albumById[s.albumId];
        return [
          SearchField(s.title, isPrimary: true),
          SearchField(s.artist),
          if (album != null) SearchField(album.title),
          if (album != null) SearchField(album.artist),
        ];
      },
      lyricsOf: (s) => s.lyrics,
    );
    final lyricSnippets = Map<String, String>.of(rankedSongs.lyricSnippets);

    return SearchResults(
      songs: _deduplicateDisplaySongs(
        rankedSongs.items,
        lyricSnippets: lyricSnippets,
      ),
      albums: LibrarySearchEngine.rank(
        parsed,
        uniqueAlbums,
        (a) => [SearchField(a.title, isPrimary: true), SearchField(a.artist)],
      ),
      playlists: LibrarySearchEngine.rank(
        parsed,
        playlists,
        (p) => [SearchField(p.name, isPrimary: true)],
      ),
      lyricSnippets: lyricSnippets,
    );
  }

  List<SongModel> deduplicateSongs(List<SongModel> songs) {
    if (songs.length < 2) return songs;
    final byId = _dedupeBy(songs, (s) => s.id, _pickPreferredSong);
    return _dedupeBy(byId, _songFingerprint, _pickPreferredSong);
  }

  List<AlbumModel> deduplicateAlbums(List<AlbumModel> albums) {
    if (albums.length < 2) return albums;
    final byId = _dedupeBy(albums, (a) => a.id, _pickPreferredAlbum);
    return _dedupeBy(byId, _albumFingerprint, _pickPreferredAlbum);
  }

  static List<T> _dedupeBy<T>(
    List<T> items,
    String Function(T) keyOf,
    T Function(T, T) pick,
  ) {
    final map = <String, T>{};
    for (final item in items) {
      final key = keyOf(item);
      final existing = map[key];
      map[key] = existing == null ? item : pick(existing, item);
    }
    return map.values.toList();
  }

  List<SongModel> _deduplicateDisplaySongs(
    List<SongModel> songs, {
    Map<String, String>? lyricSnippets,
  }) {
    if (songs.length < 2) return songs;
    final unique = <String, SongModel>{};
    for (final song in songs) {
      final key = _displaySongFingerprint(song);
      final existing = unique[key];
      if (existing == null) {
        unique[key] = song;
      } else {
        final preferred = _pickPreferredSong(existing, song);
        if (lyricSnippets != null) {
          final snippet = lyricSnippets[preferred.id] ??
              lyricSnippets[existing.id] ??
              lyricSnippets[song.id];
          if (snippet != null) lyricSnippets[preferred.id] = snippet;
        }
        unique[key] = preferred;
      }
    }
    return unique.values.toList();
  }

  static String _norm(String v) => v.trim().toLowerCase();

  String _songFingerprint(SongModel s) =>
      '${_norm(s.title)}|${_norm(s.artist)}|${_norm(s.albumId ?? '')}|${s.duration}|${s.trackNumber ?? ''}';

  String _displaySongFingerprint(SongModel s) =>
      '${_norm(s.title)}|${_norm(s.artist)}|${(s.duration / 2).round()}';

  String _albumFingerprint(AlbumModel a) =>
      '${_norm(a.title)}|${_norm(a.artist)}';

  SongModel _pickPreferredSong(SongModel a, SongModel b) =>
      _songMetadataScore(b) > _songMetadataScore(a) ? b : a;

  int _songMetadataScore(SongModel s) =>
      ((s.albumId != null && s.albumId!.trim().isNotEmpty) ? 2 : 0) +
      (s.duration > 0 ? 1 : 0) +
      (s.trackNumber != null ? 1 : 0) +
      ((s.lyrics != null && s.lyrics!.trim().isNotEmpty) ? 1 : 0);

  AlbumModel _pickPreferredAlbum(AlbumModel a, AlbumModel b) =>
      _albumMetadataScore(b) > _albumMetadataScore(a) ? b : a;

  int _albumMetadataScore(AlbumModel a) =>
      ((a.coverArt != null && a.coverArt!.trim().isNotEmpty) ? 2 : 0) +
      (a.songCount > 0 ? 1 : 0) +
      (a.duration > 0 ? 1 : 0);

  static List<SongModel> _decodeSongs(List<String> jsonList) {
    final songs = <SongModel>[];
    for (final jsonStr in jsonList) {
      try {
        songs.add(SongModel.fromJson(jsonDecode(jsonStr) as Map<String, dynamic>));
      } catch (_) {}
    }
    return songs;
  }

  static Future<void> _saveSongs(
    SharedPreferences prefs,
    List<SongModel> songs,
  ) =>
      prefs.setStringList(
        recentSongsKey,
        [for (final s in songs) jsonEncode(s.toJson()..remove('lyrics'))],
      );

  Future<List<SongModel>> getRecentSongs() => trimRecentSongs();

  Future<void> addRecentSong(SongModel song) => insertRecentSongAt(song, 0);

  Future<void> clearRecentSongs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(recentSongsKey);
  }

  Future<void> restoreRecentSongs(List<SongModel> songs) async {
    final prefs = await SharedPreferences.getInstance();
    await _saveSongs(prefs, songs);
  }

  Future<void> removeRecentSong(String songId) async {
    final prefs = await SharedPreferences.getInstance();
    final songs = _decodeSongs(prefs.getStringList(recentSongsKey) ?? const [])
      ..removeWhere((s) => s.id == songId);
    await _saveSongs(prefs, songs);
  }

  Future<void> insertRecentSongAt(SongModel song, int index) async {
    final prefs = await SharedPreferences.getInstance();
    final songs = _decodeSongs(prefs.getStringList(recentSongsKey) ?? const [])
      ..removeWhere((s) => s.id == song.id);
    songs.insert(index.clamp(0, songs.length), song);
    final limit = maxRecentSongs;
    if (songs.length > limit) songs.removeRange(limit, songs.length);
    await _saveSongs(prefs, songs);
  }

  Future<List<SongModel>> trimRecentSongs([int? limit]) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = prefs.getStringList(recentSongsKey) ?? const [];
    final maxLimit = (limit ?? maxRecentSongs).clamp(0, jsonList.length);
    final listToParse =
        jsonList.length > maxLimit ? jsonList.sublist(0, maxLimit) : jsonList;
    if (jsonList.length > maxLimit) {
      await prefs.setStringList(recentSongsKey, listToParse);
    }
    return _decodeSongs(listToParse);
  }
}

class SearchResults {
  final List<SongModel> songs;
  final List<AlbumModel> albums;
  final List<PlaylistModel> playlists;
  final Map<String, String> lyricSnippets;

  SearchResults({
    required this.songs,
    required this.albums,
    this.playlists = const [],
    this.lyricSnippets = const {},
  });

  bool get isEmpty => songs.isEmpty && albums.isEmpty && playlists.isEmpty;
  bool get isNotEmpty => !isEmpty;
}

class DebouncedSearch {
  final Duration delay;
  Timer? _timer;

  DebouncedSearch({this.delay = const Duration(milliseconds: 300)});

  void run(void Function() callback) {
    _timer?.cancel();
    _timer = Timer(delay, callback);
  }

  void cancel() => _timer?.cancel();
}
