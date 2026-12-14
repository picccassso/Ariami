import 'dart:async';
import 'dart:io' show Platform;
import 'package:ariami_core/models/connect_models.dart';
import 'package:ariami_core/models/library_curation.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../models/download_task.dart';
import '../../services/api/connection_service.dart';
import '../../services/ariami_connect_controller.dart';
import '../../services/curation/library_curation_service.dart';
import '../../services/download/download_manager.dart';
import '../../services/library/library_repository.dart';
import '../../services/offline/offline_manual_reconnect.dart';
import '../../services/offline/offline_playback_service.dart';
import '../../services/playlist_service.dart';
import '../../services/profile_image_service.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/settings/settings_section.dart';
import '../../widgets/settings/settings_tile.dart';
import '../curation/curate_library_screen.dart';
import '../settings/stats/wrapped/wrapped_palettes.dart';
import '../settings/stats/wrapped/wrapped_story_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _offline = OfflinePlaybackService();
  final _connection = ConnectionService();
  final _profileImage = ProfileImageService();
  final _connect = AriamiConnectController();

  String _version = 'Loading...';
  bool _isOfflineMode = false;
  bool _isReconnecting = false;
  StreamSubscription<OfflineMode>? _offlineSub;

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _initOfflineService();
    unawaited(_profileImage.initialize());
  }

  @override
  void dispose() {
    _offlineSub?.cancel();
    super.dispose();
  }

  Future<void> _initOfflineService() async {
    setState(() => _isOfflineMode = _offline.isOfflineModeEnabled);
    await _offline.initialize();
    if (mounted) setState(() => _isOfflineMode = _offline.isOfflineModeEnabled);
    _offlineSub = _offline.offlineModeStream.listen((_) {
      if (mounted) setState(() => _isOfflineMode = _offline.isOfflineModeEnabled);
    });
  }

  Future<void> _loadVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) setState(() => _version = info.version);
    } catch (_) {
      if (mounted) setState(() => _version = 'Unknown');
    }
  }

  void _snack(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  static String _plural(int n, String word) => '$n ${n == 1 ? word : '${word}s'}';

  Future<void> _cleanUpUnavailableSongs() async {
    if (_offline.isOffline) {
      return _snack('Connect to your server first — cleanup needs a fresh library.');
    }
    final repo = LibraryRepository();
    if (!await repo.hasCompletedBootstrap()) {
      return _snack('Library has not finished syncing yet.');
    }
    final librarySongs = await repo.getSongs();
    if (librarySongs.isEmpty) {
      return _snack('Library has not finished syncing yet.');
    }

    final downloadedIds = {
      for (final t in DownloadManager().queue)
        if (t.status == DownloadStatus.completed) t.songId,
    };
    final playlists = PlaylistService();
    final preview = await playlists.previewUnavailableSongCleanup(
      librarySongs: librarySongs,
      downloadedSongIds: downloadedIds,
    );
    if (!mounted) return;
    if (preview.isEmpty) {
      return _snack('No unavailable songs found — playlists are clean.');
    }

    final confirmed = await showConfirmDialog(
      context,
      title: 'Clean Up Playlists?',
      message:
          'Remove ${_plural(preview.songCount, 'unavailable song')} from '
          '${_plural(preview.playlistCount, 'playlist')}?\n\n'
          'These entries no longer exist on the server and cannot play. '
          'Imported playlists will sync the change back to the server.',
      confirmLabel: 'Remove',
    );
    if (confirmed != true || !mounted) return;

    final result = await playlists.removeUnavailableSongs(
      librarySongs: librarySongs,
      downloadedSongIds: downloadedIds,
    );
    _snack(
      result.isEmpty
          ? 'Nothing left to remove — playlists are clean.'
          : 'Removed ${_plural(result.songCount, 'song')} from '
              '${_plural(result.playlistCount, 'playlist')}.',
    );
  }

  Future<void> _showRenameDeviceDialog() async {
    final currentName = _connect.thisDevice?.name ?? '';
    final controller = TextEditingController(text: currentName);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename this device'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: kMaxDeviceDisplayNameLength,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Device name',
            hintText: "e.g. Alex's Phone",
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(controller.text), child: const Text('Rename')),
        ],
      ),
    );
    controller.dispose();
    final normalized = normalizeDeviceDisplayName(name);
    if (normalized != null && normalized != currentName) {
      _connect.renameThisDevice(normalized);
    }
  }

  String get _offlineSubtitle => switch (_offline.offlineMode) {
        OfflineMode.online => 'Connected to server',
        OfflineMode.manualOffline => 'Manually disconnected',
        OfflineMode.autoOffline => 'Connection lost - will auto-reconnect',
      };

  Future<void> _handleOfflineModeToggle(bool enabled) async {
    if (enabled) {
      await _offline.setManualOfflineMode(true);
      await _connection.disconnect(isManual: true);
      if (mounted) setState(() => _isOfflineMode = true);
      return;
    }
    setState(() => _isReconnecting = true);
    final outcome = await reconnectFromManualOffline(offline: _offline, connection: _connection);
    if (!mounted) return;
    setState(() {
      _isReconnecting = false;
      if (outcome != ManualOfflineReconnectOutcome.networkFailure) _isOfflineMode = false;
    });
  }

  SettingsTile _navTile(IconData icon, String title, String subtitle, String route) => SettingsTile(
        icon: icon,
        title: title,
        subtitle: subtitle,
        onTap: () => Navigator.of(context).pushNamed(route),
      );

  Widget _buildProfileHeader() {
    final scheme = Theme.of(context).colorScheme;
    final username = _connection.username ?? 'Guest';
    final image = _profileImage.imageProvider;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => Navigator.of(context).pushNamed('/profile'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
          child: Row(
            children: [
              CircleAvatar(
                radius: 36,
                backgroundImage: image,
                backgroundColor: scheme.surfaceContainerHighest,
                child: image == null
                    ? Text(
                        username.isNotEmpty ? username[0].toUpperCase() : '?',
                        style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: scheme.onSurface),
                      )
                    : null,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(username, style: AppTheme.heading(24, color: context.colors.textPrimary)),
                    const SizedBox(height: 2),
                    Text('View profile', style: TextStyle(fontSize: 14, color: context.colors.textSecondary)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: context.colors.textSecondary, size: 22),
            ],
          ),
        ),
      ),
    );
  }

  void _showAboutDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('About Ariami'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Ariami music streaming'),
            const SizedBox(height: 4),
            Text('Version $_version', style: const TextStyle(fontFeatures: AppTheme.tabular)),
            const SizedBox(height: 12),
            const Text('A music streaming application with offline support.'),
          ],
        ),
        actions: [TextButton(onPressed: Navigator.of(ctx).pop, child: const Text('Close'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Settings'),
        titleTextStyle: AppTheme.display(36, color: context.colors.textPrimary),
        toolbarHeight: 68,
        centerTitle: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ContentWidthLimiter(
        child: ListenableBuilder(
          listenable: Listenable.merge([_profileImage, _connect, LibraryCurationService()]),
          builder: (context, _) => ListView(
            padding: EdgeInsets.only(bottom: getMiniPlayerScrollBottomPadding(context)),
            children: [
              _buildProfileHeader(),
              SettingsSection(
                title: 'General',
                tiles: [
                  _navTile(Icons.manage_search_rounded, 'General', 'Search mode and recent searches limit', '/general'),
                  SettingsTile(
                    icon: Icons.tune_rounded,
                    title: 'Curate My Library',
                    subtitle: UserLibraryCuration.formatSummaryLabel(LibraryCurationService().curation.toSummaryJson()),
                    onTap: _isOfflineMode ? null : () => CurateLibraryScreen.open(context),
                  ),
                ],
              ),
              SettingsSection(
                title: 'Connection',
                tiles: [
                  _navTile(Icons.cloud_done_rounded, 'Connection Status', 'View server connection details', '/connection'),
                  SettingsTile(
                    icon: Icons.badge_rounded,
                    title: 'Device Name',
                    subtitle: _connect.isConnected
                        ? (_connect.thisDevice?.name ?? 'This device')
                        : 'Connect to your server to rename this device',
                    onTap: _connect.isConnected ? _showRenameDeviceDialog : null,
                  ),
                  SettingsTile(
                    icon: Icons.wifi_off_rounded,
                    title: 'Offline Mode',
                    subtitle: _isReconnecting ? 'Reconnecting...' : _offlineSubtitle,
                    trailing: _isReconnecting
                        ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                        : Switch(
                            value: _isOfflineMode,
                            activeThumbColor: scheme.onPrimary,
                            activeTrackColor: scheme.primary,
                            inactiveThumbColor: scheme.onSurfaceVariant,
                            inactiveTrackColor: scheme.surfaceContainerHighest,
                            onChanged: _handleOfflineModeToggle,
                          ),
                  ),
                ],
              ),
              SettingsSection(
                title: 'Audio',
                tiles: [
                  _navTile(Icons.play_circle_outline_rounded, 'Playback', 'Gapless, play button behaviour and equalizer', '/playback'),
                  _navTile(Icons.high_quality_rounded, 'Streaming Quality', 'Configure audio quality settings', '/quality'),
                ],
              ),
              SettingsSection(
                title: 'Downloads',
                tiles: [
                  _navTile(Icons.download_rounded, 'Manage Downloads', 'View storage and downloaded songs', '/downloads'),
                  _navTile(Icons.import_export_rounded, 'Import / Export', 'Import or Export Stats & Playlists', '/import-export'),
                  SettingsTile(
                    icon: Icons.playlist_remove_rounded,
                    title: 'Clean Up Playlists',
                    subtitle: 'Remove songs that are no longer on the server',
                    onTap: _cleanUpUnavailableSongs,
                  ),
                ],
              ),
              SettingsSection(
                title: 'Streaming stats',
                tiles: [
                  _navTile(Icons.bar_chart_rounded, 'Listening Statistics', 'View your listening habits', '/stats'),
                  SettingsTile(
                    icon: Icons.auto_awesome_rounded,
                    title: 'Ariami Wrapped',
                    subtitle: isWrappedSeasonNow()
                        ? 'View your ${wrappedTargetYear()} year in review'
                        : 'Preview your ${wrappedTargetYear()} listening year so far',
                    onTap: _isOfflineMode
                        ? null
                        : () => unawaited(openAriamiWrapped(context: context)),
                  ),
                  _navTile(Icons.explore_rounded, 'Discover Music', 'Recommendations from your Ariami listening', '/discover'),
                  _navTile(Icons.history_rounded, 'Recently Played', 'Revisit your listening history', '/recently-played'),
                ],
              ),
              if (!Platform.isIOS)
                SettingsSection(
                  title: 'Ariami TV',
                  tiles: [
                    _navTile(
                      Icons.tv_rounded,
                      'Activate TV License',
                      'Unlock your TVs with a license key — no typing on the TV',
                      '/tv-license',
                    ),
                  ],
                ),
              SettingsSection(
                title: 'About',
                tiles: [
                  SettingsTile(icon: Icons.info_outline_rounded, title: 'Version', subtitle: _version, onTap: _showAboutDialog),
                  SettingsTile(
                    icon: Icons.description_outlined,
                    title: 'Licenses',
                    subtitle: 'Third-party licenses',
                    onTap: () => showLicensePage(context: context),
                  ),
                ],
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}
