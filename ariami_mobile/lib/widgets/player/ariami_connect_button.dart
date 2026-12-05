import 'package:ariami_core/models/connect_models.dart';
import 'package:flutter/material.dart';

import '../../services/ariami_connect_controller.dart';
import '../common/mini_player_aware_bottom_sheet.dart';

Future<void> showAriamiConnectPicker(BuildContext context) {
  final connect = AriamiConnectController();
  return showAriamiSheet<void>(
    context: context,
    header: const AriamiSheetHeader(
      title: 'Ariami Connect',
      subtitle: 'Move playback between signed-in devices, on LAN or Tailscale.',
    ),
    items: [
      AnimatedBuilder(
        animation: connect,
        builder: (context, _) {
          if (!connect.isConnected) {
            return const ListTile(
              leading: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
              title: Text('Reconnecting to Ariami Connect…'),
            );
          }
          if (connect.devices.isEmpty) {
            return const ListTile(
              leading: Icon(Icons.devices_other_rounded),
              title: Text('No playback devices are online'),
            );
          }
          final thisId = connect.thisDevice?.id;
          final ordered = [...connect.devices]..sort((a, b) {
              if ((a.id == thisId) != (b.id == thisId)) return a.id == thisId ? -1 : 1;
              if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
              return a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final d in ordered) _deviceTile(context, connect, d, d.id == thisId),
              if (connect.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    connect.errorMessage!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}

Widget _deviceTile(
  BuildContext context,
  AriamiConnectController connect,
  AriamiConnectDevice device,
  bool isThisDevice,
) {
  final scheme = Theme.of(context).colorScheme;
  return ListTile(
    leading: Icon(switch (device.type) {
      'tv' => Icons.tv_rounded,
      'desktop' => Icons.computer_rounded,
      _ => Icons.smartphone_rounded,
    }),
    title: Row(
      children: [
        Flexible(child: Text(device.name, overflow: TextOverflow.ellipsis)),
        if (isThisDevice) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Text(
              'This device',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ],
    ),
    subtitle: Text(
      device.isActive
          ? (isThisDevice ? 'Playing on this device' : 'Playing now')
          : (isThisDevice ? 'Tap to play here' : 'Tap to transfer'),
    ),
    trailing: device.isActive
        ? Icon(Icons.graphic_eq_rounded, color: scheme.primary)
        : const Icon(Icons.chevron_right_rounded),
    onTap: device.isActive || connect.activeDeviceId == null ? null : () => connect.transferTo(device.id),
  );
}
