import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/server_info.dart';
import '../../services/api/connection_service.dart';
import '../../services/offline/offline_playback_service.dart';
import '../../services/server_update_service.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../utils/server_disconnect.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/server_update_banner.dart';
import '../../widgets/settings/connection_status_card.dart';
import '../../widgets/settings/settings_section.dart';
import '../../widgets/settings/settings_tile.dart';
import 'settings_ui_helpers.dart';

class RetryConnectionResult {
  const RetryConnectionResult({
    required this.restored,
    required this.didAuthFail,
    this.failureCode,
    this.failureMessage,
  });

  final bool restored;
  final bool didAuthFail;
  final String? failureCode;
  final String? failureMessage;

  factory RetryConnectionResult.fromConnectionService(
    ConnectionService connectionService, {
    required bool restored,
  }) =>
      RetryConnectionResult(
        restored: restored,
        didAuthFail: connectionService.didLastRestoreFailForAuth,
        failureCode: connectionService.lastRestoreFailureCode,
        failureMessage: connectionService.lastRestoreFailureMessage,
      );
}

typedef RetryConnectionAttempt = Future<RetryConnectionResult> Function();

class ConnectionSettingsScreen extends StatefulWidget {
  const ConnectionSettingsScreen({super.key, this.retryConnectionAttempt});

  final RetryConnectionAttempt? retryConnectionAttempt;

  @override
  State<ConnectionSettingsScreen> createState() => _ConnectionSettingsScreenState();
}

class _ConnectionSettingsScreenState extends State<ConnectionSettingsScreen> {
  final _connection = ConnectionService();
  final _offline = OfflinePlaybackService();
  late final Stream<bool> _connectionStream = _connection.connectionStateStream;
  StreamSubscription<OfflineMode>? _offlineSub;

  bool _offlineEnabled = false;
  String? _deviceName;
  bool _revealActive = false;
  bool _revealLan = false;
  bool _revealTailscale = false;

  @override
  void initState() {
    super.initState();
    _offlineEnabled = _offline.isOfflineModeEnabled;
    _connection.getCurrentDeviceName().then((name) {
      if (mounted) setState(() => _deviceName = name);
    });
    _offlineSub = _offline.offlineModeStream.listen((_) {
      if (mounted) setState(() => _offlineEnabled = _offline.isOfflineModeEnabled);
    });
  }

  @override
  void dispose() {
    _offlineSub?.cancel();
    super.dispose();
  }

  Future<void> _retryConnection() async {
    try {
      if (widget.retryConnectionAttempt != null) {
        await widget.retryConnectionAttempt!();
      } else {
        final restored = await _connection.tryRestoreConnection();
        RetryConnectionResult.fromConnectionService(_connection, restored: restored);
      }
    } catch (_) {}
  }

  Future<void> _updateAliases({String? lanAlias, String? tailscaleAlias}) async {
    try {
      await _connection.updateEndpointAliases(
        lanAlias: lanAlias,
        tailscaleAlias: tailscaleAlias,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Endpoint alias updated')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to update alias: $e')),
        );
      }
    }
  }

  Future<void> _showRenameDialog({
    required String title,
    required String hint,
    required String? currentAlias,
    required Future<void> Function(String? newAlias) onSave,
  }) async {
    final controller = TextEditingController(text: currentAlias ?? '');
    String? errorText;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final colorScheme = Theme.of(context).colorScheme;
          return AlertDialog(
            backgroundColor: colorScheme.surface,
            title: Text(title),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Set a friendly display name to hide the raw IP address.',
                  style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  maxLength: 40,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: hint,
                    errorText: errorText,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    if (errorText != null) setDialogState(() => errorText = null);
                  },
                ),
              ],
            ),
            actions: [
              if (currentAlias != null && currentAlias.isNotEmpty)
                TextButton(
                  onPressed: () async {
                    Navigator.of(dialogContext).pop();
                    await onSave(null);
                  },
                  child: Text('Clear', style: TextStyle(color: colorScheme.error)),
                ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  final trimmed = controller.text.trim();
                  if (trimmed.length > 40) {
                    setDialogState(() => errorText = 'Max 40 characters');
                    return;
                  }
                  Navigator.of(dialogContext).pop();
                  await onSave(trimmed.isEmpty ? null : trimmed);
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
  }

  SettingsTile _addressTile({
    required IconData icon,
    required String title,
    required String address,
    required String? alias,
    required bool revealed,
    required VoidCallback onToggleReveal,
    VoidCallback? onRename,
  }) {
    final hasAlias = alias != null && alias.isNotEmpty;
    final revealBtn = hasAlias
        ? IconButton(
            icon: Icon(revealed ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
            tooltip: revealed ? 'Hide address' : 'Reveal address',
            onPressed: onToggleReveal,
          )
        : null;

    return SettingsTile(
      icon: icon,
      title: title,
      subtitle: (hasAlias && !revealed) ? alias : address,
      trailing: onRename == null
          ? revealBtn
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (revealBtn != null) revealBtn,
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  tooltip: 'Rename alias',
                  onPressed: onRename,
                ),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: settingsAppBar(context, 'Connection', chevronBack: false),
      body: ContentWidthLimiter(
        child: ListView(
          padding: EdgeInsets.only(bottom: getMiniPlayerScrollBottomPadding(context) + 20),
          children: [
            StreamBuilder<ServerInfo?>(
              stream: _connection.serverInfoStream,
              initialData: _connection.serverInfo,
              builder: (context, serverSnapshot) {
                final info = serverSnapshot.data;
                return Column(
                  children: [
                    if (_offlineEnabled)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        child: Row(
                          children: [
                            const Icon(Icons.wifi_off_rounded, color: Color(0xFFFFB300), size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'You are offline. Disable Offline Mode in Settings to reconnect, or use Disconnect Server below to reset this device.',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFFFFB300).withValues(alpha: 0.9),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    StreamBuilder<bool>(
                      stream: _connectionStream,
                      initialData: _connection.isConnected,
                      builder: (context, snapshot) {
                        final isConnected = snapshot.data ?? false;
                        return ConnectionStatusCard(
                          status: (!_offlineEnabled && isConnected)
                              ? ConnectionStatus.connected
                              : ConnectionStatus.offline,
                          serverInfo: info,
                          lastSyncTime: DateTime.now(),
                          onRetry: (isConnected || _offlineEnabled) ? null : _retryConnection,
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                    if (_connection.username != null) ...[
                      SettingsSection(
                        title: 'Account',
                        tiles: [
                          SettingsTile(
                            icon: Icons.account_circle_rounded,
                            title: 'Username',
                            subtitle: _connection.username!,
                          ),
                          if ((_connection.userId ?? '').isNotEmpty)
                            SettingsTile(
                              icon: Icons.badge_rounded,
                              title: 'User ID',
                              subtitle: _connection.userId,
                            ),
                          SettingsTile(
                            icon: Icons.smartphone_rounded,
                            title: 'Device',
                            subtitle: _deviceName ?? 'Mobile Device',
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                    ],
                    if (info != null && !_offlineEnabled) ...[
                      SettingsSection(
                        title: 'Server information',
                        tiles: [
                          SettingsTile(icon: Icons.dns_rounded, title: 'Server Name', subtitle: info.name),
                          SettingsTile(
                            icon: info.isUsingLocalNetworkRoute
                                ? Icons.wifi_rounded
                                : Icons.vpn_lock_rounded,
                            title: 'Route',
                            subtitle: info.routeLabel,
                          ),
                          _addressTile(
                            icon: Icons.lan_rounded,
                            title: 'Active Address',
                            address: info.server,
                            alias: info.activeAddressAlias,
                            revealed: _revealActive,
                            onToggleReveal: () => setState(() => _revealActive = !_revealActive),
                          ),
                          if (info.lanServer != null)
                            _addressTile(
                              icon: Icons.home_work_rounded,
                              title: 'LAN Address',
                              address: info.lanServer!,
                              alias: info.lanServerAlias,
                              revealed: _revealLan,
                              onToggleReveal: () => setState(() => _revealLan = !_revealLan),
                              onRename: () => _showRenameDialog(
                                title: 'Rename Local Network Alias',
                                hint: 'e.g. Home LAN',
                                currentAlias: info.lanServerAlias,
                                onSave: (alias) => _updateAliases(
                                  lanAlias: alias,
                                  tailscaleAlias: info.tailscaleServerAlias,
                                ),
                              ),
                            ),
                          if (info.tailscaleServer != null)
                            _addressTile(
                              icon: Icons.public_rounded,
                              title: 'Tailscale Address',
                              address: info.tailscaleServer!,
                              alias: info.tailscaleServerAlias,
                              revealed: _revealTailscale,
                              onToggleReveal: () => setState(() => _revealTailscale = !_revealTailscale),
                              onRename: () => _showRenameDialog(
                                title: 'Rename Tailscale Alias',
                                hint: 'e.g. Away Tailscale',
                                currentAlias: info.tailscaleServerAlias,
                                onSave: (alias) => _updateAliases(
                                  lanAlias: info.lanServerAlias,
                                  tailscaleAlias: alias,
                                ),
                              ),
                            ),
                          SettingsTile(icon: Icons.tag_rounded, title: 'Port', subtitle: '${info.port}'),
                          ListenableBuilder(
                            listenable: ServerUpdateService(),
                            builder: (context, _) {
                              final update = ServerUpdateService().availableUpdate;
                              final hasUpdate = update != null && update.updateAvailable;
                              return SettingsTile(
                                icon: Icons.info_rounded,
                                title: 'Version',
                                subtitle: hasUpdate
                                    ? '${info.version} · v${update.latestVersion} available'
                                    : info.version,
                                trailing: hasUpdate
                                    ? Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFBBF24)
                                              .withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: const Text(
                                          'Update',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFFFBBF24),
                                          ),
                                        ),
                                      )
                                    : null,
                                onTap: hasUpdate
                                    ? () => showServerUpdateSheet(
                                          context,
                                          update: update,
                                          isContainerized: info.isContainerized,
                                        )
                                    : null,
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                    ],
                    if (!_offlineEnabled && _connection.username != null) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: SizedBox(
                          height: 54,
                          child: OutlinedButton.icon(
                            onPressed: () => confirmAndLogout(
                              context,
                              _connection,
                              pushRootRoute: true,
                            ),
                            icon: const Icon(Icons.person_remove_alt_1_rounded, size: 20),
                            label: const Text('Log Out',
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: colorScheme.surface,
                              foregroundColor: colorScheme.onSurface,
                              side: BorderSide(color: colorScheme.outline.withValues(alpha: 0.35)),
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.all(Radius.circular(AppTheme.tileRadius)),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SizedBox(
                        height: 54,
                        child: ElevatedButton.icon(
                          onPressed: () => showDisconnectServerDialog(context),
                          icon: const Icon(Icons.logout_rounded, size: 20),
                          label: const Text('Disconnect Server',
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                          style: disconnectServerButtonStyle(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
