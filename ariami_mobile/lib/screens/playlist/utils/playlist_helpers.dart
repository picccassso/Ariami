import '../../../models/api_models.dart';
import '../../../models/song.dart';
import '../../../utils/song_from_model.dart';

typedef AlbumInfoMap = Map<String, ({String name, String artist})>;

Song songModelToSong(SongModel s, AlbumInfoMap albumInfoMap) {
  final info = s.albumId != null ? albumInfoMap[s.albumId!] : null;
  return songFromModel(s, album: info?.name, albumArtist: info?.artist);
}

String formatPlaylistTotalDuration(int totalSeconds) {
  final h = totalSeconds ~/ 3600;
  final m = (totalSeconds % 3600) ~/ 60;
  if (h == 0) return '$m min';
  final label = h == 1 ? 'hour' : 'hours';
  return m == 0 ? '$h $label' : '$h $label $m mins';
}

String songCountLabel(int count) => '$count song${count == 1 ? '' : 's'}';

int legacyReorderIndex(int oldIndex, int newIndex) =>
    newIndex > oldIndex ? newIndex + 1 : newIndex;

({String cacheId, String? url}) songArtworkSpec(SongModel s, String? baseUrl) =>
    s.albumId != null
        ? (cacheId: s.albumId!, url: baseUrl != null ? '$baseUrl/artwork/${s.albumId}' : null)
        : (cacheId: 'song_${s.id}', url: baseUrl != null ? '$baseUrl/song-artwork/${s.id}' : null);
