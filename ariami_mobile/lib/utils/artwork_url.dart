import '../services/api/connection_service.dart';

String? resolveAlbumArtworkUrl({required String albumId, String? coverArt}) {
  if (coverArt != null && coverArt.isNotEmpty) return coverArt;
  final normalized = albumId.trim();
  return normalized.isEmpty
      ? null
      : '/api/artwork/${Uri.encodeComponent(normalized)}';
}

({String cacheId, String? url}) resolveSongArtwork({
  required String songId,
  String? albumId,
}) {
  final baseUrl = ConnectionService().apiClient?.baseUrl;
  final hasAlbum = albumId != null && albumId.isNotEmpty;
  return hasAlbum
      ? (
          cacheId: albumId,
          url: baseUrl != null ? '$baseUrl/artwork/$albumId' : null,
        )
      : (
          cacheId: 'song_$songId',
          url: baseUrl != null ? '$baseUrl/song-artwork/$songId' : null,
        );
}
