import 'package:ariami_core/services/stats/credited_artist_splitter.dart';

import '../../models/album_stats.dart';
import '../../models/api_models.dart';
import '../../models/artist_stats.dart';
import '../../models/song_stats.dart';
import '../../utils/artwork_url.dart';
import '../api/connection_service.dart';
import '../artist_image_service.dart';

class StatsArtworkIdentity {
  const StatsArtworkIdentity({
    required this.cacheId,
    required this.artworkUrl,
  });

  final String cacheId;
  final String? artworkUrl;
}

class StatsArtworkResolver {
  StatsArtworkResolver({
    required Iterable<AlbumModel> albums,
    required Iterable<SongModel> songs,
  })  : _albumsById = {for (final a in albums) a.id: a},
        _songsById = {for (final s in songs) s.id: s} {
    for (final album in _albumsById.values) {
      final titleKey = _normalize(album.title);
      if (titleKey.isEmpty) continue;
      _albumsByMetadata.putIfAbsent(
        _albumMetadataKey(album.title, album.artist),
        () => album,
      );
      final existing = _uniqueAlbumsByTitle[titleKey];
      if (existing == null && !_ambiguousAlbumTitles.contains(titleKey)) {
        _uniqueAlbumsByTitle[titleKey] = album;
      } else if (existing?.id != album.id) {
        _uniqueAlbumsByTitle.remove(titleKey);
        _ambiguousAlbumTitles.add(titleKey);
      }
    }
    for (final song in _songsById.values) {
      final key = _songMetadataKey(song.title, song.artist);
      if (key != '|||') {
        _songsByMetadata.putIfAbsent(key, () => []).add(song);
      }
    }
  }

  final Map<String, AlbumModel> _albumsById;
  final Map<String, SongModel> _songsById;
  final _albumsByMetadata = <String, AlbumModel>{};
  final _uniqueAlbumsByTitle = <String, AlbumModel>{};
  final _ambiguousAlbumTitles = <String>{};
  final _songsByMetadata = <String, List<SongModel>>{};

  StatsArtworkIdentity forSong(SongStats stat) {
    final librarySong = _songsById[stat.songId];
    if (librarySong != null) return _librarySongIdentity(librarySong);

    final recordedAlbumId = stat.albumId?.trim();
    if (recordedAlbumId != null && _albumsById.containsKey(recordedAlbumId)) {
      return _albumIdentity(recordedAlbumId);
    }

    final metadataSong = _songForMetadata(stat.songTitle, stat.songArtist);
    if (metadataSong != null) return _librarySongIdentity(metadataSong);

    return (recordedAlbumId != null && recordedAlbumId.isNotEmpty)
        ? _albumIdentity(recordedAlbumId)
        : _songIdentity(stat.songId);
  }

  StatsArtworkIdentity forArtist(ArtistStats stat) {
    final customVersion =
        ArtistImageService().artistImageVersion(stat.artistName);
    final client = customVersion != null ? ConnectionService().apiClient : null;
    if (customVersion != null && client != null) {
      return StatsArtworkIdentity(
        cacheId: 'artist_${normalizeArtistKey(stat.artistName)}_v$customVersion',
        artworkUrl: client.artistImageUrl(stat.artistName, version: customVersion),
      );
    }

    final recordedAlbumId = stat.randomAlbumId?.trim();
    if (recordedAlbumId != null && _albumsById.containsKey(recordedAlbumId)) {
      return _albumIdentity(recordedAlbumId);
    }

    final randomSongId = stat.randomSongId?.trim();
    if (randomSongId != null && _songsById.containsKey(randomSongId)) {
      return _librarySongIdentity(_songsById[randomSongId]!);
    }

    final artistKey = _normalize(stat.artistName);
    for (final song in _songsById.values) {
      final album = song.albumId != null ? _albumsById[song.albumId!.trim()] : null;
      if (!_normalize('${song.artist}\n${album?.artist ?? ''}').contains(artistKey)) {
        continue;
      }
      return _librarySongIdentity(song);
    }

    if (recordedAlbumId != null && recordedAlbumId.isNotEmpty) {
      return _albumIdentity(recordedAlbumId);
    }
    if (randomSongId != null && randomSongId.isNotEmpty) {
      return _songIdentity(randomSongId);
    }
    return StatsArtworkIdentity(
      cacheId: 'stats_artist_${_safeSyntheticKey(stat.artistName)}',
      artworkUrl: null,
    );
  }

  StatsArtworkIdentity forAlbum(AlbumStats stat) {
    final recordedAlbumId = stat.albumId.trim();
    if (_albumsById.containsKey(recordedAlbumId)) {
      return _albumIdentity(recordedAlbumId);
    }

    final title = stat.albumName?.trim();
    final artist = stat.albumArtist?.trim();
    if (title != null && title.isNotEmpty) {
      final album = (artist != null && artist.isNotEmpty
              ? _albumsByMetadata[_albumMetadataKey(title, artist)]
              : null) ??
          _uniqueAlbumsByTitle[_normalize(title)];
      if (album != null) return _albumIdentity(album.id);
    }

    if (recordedAlbumId.isNotEmpty) return _albumIdentity(recordedAlbumId);
    return StatsArtworkIdentity(
      cacheId: 'stats_album_${_safeSyntheticKey('$title|$artist')}',
      artworkUrl: null,
    );
  }

  SongModel? _songForMetadata(String? title, String? artist) {
    final t = title?.trim();
    final a = artist?.trim();
    if (t == null || t.isEmpty || a == null || a.isEmpty) return null;

    final candidates = _songsByMetadata[_songMetadataKey(t, a)];
    if (candidates == null || candidates.isEmpty) return null;
    if (candidates.length == 1) return candidates.first;

    final identities = {
      for (final s in candidates)
        s.albumId?.trim().isNotEmpty == true ? s.albumId!.trim() : 'song_${s.id}',
    };
    return identities.length == 1 ? candidates.first : null;
  }

  StatsArtworkIdentity _librarySongIdentity(SongModel song) {
    final albumId = song.albumId?.trim();
    return (albumId != null && albumId.isNotEmpty)
        ? _albumIdentity(albumId)
        : _songIdentity(song.id);
  }

  StatsArtworkIdentity _albumIdentity(String albumId) => StatsArtworkIdentity(
        cacheId: albumId,
        artworkUrl: resolveAlbumArtworkUrl(
          albumId: albumId,
          coverArt: _albumsById[albumId]?.coverArt,
        ),
      );

  StatsArtworkIdentity _songIdentity(String songId) {
    final id = songId.trim();
    return StatsArtworkIdentity(
      cacheId: 'song_$id',
      artworkUrl: id.isEmpty ? null : '/api/song-artwork/${Uri.encodeComponent(id)}',
    );
  }

  static String _albumMetadataKey(String title, String artist) =>
      '${_normalize(title)}|${_normalize(artist)}';

  static String _songMetadataKey(String title, String artist) =>
      '${_normalize(title)}|||${_normalize(artist)}';

  static String _normalize(String value) => value
      .replaceAll(RegExp('[\u0000-\u001f\u007f-\u009f\u200b-\u200f\ufeff]'), '')
      .trim()
      .toLowerCase()
      .replaceAll(RegExp('[\u2010-\u2015\u2212]'), '-')
      .replaceAll(RegExp(r'\s+'), ' ');

  static String _safeSyntheticKey(String value) {
    final normalized = _normalize(value);
    return Uri.encodeComponent(normalized.isEmpty ? 'unknown' : normalized);
  }
}
