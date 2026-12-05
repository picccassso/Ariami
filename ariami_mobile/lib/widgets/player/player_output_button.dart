import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../services/ariami_connect_controller.dart';
import '../../services/cast/chrome_cast_service.dart';
import '../../services/playback_manager.dart';
import '../../utils/constants.dart';
import '../common/mini_player_aware_bottom_sheet.dart';
import 'ariami_connect_button.dart';

enum _OutputTarget { ariamiConnect, googleCast }

String? connectedOutputDeviceName(PlaybackManager playbackManager) {
  final cast = ChromeCastService();
  if (cast.isConnected) return cast.connectedDeviceName ?? 'Google Cast';
  return playbackManager.isConnectRemoteActive ? playbackManager.connectRemoteDeviceName : null;
}

class PlayerOutputPill extends StatelessWidget {
  const PlayerOutputPill({
    super.key,
    required this.playbackManager,
    this.iconSize = 18,
    this.compact = false,
    this.horizontalPadding = 0,
  });

  final PlaybackManager playbackManager;
  final double iconSize, horizontalPadding;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final fg = context.colors.textPrimary;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.12)),
      ),
      child: PlayerOutputButton(
        playbackManager: playbackManager,
        fallbackLabel: 'Ariami Connect',
        iconSize: iconSize,
        compact: compact,
      ),
    );
  }
}

class PlayerOutputCaption extends StatelessWidget {
  final PlaybackManager playbackManager;
  const PlayerOutputCaption({super.key, required this.playbackManager});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([ChromeCastService(), AriamiConnectController(), playbackManager]),
        builder: (context, _) {
          final name = connectedOutputDeviceName(playbackManager);
          return AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: double.infinity,
              child: name == null
                  ? null
                  : Text(
                      'Playing on $name',
                      key: const ValueKey('player-output-caption'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .labelMedium
                          ?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w600),
                    ),
            ),
          );
        },
      );
}

class PlayerOutputButton extends StatefulWidget {
  final PlaybackManager playbackManager;
  final bool showDeviceName, compact;
  final String? fallbackLabel;
  final Color? connectedColor, disconnectedColor;
  final double iconSize;

  const PlayerOutputButton({
    super.key,
    required this.playbackManager,
    this.showDeviceName = true,
    this.fallbackLabel,
    this.connectedColor,
    this.disconnectedColor,
    this.iconSize = 24,
    this.compact = false,
  });

  @override
  State<PlayerOutputButton> createState() => _PlayerOutputButtonState();
}

class _PlayerOutputButtonState extends State<PlayerOutputButton> {
  final _cast = ChromeCastService();
  final _connect = AriamiConnectController();

  @override
  void initState() {
    super.initState();
    _cast.initialize();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_cast, _connect, widget.playbackManager]),
        builder: (context, _) {
          final name = connectedOutputDeviceName(widget.playbackManager);
          final connected = name != null;
          final scheme = Theme.of(context).colorScheme;
          final fg = connected
              ? widget.connectedColor ?? scheme.primary
              : widget.disconnectedColor ?? scheme.onSurface.withValues(alpha: 0.9);
          final label = name ?? widget.fallbackLabel;

          return Semantics(
            button: true,
            label: name == null ? 'Choose playback device' : 'Playing on $name. Choose playback device',
            child: TextButton(
              key: const ValueKey('player-output-button'),
              onPressed: _showOutputPicker,
              style: TextButton.styleFrom(
                foregroundColor: fg,
                minimumSize: widget.compact ? const Size(36, 36) : const Size(48, 48),
                padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 12),
                tapTargetSize: widget.compact ? MaterialTapTargetSize.shrinkWrap : MaterialTapTargetSize.padded,
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(connected ? Icons.devices_rounded : Icons.devices_outlined, size: widget.iconSize),
                if (widget.showDeviceName && label != null) ...[
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: widget.compact ? 12 : 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ]),
            ),
          );
        },
      );

  Future<void> _showOutputPicker() async {
    final target = await showAriamiSheet<_OutputTarget>(
      context: context,
      header: const AriamiSheetHeader(title: 'Play on a device', subtitle: 'Choose how you want to listen'),
      child: AnimatedBuilder(
        animation: Listenable.merge([_cast, _connect]),
        builder: (ctx, _) {
          final pm = widget.playbackManager;
          final castConnected = _cast.isConnected;
          final castBusy = _cast.isConnecting || pm.isCastTransitionInProgress;
          final canCast = _cast.canInteractWithCastButton(isConnected: castConnected, isBusy: castBusy);
          return Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              key: const ValueKey('ariami-connect-option'),
              leading: const Icon(Icons.devices_rounded),
              title: const Text('Ariami Connect'),
              subtitle: Text(pm.isConnectRemoteActive
                  ? pm.connectRemoteDeviceName ?? 'Connected to an Ariami device'
                  : 'Listen on your signed-in Ariami devices'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(ctx).pop(_OutputTarget.ariamiConnect),
            ),
            const Divider(height: 1, indent: 72, endIndent: 16),
            ListTile(
              key: const ValueKey('google-cast-option'),
              enabled: canCast,
              leading: Icon(castConnected ? Icons.cast_connected_rounded : LucideIcons.cast),
              title: const Text('Google Cast'),
              subtitle: Text(castConnected
                  ? (_cast.connectedDeviceName ?? 'Connected')
                  : castBusy
                      ? 'Connecting…'
                      : !_cast.isSupportedPlatform
                          ? 'Not available on this device'
                          : _cast.isBlockedByOffline
                              ? 'Unavailable while offline'
                              : 'Cast to speakers and displays'),
              trailing: castBusy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.chevron_right_rounded),
              onTap: canCast ? () => Navigator.of(ctx).pop(_OutputTarget.googleCast) : null,
            ),
          ]);
        },
      ),
    );
    if (!mounted || target == null) return;
    if (target == _OutputTarget.ariamiConnect) {
      await showAriamiConnectPicker(context);
    } else if (_cast.isConnected) {
      await showAriamiSheet<void>(
        context: context,
        header: AriamiSheetHeader(
          title: _cast.connectedDeviceName ?? 'Google Cast',
          subtitle: 'Audio is being cast from Ariami',
          leading: Icon(Icons.cast_connected_rounded, color: Theme.of(context).colorScheme.primary),
        ),
        items: [
          ListTile(
            leading: const Icon(Icons.cast),
            title: const Text('Disconnect'),
            onTap: () async {
              Navigator.of(context).pop();
              await widget.playbackManager.stopCastingAndResumeLocal();
            },
          ),
        ],
      );
    } else {
      await _showCastDevicePicker();
    }
  }

  Future<void> _showCastDevicePicker() async {
    await _cast.startDiscovery();
    if (!mounted) return;
    await showAriamiSheet<void>(
      context: context,
      header: const AriamiSheetHeader(title: 'Google Cast', subtitle: 'Pick a device on your network'),
      child: AnimatedBuilder(
        animation: _cast,
        builder: (ctx, _) => _cast.devices.isEmpty
            ? const Padding(
                padding: EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Row(children: [
                  SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                  SizedBox(width: 12),
                  Expanded(child: Text('Searching for Google Cast devices…')),
                ]),
              )
            : Column(mainAxisSize: MainAxisSize.min, children: [
                for (final device in _cast.devices)
                  ListTile(
                    leading: const Icon(LucideIcons.speaker),
                    title: Text(device.friendlyName),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      try { await widget.playbackManager.startCastingToDevice(device); } catch (_) {}
                    },
                  ),
              ]),
      ),
    );
    await _cast.stopDiscovery();
  }
}
