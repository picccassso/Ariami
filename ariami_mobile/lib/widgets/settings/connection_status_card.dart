import 'package:flutter/material.dart';
import '../../models/server_info.dart';
import '../../utils/constants.dart';

enum ConnectionStatus { connected, connecting, offline, error }

class ConnectionStatusCard extends StatelessWidget {
  final ConnectionStatus status;
  final ServerInfo? serverInfo;
  final String? errorMessage;
  final DateTime? lastSyncTime;
  final VoidCallback? onRetry;

  const ConnectionStatusCard({
    super.key,
    required this.status,
    this.serverInfo,
    this.errorMessage,
    this.lastSyncTime,
    this.onRetry,
  });

  static const _errorRed = Color(0xFFFF4B4B);

  Color _statusColor(bool isDark) => switch (status) {
        ConnectionStatus.connected => isDark ? Colors.white : Colors.black,
        ConnectionStatus.connecting => Colors.white,
        ConnectionStatus.offline => isDark ? Colors.grey[800]! : Colors.grey[300]!,
        ConnectionStatus.error => _errorRed,
      };

  String get _statusText => switch (status) {
        ConnectionStatus.connected => 'Connected',
        ConnectionStatus.connecting => 'Connecting...',
        ConnectionStatus.offline => 'Offline',
        ConnectionStatus.error => 'Connection Error',
      };

  String get _lastSyncText {
    if (lastSyncTime == null) return 'Never synced';
    final diff = DateTime.now().difference(lastSyncTime!);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} hour${diff.inHours > 1 ? 's' : ''} ago';
    return '${diff.inDays} day${diff.inDays > 1 ? 's' : ''} ago';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : Colors.black;
    final muted = isDark ? Colors.grey[700] : Colors.grey[400];
    final routeFg = isDark ? Colors.white70 : Colors.black87;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _statusColor(isDark),
              boxShadow: status == ConnectionStatus.connected
                  ? [BoxShadow(color: fg.withValues(alpha: 0.5), blurRadius: 8)]
                  : null,
            ),
          ),
          const SizedBox(width: 12),
          Text(_statusText, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
        ]),
        const SizedBox(height: 24),
        if (serverInfo != null) ...[
          Text(
            serverInfo!.name,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: fg, letterSpacing: -0.5),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1D1D1D) : Colors.white,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: isDark ? const Color(0xFF2A2A2A) : const Color(0xFFE5E5E5)),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(
                serverInfo!.isUsingLocalNetworkRoute ? Icons.wifi_rounded : Icons.vpn_lock_rounded,
                size: 16,
                color: routeFg,
              ),
              const SizedBox(width: 8),
              Text(
                'Route: ${serverInfo!.routeLabel}',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: routeFg),
              ),
            ]),
          ),
          const SizedBox(height: 20),
        ],
        Row(children: [
          Icon(Icons.schedule_rounded, size: 14, color: muted),
          const SizedBox(width: 8),
          Text('Last synced: $_lastSyncText', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: muted)),
        ]),
        if (status == ConnectionStatus.error && errorMessage != null) ...[
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _errorRed.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(AppTheme.tileRadius),
              border: Border.all(color: _errorRed.withValues(alpha: 0.2)),
            ),
            child: Text(errorMessage!, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _errorRed)),
          ),
        ],
        if ((status == ConnectionStatus.error || status == ConnectionStatus.offline) && onRetry != null) ...[
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 20),
              label: const Text('Retry connection', style: TextStyle(fontWeight: FontWeight.w600)),
              style: ElevatedButton.styleFrom(
                backgroundColor: fg,
                foregroundColor: isDark ? Colors.black : Colors.white,
                elevation: 0,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(AppTheme.tileRadius)),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}
