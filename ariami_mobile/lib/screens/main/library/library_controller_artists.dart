part of 'library_controller.dart';

extension _LibraryControllerArtists on LibraryController {
  static final _splitter = CreditedArtistSplitter();
  static int _playlistRevision = 0;
  static bool _playlistRevisionListenerAttached = false;

  static void _ensurePlaylistRevisionListener() {
    if (_playlistRevisionListenerAttached) return;
    _playlistRevisionListenerAttached = true;
    PlaylistService().addListener(() => _playlistRevision++);
  }

  LibraryArtistIndex get _artistIndex {
    final albums = state.albums;
    final songs = state.isOfflineMode ? state.offlineTracks : state.songs;
    final playlists = PlaylistService().playlists;
    if (albums.isEmpty && songs.isEmpty && playlists.isEmpty) {
      return LibraryArtistIndex.empty;
    }
    _ensurePlaylistRevisionListener();
    if (!identical(albums, _artistIndexAlbumsRef) ||
        !identical(songs, _artistIndexSongsRef) ||
        _playlistRevision != _artistIndexPlaylistRevision) {
      _artistIndexAlbumsRef = albums;
      _artistIndexSongsRef = songs;
      _artistIndexPlaylistRevision = _playlistRevision;
      _artistIndexCache = LibraryArtistIndex.build(
        albums: albums,
        songs: songs,
        playlists: playlists,
      );
    }
    return _artistIndexCache;
  }

  Set<String> _lookupKeys(String name) =>
      LibraryArtistIndex.keysFor(_splitter, name);

  List<AlbumModel> _artistAlbums(String name) => {
        for (final k in _lookupKeys(name))
          ...?_artistIndex.albumsByArtist[k],
      }.toList()
        ..sort((a, b) => a.title.compareTo(b.title));

  List<SongModel> _artistTracks(String name) => {
        for (final k in _lookupKeys(name))
          ...?_artistIndex.tracksByArtistKey[k],
      }.toList();

  List<AlbumModel> _artistAppearsOn(String name) {
    final ownIds = {for (final a in _artistAlbums(name)) a.id};
    final albumIds = {
      for (final k in _lookupKeys(name))
        for (final t in _artistIndex.tracksByArtistKey[k] ?? const <SongModel>[])
          if (t.albumId != null) t.albumId!,
    }..removeAll(ownIds);
    final albumsById = {for (final a in state.albums) a.id: a};
    return [
      for (final id in albumIds)
        if (albumsById[id] case final album?) album,
    ]..sort((a, b) => a.title.compareTo(b.title));
  }

  List<PlaylistModel> _playlistsWithArtist(String name) => {
        for (final k in _lookupKeys(name))
          ...?_artistIndex.playlistsByArtistKey[k],
      }.toList();
}
