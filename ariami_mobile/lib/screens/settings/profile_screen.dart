import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/api_models.dart';
import '../../services/api/api_client.dart';
import '../../services/api/connection_service.dart';
import '../../services/offline/offline_playback_service.dart';
import '../../services/profile_image_service.dart';
import '../../services/stats/streaming_stats_service.dart';
import '../../utils/image_content_type.dart';
import '../../utils/image_decode.dart';
import '../../utils/image_upload.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/settings/settings_section.dart';
import '../../widgets/settings/settings_tile.dart';
import 'appearance_settings_screen.dart';
import 'settings_ui_helpers.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

enum _AvatarAction { choose, remove }

class _ProfileScreenState extends State<ProfileScreen> {
  final _connection = ConnectionService();
  final _offline = OfflinePlaybackService();
  final _stats = StreamingStatsService();

  StreamSubscription<OfflineMode>? _offlineSub;
  bool _offlineEnabled = false;
  bool _loadingProfile = true;
  bool _loggingOut = false;
  bool _avatarLoading = false;
  bool _avatarUpdating = false;
  String? _profileError;

  String? _username;
  String? _userId;
  String? _deviceName;
  bool _hasAvatar = false;
  int? _avatarUpdatedAt;
  Uint8List? _avatarBytes;

  @override
  void initState() {
    super.initState();
    _offlineEnabled = _offline.isOfflineModeEnabled;
    _username = _connection.username;
    _userId = _connection.userId;

    unawaited(_offline.initialize().then((_) {
      if (mounted) setState(() => _offlineEnabled = _offline.isOfflineModeEnabled);
    }));
    unawaited(_loadProfileSnapshot());
    _offlineSub = _offline.offlineModeStream.listen((_) {
      if (mounted) setState(() => _offlineEnabled = _offline.isOfflineModeEnabled);
    });
  }

  @override
  void dispose() {
    _offlineSub?.cancel();
    super.dispose();
  }

  Future<void> _loadProfileSnapshot() async {
    if (mounted) {
      setState(() {
        _loadingProfile = true;
        _profileError = null;
      });
    }

    var username = _connection.username;
    var userId = _connection.userId;
    String? deviceName;
    var hasAvatar = _hasAvatar;
    var avatarUpdatedAt = _avatarUpdatedAt;
    var avatarBytes = _avatarBytes;

    try {
      deviceName = await _connection.getCurrentDeviceName();
      final api = _connection.apiClient;
      final token = _connection.sessionToken;
      if (api != null && token != null) {
        final me = await api.getCurrentUser(token);
        username = (me['username'] as String?) ?? username;
        userId = (me['userId'] as String?) ?? userId;
        hasAvatar = me['hasAvatar'] == true;
        avatarUpdatedAt = (me['avatarUpdatedAt'] as num?)?.toInt();

        if (hasAvatar) {
          if (avatarBytes == null || avatarUpdatedAt != _avatarUpdatedAt) {
            if (mounted) setState(() => _avatarLoading = true);
            avatarBytes = await api.getCurrentUserAvatar(token);
            hasAvatar = avatarBytes != null;
            if (!hasAvatar) avatarUpdatedAt = null;
            if (avatarBytes != null) unawaited(_mirrorAvatarLocally(avatarBytes));
          }
        } else {
          avatarBytes = null;
          avatarUpdatedAt = null;
          unawaited(_mirrorAvatarLocally(null));
        }

        final serverDevice = (me['deviceName'] as String?)?.trim();
        if (serverDevice != null && serverDevice.isNotEmpty) deviceName = serverDevice;
      }

      if (!mounted) return;
      setState(() {
        _username = username;
        _userId = userId;
        _deviceName = deviceName;
        _hasAvatar = hasAvatar;
        _avatarUpdatedAt = avatarUpdatedAt;
        _avatarBytes = avatarBytes;
        _avatarLoading = false;
        _loadingProfile = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _username = username;
        _userId = userId;
        _deviceName = deviceName;
        _avatarLoading = false;
        _profileError = 'Could not refresh profile details.';
        _loadingProfile = false;
      });
    }
  }

  Future<void> _handleLogout() async {
    if (_loggingOut) return;
    final ok = await confirmAndLogout(
      context,
      _connection,
      onConfirmed: () => setState(() => _loggingOut = true),
    );
    if (!ok && mounted) setState(() => _loggingOut = false);
  }

  String _formatDuration(Duration d) =>
      d.inHours > 0 ? '${d.inHours}h ${d.inMinutes % 60}m' : '${d.inMinutes}m';

  void _toast(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _showAvatarActions() async {
    if (_avatarUpdating) return;
    final err = Theme.of(context).colorScheme.error;
    final action = await showAriamiSheet<_AvatarAction>(
      context: context,
      header: const AriamiSheetHeader(title: 'Profile photo'),
      items: [
        ListTile(
          leading: const Icon(Icons.photo_library_rounded),
          title: const Text('Choose photo'),
          onTap: () => Navigator.of(context).pop(_AvatarAction.choose),
        ),
        if (_hasAvatar)
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: err),
            title: Text('Remove photo', style: TextStyle(color: err)),
            onTap: () => Navigator.of(context).pop(_AvatarAction.remove),
          ),
      ],
    );
    if (!mounted || action == null) return;
    await (action == _AvatarAction.choose ? _handleChooseAvatar() : _handleRemoveAvatar());
  }

  Future<void> _runAvatarMutation({
    required String offlineMsg,
    required String errorFallback,
    required Future<void> Function(ApiClient api, String token) action,
  }) async {
    final api = _connection.apiClient;
    final token = _connection.sessionToken;
    if (api == null || token == null) {
      _toast(offlineMsg);
      return;
    }
    setState(() => _avatarUpdating = true);
    try {
      await action(api, token);
    } catch (e) {
      if (!mounted) return;
      setState(() => _avatarUpdating = false);
      _toast(_friendlyAvatarError(e, errorFallback));
    }
  }

  Future<void> _handleChooseAvatar() async {
    if (_connection.apiClient == null || _connection.sessionToken == null) {
      _toast('Connect to Ariami to update your photo.');
      return;
    }

    PlatformFile? file;
    try {
      file = await FilePicker.pickFile(type: FileType.image);
    } catch (_) {
      _toast('Could not open the photo picker.');
      return;
    }
    if (!mounted || file == null) return;

    Uint8List? picked;
    try {
      picked = await file.readAsBytes();
    } catch (_) {}
    if (!mounted || picked == null) {
      _toast('Could not read that photo.');
      return;
    }

    final bytes = await downscaleIfOversized(picked);
    if (!mounted) return;
    if (bytes.lengthInBytes > maxImageUploadBytes) {
      _toast('Choose an image under 5 MB.');
      return;
    }
    final contentType = detectImageContentType(
      bytes,
      file.name.isNotEmpty ? file.name : file.path,
      jpegPngOnly: true,
    );
    if (contentType == null) {
      _toast('Choose a JPG or PNG image.');
      return;
    }

    await _runAvatarMutation(
      offlineMsg: 'Connect to Ariami to update your photo.',
      errorFallback: 'Could not update your profile photo.',
      action: (api, token) async {
        final response = await api.uploadCurrentUserAvatar(
          token,
          bytes: bytes,
          contentType: contentType,
        );
        Uint8List? fresh;
        try {
          fresh = await api.getCurrentUserAvatar(token);
        } catch (_) {}
        if (!mounted) return;
        final resolved = fresh ?? bytes;
        setState(() {
          _hasAvatar = true;
          _avatarBytes = resolved;
          _avatarUpdatedAt = (response['avatarUpdatedAt'] as num?)?.toInt() ??
              DateTime.now().millisecondsSinceEpoch;
          _avatarUpdating = false;
          _profileError = null;
        });
        unawaited(_mirrorAvatarLocally(resolved));
        _toast('Profile photo updated.');
      },
    );
  }

  Future<void> _handleRemoveAvatar() => _runAvatarMutation(
        offlineMsg: 'Connect to Ariami to remove your photo.',
        errorFallback: 'Could not remove your profile photo.',
        action: (api, token) async {
          await api.deleteCurrentUserAvatar(token);
          if (!mounted) return;
          setState(() {
            _hasAvatar = false;
            _avatarUpdatedAt = null;
            _avatarBytes = null;
            _avatarUpdating = false;
            _profileError = null;
          });
          unawaited(_mirrorAvatarLocally(null));
          _toast('Profile photo removed.');
        },
      );

  Future<void> _mirrorAvatarLocally(Uint8List? bytes) async {
    try {
      final service = ProfileImageService();
      if (bytes == null) {
        await service.removeImage();
      } else {
        await service.setImageBytes(bytes, extension: hasPngSignature(bytes) ? 'png' : 'jpg');
      }
    } catch (_) {}
  }

  String _friendlyAvatarError(Object error, String fallback) {
    if (error is ApiException) {
      if (error.code == ApiErrorCodes.invalidRequest) return 'Choose a JPG or PNG image.';
      final lower = error.message.toLowerCase();
      if (lower.contains('large') || lower.contains('size')) return 'Choose an image under 5 MB.';
      if (error.message.trim().isNotEmpty) return error.message;
    }
    return fallback;
  }

  Widget _buildHeader(String username) {
    final cs = Theme.of(context).colorScheme;
    final img = _avatarBytes == null ? null : avatarImage(MemoryImage(_avatarBytes!));
    final busy = _avatarLoading || _avatarUpdating;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: _hasAvatar ? 'Change profile photo' : 'Add profile photo',
            child: InkWell(
              onTap: busy ? null : _showAvatarActions,
              customBorder: const CircleBorder(),
              child: SizedBox(
                width: 80,
                height: 80,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CircleAvatar(
                        radius: 36,
                        backgroundImage: img,
                        backgroundColor: cs.surfaceContainerHighest,
                        child: img == null
                            ? Text(
                                username.isNotEmpty ? username[0].toUpperCase() : '?',
                                style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: cs.onSurface),
                              )
                            : null,
                      ),
                    ),
                    if (busy)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.35),
                            shape: BoxShape.circle,
                          ),
                          child: const Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.5),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: cs.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: cs.surface, width: 3),
                        ),
                        child: Icon(
                          _hasAvatar ? Icons.edit_rounded : Icons.add_photo_alternate_rounded,
                          color: cs.onPrimary,
                          size: 16,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(username, style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: cs.onSurface)),
                const SizedBox(height: 4),
                Text(
                  _loadingProfile ? 'Refreshing profile...' : 'Your account hub',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: cs.onSurface.withValues(alpha: 0.7),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final username = (_username?.trim().isNotEmpty ?? false) ? _username! : 'Guest';
    final info = _connection.serverInfo;

    return Scaffold(
      appBar: settingsAppBar(
        context,
        'Profile',
        chevronBack: false,
        actions: [
          IconButton(
            icon: Icon(Icons.refresh_rounded, color: isDark ? Colors.white : Colors.black),
            onPressed: _loadProfileSnapshot,
            tooltip: 'Refresh profile',
          ),
        ],
      ),
      body: ContentWidthLimiter(
        child: ListView(
          padding: EdgeInsets.only(bottom: getMiniPlayerScrollBottomPadding(context)),
          children: [
            _buildHeader(username),
            if (_profileError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  _profileError!,
                  style: TextStyle(fontSize: 13, color: isDark ? Colors.orange[300] : const Color(0xFFB26A00)),
                ),
              ),
            SettingsSection(
              title: 'Profile snapshot',
              tiles: [
                SettingsTile(icon: Icons.account_circle_rounded, title: 'Username', subtitle: username),
                if (_userId != null && _userId!.isNotEmpty)
                  SettingsTile(
                    icon: Icons.badge_rounded,
                    title: 'User ID',
                    subtitle: _userId!,
                    trailing: IconButton(
                      icon: const Icon(Icons.copy_rounded),
                      onPressed: () => Clipboard.setData(ClipboardData(text: _userId!)),
                      tooltip: 'Copy user ID',
                    ),
                  ),
                SettingsTile(icon: Icons.smartphone_rounded, title: 'Device', subtitle: _deviceName ?? 'Mobile Device'),
                SettingsTile(
                  icon: _offlineEnabled
                      ? Icons.wifi_off_rounded
                      : (_connection.isConnected ? Icons.cloud_done_rounded : Icons.cloud_off_rounded),
                  title: 'Connection',
                  subtitle: _offlineEnabled
                      ? 'Offline mode enabled'
                      : (_connection.isConnected ? 'Connected' : 'Disconnected'),
                ),
                if (!_offlineEnabled && info != null)
                  SettingsTile(
                    icon: info.isUsingLocalNetworkRoute ? Icons.wifi_rounded : Icons.vpn_lock_rounded,
                    title: 'Route',
                    subtitle: info.routeLabel,
                  ),
              ],
            ),
            ListenableBuilder(
              listenable: _stats,
              builder: (context, _) {
                final totals = _stats.getTotalStats();
                final avg = _stats.getAverageDailyTime();
                final topSong = _stats.getTopSongs(limit: 1).firstOrNull;
                final topArtist = _stats.getTopArtists(limit: 1).firstOrNull;
                return SettingsSection(
                  title: 'Listening snapshot',
                  tiles: [
                    SettingsTile(
                      icon: Icons.schedule_rounded,
                      title: 'Total Playtime',
                      subtitle: _formatDuration(totals.totalTimeStreamed),
                    ),
                    SettingsTile(
                      icon: Icons.music_note_rounded,
                      title: 'Songs Played',
                      subtitle: '${totals.totalSongsPlayed}',
                    ),
                    SettingsTile(
                      icon: Icons.trending_up_rounded,
                      title: 'Avg Daily Listening',
                      subtitle: _formatDuration(avg.perActiveDay),
                    ),
                    SettingsTile(
                      icon: Icons.person_rounded,
                      title: 'Top Artist',
                      subtitle: topArtist == null
                          ? 'No listening data yet'
                          : '${topArtist.artistName} - ${topArtist.formattedTime}',
                    ),
                    SettingsTile(
                      icon: Icons.audiotrack_rounded,
                      title: 'Top Song',
                      subtitle: topSong == null
                          ? 'No listening data yet'
                          : '${topSong.songTitle ?? 'Unknown Song'} - ${topSong.formattedTime}',
                    ),
                  ],
                );
              },
            ),
            SettingsSection(
              title: 'Quick actions',
              tiles: [
                SettingsTile(
                  icon: Icons.palette_rounded,
                  title: 'Appearance',
                  subtitle: 'Customize app colors and theme',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AppearanceSettingsScreen()),
                  ),
                ),
                SettingsTile(
                  icon: Icons.bar_chart_rounded,
                  title: 'Listening Stats',
                  subtitle: 'Open full listening insights',
                  onTap: () => Navigator.of(context).pushNamed('/stats'),
                ),
                SettingsTile(
                  icon: Icons.explore_rounded,
                  title: 'Discover Music',
                  subtitle: 'Find music based on your Ariami listening',
                  onTap: () => Navigator.of(context).pushNamed('/discover'),
                ),
                SettingsTile(
                  icon: Icons.cloud_done_rounded,
                  title: 'Connection Settings',
                  subtitle: 'Manage connection, account and server',
                  onTap: () => Navigator.of(context).pushNamed('/connection'),
                ),
                SettingsTile(
                  icon: Icons.import_export_rounded,
                  title: 'Import / Export',
                  subtitle: 'Back up or restore playlists and stats',
                  onTap: () => Navigator.of(context).pushNamed('/import-export'),
                ),
                SettingsTile(
                  icon: Icons.logout_rounded,
                  iconColor: const Color(0xFFFF4B4B),
                  title: _loggingOut ? 'Logging Out...' : 'Log Out',
                  subtitle: 'End this session on this device',
                  onTap: _loggingOut ? null : _handleLogout,
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}
