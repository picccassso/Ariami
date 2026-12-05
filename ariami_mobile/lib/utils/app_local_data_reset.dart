import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/library_sync_database.dart';
import '../services/api/connection_service.dart';
import '../services/audio/playback_state_manager.dart';
import '../services/cache/cache_manager.dart';
import '../services/color_extraction_service.dart';
import '../services/download/download_manager.dart';
import '../services/offline/offline_copy_service.dart';
import '../services/offline/offline_playback_service.dart';
import '../services/playback_manager.dart';
import '../services/playlist_service.dart';
import '../services/profile_image_service.dart';
import '../services/quality/quality_settings_service.dart';
import '../services/stats/account_stats_service.dart';
import '../services/stats/streaming_stats_service.dart';
import '../services/theme_service.dart';
import 'shared_preferences_cache.dart';

Future<void> clearAllLocalUserData({String? userId}) async {
  Object? firstError;
  StackTrace? firstStackTrace;

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } catch (error, stackTrace) {
      firstError ??= error;
      firstStackTrace ??= stackTrace;
    }
  }

  // Unlink server first so a partial local cleanup failure never leaves credentials behind.
  await run(() => ConnectionService().disconnectAndForgetServer());
  await run(() => PlaybackManager().stopAndClearQueue());
  await run(() => DownloadManager().clearAllDownloads());
  await run(() => CacheManager().clearAllCache());
  await run(() async => (await LibrarySyncDatabase.create()).clearAllData());
  await run(() => PlaylistService().clearAllPlaylistData());
  await run(() => StreamingStatsService().resetAllStats());
  await run(() => AccountStatsService().clearLocalOnly());
  await run(() => ProfileImageService().clear());
  await run(() async {
    final dir = Directory(
      '${(await getApplicationDocumentsDirectory()).path}/playlist_images',
    );
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  await run(() async {
    final mgr = PlaybackStateManager();
    await mgr.clearState();
    await mgr.clearCompletePlaybackState();
    if (userId != null && userId.trim().isNotEmpty) {
      await mgr.clearCompletePlaybackState(userId: userId);
    }
  });
  await run(() async {
    await (await SharedPreferences.getInstance()).clear();
    await reloadSharedPrefs();
  });
  await run(() async {
    ThemeService().resetToDefaults();
    ColorExtractionService().clearCache();
    QualitySettingsService().resetToDefaults();
    OfflinePlaybackService().resetToDefaults();
    OfflineCopyService().resetToDefaults();
    await ThemeService().setThemeSource(ThemeSource.darkNeutral);
  });

  if (firstError != null) {
    Error.throwWithStackTrace(firstError!, firstStackTrace!);
  }
}
