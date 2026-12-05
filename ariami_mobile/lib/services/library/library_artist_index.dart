import 'package:ariami_core/services/library/library_artist_index.dart';
import '../../models/api_models.dart';

class LibraryArtistIndex
    extends CatalogArtistIndex<AlbumModel, SongModel, PlaylistModel> {
  const LibraryArtistIndex({
    required super.albumsByArtist,
    required super.tracksByArtistKey,
    required super.playlistsByArtistKey,
  });

  static const LibraryArtistIndex empty = LibraryArtistIndex(
    albumsByArtist: {},
    tracksByArtistKey: {},
    playlistsByArtistKey: {},
  );

  static const keysFor = CatalogArtistIndex.keysFor;

  factory LibraryArtistIndex.build({
    required List<AlbumModel> albums,
    required List<SongModel> songs,
    required List<PlaylistModel> playlists,
  }) {
    final index =
        CatalogArtistIndex.build<AlbumModel, SongModel, PlaylistModel>(
      albums: albums,
      songs: songs,
      playlists: playlists,
      albumId: (a) => a.id,
      albumTitle: (a) => a.title,
      albumArtist: (a) => a.artist,
      trackId: (t) => t.id,
      trackArtist: (t) => t.artist,
      trackAlbumId: (t) => t.albumId,
      trackAlbumArtist: (_, album) => album?.artist,
      playlistSongIds: (p) => p.songIds,
    );
    return LibraryArtistIndex(
      albumsByArtist: index.albumsByArtist,
      tracksByArtistKey: index.tracksByArtistKey,
      playlistsByArtistKey: index.playlistsByArtistKey,
    );
  }
}
