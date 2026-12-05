import '../models/download_task.dart';

String resolveDownloadedAlbumArtist(Iterable<DownloadTask> tasks) {
  final albumTasks = tasks.toList();
  if (albumTasks.isEmpty) return 'Unknown Artist';

  final albumArtists = _distinctArtists(albumTasks.map(_resolvedAlbumArtist));
  final specific = albumArtists
      .where((a) => a.trim().toLowerCase() != 'various artists')
      .toList();
  if (specific.isNotEmpty) return specific.first;

  final songArtists = _distinctArtists(albumTasks.map((t) => t.artist));
  if (songArtists.length == 1) return songArtists.single;
  if (albumArtists.isNotEmpty) return albumArtists.first;
  return songArtists.isNotEmpty ? songArtists.first : 'Unknown Artist';
}

String? _resolvedAlbumArtist(DownloadTask task) {
  final albumArtist = task.albumArtist?.trim();
  if (albumArtist == null || albumArtist.isEmpty) return task.artist;
  return _cleanYouTubeChannelArtist(
        albumArtist,
        _primaryTrackArtist(task.artist),
      ) ??
      albumArtist;
}

List<String> _distinctArtists(Iterable<String?> artists) {
  final seen = <String, String>{};
  for (final artist in artists) {
    final trimmed = artist?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      seen.putIfAbsent(trimmed.toLowerCase(), () => trimmed);
    }
  }
  return seen.values.toList();
}

String? _primaryTrackArtist(String? artist) {
  var value = artist?.trim();
  if (value == null || value.isEmpty) return null;
  value = value
      .replaceAll(
        RegExp(r'\s+(?:feat\.?|ft\.?|featuring)\s+.+$', caseSensitive: false),
        '',
      )
      .split(',')
      .first
      .trim();
  return value.isEmpty ? null : value;
}

String? _cleanYouTubeChannelArtist(String albumArtist, String? trackArtist) {
  final normAlbum = _normalize(albumArtist);
  final normTrack = trackArtist == null ? null : _normalize(trackArtist);
  if (normTrack != null &&
      normTrack.isNotEmpty &&
      normAlbum != normTrack &&
      normAlbum.startsWith(normTrack) &&
      _youtubeChannelSuffixes.contains(normAlbum.substring(normTrack.length))) {
    return trackArtist;
  }

  for (final suffix in _youtubeChannelSuffixes) {
    if (!albumArtist.toLowerCase().endsWith(suffix)) continue;
    final prefixLen = albumArtist.length - suffix.length;
    if (prefixLen > 0 &&
        RegExp(r'[A-Za-z0-9]').hasMatch(albumArtist[prefixLen - 1])) {
      final stripped = albumArtist.substring(0, prefixLen).trim();
      return stripped.isEmpty ? null : stripped;
    }
  }
  return null;
}

String _normalize(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '').trim();

const _youtubeChannelSuffixes = [
  'officialmusic',
  'realmusic',
  'official',
  'youtube',
  'vevo',
  'topic',
  'music',
  'yt',
];
