import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/quality_settings.dart';
import 'network_monitor_service.dart';

bool allowsSpeculativeMediaDownloadsFor(NetworkType networkType) =>
    networkType == NetworkType.wifi;

class QualitySettingsService {
  static final QualitySettingsService _instance =
      QualitySettingsService._internal();
  factory QualitySettingsService() => _instance;
  QualitySettingsService._internal();

  static const String _prefsKey = 'quality_settings';

  QualitySettings _settings = const QualitySettings();
  final _networkMonitor = NetworkMonitorService();
  final _settingsController = StreamController<QualitySettings>.broadcast();

  Stream<QualitySettings> get settingsStream => _settingsController.stream;
  QualitySettings get settings => _settings;
  Stream<NetworkType> get networkTypeStream =>
      _networkMonitor.networkTypeStream;
  NetworkType get currentNetworkType => _networkMonitor.currentNetworkType;
  bool get allowsSpeculativeMediaDownloads =>
      allowsSpeculativeMediaDownloadsFor(currentNetworkType);

  Future<void> initialize() async {
    if (await _loadSettings()) await _saveSettings();
    await _networkMonitor.initialize();
  }

  Future<bool> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(_prefsKey);
      _settings = const QualitySettings();
      if (jsonString == null) return false;

      final loaded = QualitySettings.fromJson(
        jsonDecode(jsonString) as Map<String, dynamic>,
      );
      _settings = _normalize(loaded);
      return loaded != _settings;
    } catch (_) {
      _settings = const QualitySettings();
      return false;
    }
  }

  Future<void> _saveSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(_settings.toJson()));
    } catch (_) {}
  }

  Future<void> updateSettings(QualitySettings newSettings) async {
    final normalized = _normalize(newSettings);
    if (_settings == normalized) return;
    _settings = normalized;
    await _saveSettings();
    _settingsController.add(_settings);
  }

  Future<void> setWifiQuality(StreamingQuality quality) =>
      updateSettings(_settings.copyWith(wifiQuality: quality));

  Future<void> setMobileDataQuality(StreamingQuality quality) =>
      updateSettings(_settings.copyWith(mobileDataQuality: quality));

  Future<void> setDownloadQuality(StreamingQuality quality) => updateSettings(
        _settings.copyWith(downloadQuality: quality, downloadOriginal: false),
      );

  Future<void> setDownloadOriginal(bool downloadOriginal) => updateSettings(
        _settings.copyWith(
          downloadQuality: downloadOriginal
              ? StreamingQuality.high
              : _settings.downloadQuality,
          downloadOriginal: downloadOriginal,
        ),
      );

  Future<void> setDownloadQualityOption(DownloadQuality quality) =>
      updateSettings(_settings.copyWith(effectiveDownloadQuality: quality));

  Future<void> setPreferLocalWhenOnline(bool preferLocal) =>
      updateSettings(_settings.copyWith(preferLocalWhenOnline: preferLocal));

  bool getPreferLocalWhenOnline() => _settings.preferLocalWhenOnline;
  StreamingQuality getDownloadQuality() => _settings.downloadQuality;
  bool getDownloadOriginal() => _settings.downloadOriginal;
  DownloadQuality getEffectiveDownloadQuality() =>
      _settings.effectiveDownloadQuality;

  StreamingQuality getCurrentStreamingQuality() =>
      _networkMonitor.currentNetworkType == NetworkType.wifi
          ? _settings.wifiQuality
          : _settings.mobileDataQuality;

  String getStreamUrlWithQuality(String baseStreamUrl) =>
      _appendQuality(baseStreamUrl, getCurrentStreamingQuality());

  String getDownloadUrlWithQuality(String baseDownloadUrl) =>
      _settings.downloadOriginal
          ? baseDownloadUrl
          : _appendQuality(baseDownloadUrl, _settings.downloadQuality);

  String _appendQuality(String baseUrl, StreamingQuality quality) {
    if (quality == StreamingQuality.high) return baseUrl;
    final sep = baseUrl.contains('?') ? '&' : '?';
    return '$baseUrl${sep}quality=${quality.toApiParam()}';
  }

  void resetToDefaults() {
    _settings = const QualitySettings();
    _settingsController.add(_settings);
  }

  void dispose() {
    _settingsController.close();
    _networkMonitor.dispose();
  }

  QualitySettings _normalize(QualitySettings s) =>
      s.downloadOriginal && s.downloadQuality != StreamingQuality.high
          ? s.copyWith(downloadQuality: StreamingQuality.high)
          : s;
}
