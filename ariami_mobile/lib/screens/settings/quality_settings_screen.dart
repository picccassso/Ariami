import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/quality_settings.dart';
import '../../services/quality/network_monitor_service.dart';
import '../../services/quality/quality_settings_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/settings/option_sheet.dart';
import '../../widgets/settings/settings_header.dart';
import 'settings_ui_helpers.dart';

class QualitySettingsScreen extends StatefulWidget {
  const QualitySettingsScreen({super.key});

  @override
  State<QualitySettingsScreen> createState() => _QualitySettingsScreenState();
}

class _QualitySettingsScreenState extends State<QualitySettingsScreen> {
  static const _qualityInfoItems = [
    (
      'Original (Source File)',
      'Source audio file without conversion. Used for Original downloads and High quality streaming.',
    ),
    (
      'High (192 kbps)',
      'High bitrate audio conversion. Used for high-fidelity offline downloads.',
    ),
    (
      'Medium (128 kbps)',
      'Good quality, balanced storage and data usage (~40% smaller).',
    ),
    (
      'Low (64 kbps)',
      'Acceptable quality, smallest file size and data usage (~80% smaller).',
    ),
  ];

  final _qualityService = QualitySettingsService();
  final _networkMonitor = NetworkMonitorService();

  late QualitySettings _settings;
  bool _isLoading = true;

  StreamSubscription<QualitySettings>? _settingsSub;
  StreamSubscription<NetworkType>? _networkSub;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _settingsSub?.cancel();
    _networkSub?.cancel();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    await _qualityService.initialize();
    await _networkMonitor.initialize();
    if (!mounted) return;

    setState(() {
      _settings = _qualityService.settings;
      _isLoading = false;
    });
    _settingsSub ??= _qualityService.settingsStream.listen((settings) {
      if (mounted) setState(() => _settings = settings);
    });
    _networkSub ??= _qualityService.networkTypeStream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _applyUpdate(Future<void> Function() update) async {
    await update();
    if (mounted) setState(() => _settings = _qualityService.settings);
  }

  IconData _streamingQualityIcon(StreamingQuality quality) => switch (quality) {
        StreamingQuality.high => Icons.high_quality_rounded,
        StreamingQuality.medium => Icons.sd_rounded,
        StreamingQuality.low => Icons.data_saver_on_rounded,
      };

  Widget _settingRow({
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? trailing,
    VoidCallback? onTap,
    bool singleLineSubtitle = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, color: colorScheme.onSurface, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: singleLineSubtitle ? 1 : null,
                  overflow: singleLineSubtitle ? TextOverflow.ellipsis : null,
                  style: TextStyle(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(onTap: onTap, child: content),
    );
  }

  Widget _qualityPickerRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required String valueLabel,
    required VoidCallback onTap,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return _settingRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      singleLineSubtitle: true,
      onTap: onTap,
      trailing: Flexible(
        child: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  valueLabel,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right_rounded, color: colorScheme.onSurfaceVariant, size: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNetworkRow() {
    final networkType = _networkMonitor.currentNetworkType;
    final (icon, label) = switch (networkType) {
      NetworkType.wifi => (Icons.wifi_rounded, 'WiFi Connected'),
      NetworkType.mobile => (Icons.signal_cellular_alt_rounded, 'Cellular Data'),
      NetworkType.none => (Icons.signal_wifi_off_rounded, 'Offline'),
    };
    return _settingRow(
      icon: icon,
      title: label,
      subtitle: 'Currently ${_qualityService.getCurrentStreamingQuality().displayName.toLowerCase()}',
      trailing: networkType != NetworkType.none
          ? Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.tertiary,
                shape: BoxShape.circle,
              ),
            )
          : null,
    );
  }

  Widget _buildInfoSection() {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 24, color: colorScheme.onSurface),
              const SizedBox(width: 16),
              Text(
                'System info',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.only(left: 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (title, description) in _qualityInfoItems) ...[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 4),
                Text(
                  'Lower quality settings reduce data usage and storage size. Offline downloads can be saved at Original or converted to High, Medium, or Low.',
                  style: TextStyle(
                    fontSize: 13,
                    fontStyle: FontStyle.italic,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: settingsAppBar(context, 'Streaming Quality'),
      body: ContentWidthLimiter(
        child: _isLoading
            ? Center(child: CircularProgressIndicator(color: colorScheme.primary))
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  getMiniPlayerScrollBottomPadding(context) + 20,
                ),
                children: [
                  _buildNetworkRow(),
                  const SizedBox(height: 12),
                  const SettingsHeader('Streaming quality'),
                  _qualityPickerRow(
                    icon: Icons.wifi_rounded,
                    title: 'WiFi',
                    subtitle: 'Highest quality when on WiFi',
                    valueLabel: _settings.wifiQuality.displayName,
                    onTap: () => showOptionSheet<StreamingQuality>(
                      context,
                      header: 'WiFi quality',
                      values: StreamingQuality.values,
                      current: _settings.wifiQuality,
                      iconOf: _streamingQualityIcon,
                      titleOf: (q) => q.displayName,
                      subtitleOf: (q) => q.description,
                      onSelected: (q) => _applyUpdate(() => _qualityService.setWifiQuality(q)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _qualityPickerRow(
                    icon: Icons.signal_cellular_alt_rounded,
                    title: 'Mobile Data',
                    subtitle: 'Save bandwidth on cellular',
                    valueLabel: _settings.mobileDataQuality.displayName,
                    onTap: () => showOptionSheet<StreamingQuality>(
                      context,
                      header: 'Mobile Data quality',
                      values: StreamingQuality.values,
                      current: _settings.mobileDataQuality,
                      iconOf: _streamingQualityIcon,
                      titleOf: (q) => q.displayName,
                      subtitleOf: (q) => q.description,
                      onSelected: (q) =>
                          _applyUpdate(() => _qualityService.setMobileDataQuality(q)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  _settingRow(
                    icon: Icons.download_for_offline_rounded,
                    title: 'Prefer Local When Online',
                    subtitle: 'Play downloaded or cached files even when connected',
                    onTap: () => _applyUpdate(
                      () => _qualityService
                          .setPreferLocalWhenOnline(!_settings.preferLocalWhenOnline),
                    ),
                    trailing: Switch(
                      value: _settings.preferLocalWhenOnline,
                      onChanged: (v) =>
                          _applyUpdate(() => _qualityService.setPreferLocalWhenOnline(v)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const SettingsHeader('Download quality'),
                  _qualityPickerRow(
                    icon: Icons.file_download_outlined,
                    title: 'Downloads',
                    subtitle: 'Quality for offline playback',
                    valueLabel: _settings.effectiveDownloadQuality.displayName,
                    onTap: () => showOptionSheet<DownloadQuality>(
                      context,
                      header: 'Download quality',
                      values: DownloadQuality.values,
                      current: _settings.effectiveDownloadQuality,
                      iconOf: downloadQualityIcon,
                      titleOf: (q) => q.displayName,
                      subtitleOf: (q) => q.description,
                      onSelected: (q) =>
                          _applyUpdate(() => _qualityService.setDownloadQualityOption(q)),
                    ),
                  ),
                  const SizedBox(height: 24),
                  _buildInfoSection(),
                ],
              ),
      ),
    );
  }
}
