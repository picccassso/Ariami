import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../api/connection_service.dart';
import '../download/download_manager.dart';
import '../library/library_read_facade.dart';
import '../stats/streaming_stats_service.dart';

class AlbumMetadataRepairMigration {
  static const _completedKeyPrefix =
      'migration_album_metadata_repair_v2_completed';

  final _connection = ConnectionService();
  final _downloads = DownloadManager();
  final _stats = StreamingStatsService();

  Future<bool> run({LibraryReadBundle? library}) async {
    final prefs = await SharedPreferences.getInstance();
    final completedKey = _completionKey();
    if (prefs.getBool(completedKey) == true) return false;

    try {
      final resolved =
          library ?? await _connection.libraryReadFacade.getLibraryBundle();
      if (resolved.isPartialRead ||
          resolved.syncHealth?.hasSyncFailure == true ||
          (resolved.albums.isEmpty && resolved.songs.isEmpty)) {
        return false;
      }

      await _stats.initialize();
      await _stats.remapStaleStatIdsFromLibrary(
        resolved.songs,
        libraryAlbums: resolved.albums,
      );
      await _downloads.refreshDownloadAlbumMetadata(
        libraryAlbums: resolved.albums,
        librarySongs: resolved.songs,
      );
      await prefs.setBool(completedKey, true);
      return true;
    } catch (_) {
      return false;
    }
  }

  String _completionKey() {
    final info = _connection.apiClient?.serverInfo ?? _connection.serverInfo;
    final server = info?.baseUrl ?? _connection.apiClient?.baseUrl ?? 'offline';
    final user = _connection.userId?.trim();
    final scope = '$server|${user?.isNotEmpty == true ? user : 'legacy'}';
    return '${_completedKeyPrefix}_${base64Url.encode(utf8.encode(scope))}';
  }
}
