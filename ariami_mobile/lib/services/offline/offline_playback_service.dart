import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import '../api/connection_service.dart';
import '../cache/cache_manager.dart';
import '../download/download_manager.dart';
import '../quality/quality_settings_service.dart';
import 'offline_copy_service.dart';

enum OfflineMode { online, manualOffline, autoOffline }

enum PlaybackSource { stream, local, cached, unavailable }

class OfflinePlaybackService {
  static final OfflinePlaybackService _instance =
      OfflinePlaybackService._internal();
  factory OfflinePlaybackService() => _instance;
  OfflinePlaybackService._internal();

  final _connectionService = ConnectionService();
  final _downloadManager = DownloadManager();
  final _cacheManager = CacheManager();
  final _qualityService = QualitySettingsService();
  final _offlineCopyService = OfflineCopyService();

  OfflineMode _offlineMode = OfflineMode.online;
  bool _preferDownloaded = true;
  bool _isInitialized = false;
  final _offlineStateController = StreamController<OfflineMode>.broadcast();

  Stream<OfflineMode> get offlineModeStream => _offlineStateController.stream;
  OfflineMode get offlineMode => _offlineMode;
  bool get isOfflineModeEnabled => _offlineMode != OfflineMode.online;
  bool get isManualOfflineModeEnabled =>
      _offlineMode == OfflineMode.manualOffline;
  bool get preferDownloaded => _preferDownloaded;
  bool get isOffline => _offlineMode != OfflineMode.online;
  Stream<bool> get connectionStateStream =>
      _connectionService.connectionStateStream;

  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;

    final prefs = await SharedPreferences.getInstance();
    await _offlineCopyService.initialize();

    _offlineMode = (prefs.getBool('manual_offline_mode') ?? false)
        ? OfflineMode.manualOffline
        : OfflineMode.online;
    _preferDownloaded = prefs.getBool('prefer_downloaded') ?? true;

    _connectionService.connectionStateStream.listen((isConnected) {
      if (_offlineMode != OfflineMode.manualOffline) {
        if (!isConnected && _offlineMode == OfflineMode.online) {
          _offlineMode = OfflineMode.autoOffline;
        } else if (isConnected && _offlineMode == OfflineMode.autoOffline) {
          _offlineMode = OfflineMode.online;
        }
      }
      _offlineStateController.add(_offlineMode);
    });
  }

  Future<void> setManualOfflineMode(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    if (enabled) {
      await prefs.setBool('manual_offline_mode', true);
      _setMode(OfflineMode.manualOffline);
    } else {
      await prefs.remove('manual_offline_mode');
      _setMode(OfflineMode.online);
    }
  }

  void _setMode(OfflineMode mode) {
    _offlineMode = mode;
    _offlineStateController.add(mode);
  }

  Future<void> notifyConnectionLost() async {
    if (_offlineMode != OfflineMode.manualOffline) {
      _setMode(OfflineMode.autoOffline);
    }
  }

  Future<void> notifyConnectionRestored() async {
    if (_offlineMode != OfflineMode.online) {
      _setMode(OfflineMode.online);
    }
  }

  Future<void> setPreferDownloaded(bool prefer) async {
    _preferDownloaded = prefer;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('prefer_downloaded', prefer);
  }

  Future<PlaybackSource> getPlaybackSource(String songId) async {
    final isDownloaded = await _downloadManager.isSongDownloaded(songId);
    final isCached = await _cacheManager.isSongCached(songId);

    if (isDownloaded && _offlineCopyService.isRetainedSong(songId)) {
      return PlaybackSource.local;
    }
    if (isOffline) {
      return isDownloaded
          ? PlaybackSource.local
          : isCached
              ? PlaybackSource.cached
              : PlaybackSource.unavailable;
    }
    if (_qualityService.getPreferLocalWhenOnline()) {
      if (isDownloaded) return PlaybackSource.local;
      if (isCached) return PlaybackSource.cached;
    }
    return PlaybackSource.stream;
  }

  Future<PlaybackSource> getOfflineFallbackSource(String songId) async {
    if (await _downloadManager.isSongDownloaded(songId)) {
      return PlaybackSource.local;
    }
    if (await _cacheManager.isSongCached(songId)) {
      return PlaybackSource.cached;
    }
    return PlaybackSource.unavailable;
  }

  String? getLocalFilePath(String songId) =>
      _downloadManager.getDownloadedSongPath(songId);

  Future<String?> getCachedFilePath(String songId) =>
      _cacheManager.getCachedSongPath(songId);

  Future<bool> isSongDownloaded(String songId) =>
      _downloadManager.isSongDownloaded(songId);

  Future<bool> isSongCached(String songId) =>
      _cacheManager.isSongCached(songId);

  Future<bool> isSongAvailableOffline(String songId) async =>
      await _downloadManager.isSongDownloaded(songId) ||
      await _cacheManager.isSongCached(songId);

  bool checkConnectivity() => _connectionService.isConnected;

  void resetToDefaults() {
    _offlineMode = OfflineMode.online;
    _preferDownloaded = true;
    _offlineStateController.add(_offlineMode);
  }

  void dispose() => _offlineStateController.close();
}
