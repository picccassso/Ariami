import 'package:ariami_core/models/lyrics_models.dart';
import '../api/connection_service.dart';
import '../download/download_manager.dart';

class LyricsService {
  static final LyricsService _instance = LyricsService._internal();
  factory LyricsService() => _instance;
  LyricsService._internal();

  final Map<String, SongLyrics> _cache = {};

  Future<SongLyrics?> getLyrics(String songId) async {
    final cached = _cache[songId];
    if (cached != null) return cached;

    final lyrics = await DownloadManager().getDownloadedLyrics(songId) ??
        await ConnectionService().apiClient?.getLyrics(songId);
    if (lyrics != null) _cache[songId] = lyrics;
    return lyrics;
  }

  void clearCache() => _cache.clear();
}
