import 'package:ariami_core/services/update/server_update_checker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api/connection_service.dart';
import '../services/server_update_service.dart';
import '../utils/constants.dart';

const String _kDockerComposeUpdateCommand =
    'docker compose pull && docker compose up -d';
const Color _kUpdateAccent = Color(0xFFFBBF24);

class ServerUpdateBanner extends StatelessWidget {
  const ServerUpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final service = ServerUpdateService();
    final connection = ConnectionService();
    return ListenableBuilder(
      listenable: Listenable.merge([service, connection.musicAvailability]),
      builder: (context, _) {
        final update = service.availableUpdate;
        if (!service.shouldShowBanner ||
            update == null ||
            connection.musicAvailability.value.needsAttention) {
          return const SizedBox.shrink();
        }
        final colors = context.colors;
        return Material(
          color: colors.surfaceHigh,
          child: InkWell(
            onTap: () => showServerUpdateSheet(
              context,
              update: update,
              isContainerized: service.isContainerized,
            ),
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: colors.border),
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.system_update_alt_rounded,
                        size: 19,
                        color: _kUpdateAccent,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Server update available · v${update.latestVersion}',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                            Text(
                              'Tap for update steps',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => service.dismissCurrentUpdate(),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: colors.textSecondary,
                        ),
                        tooltip: 'Dismiss',
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

Future<void> showServerUpdateSheet(
  BuildContext context, {
  required ServerUpdateInfo update,
  required bool isContainerized,
}) async {
  final colors = context.colors;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: colors.popover,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                const Icon(
                  Icons.system_update_alt_rounded,
                  size: 22,
                  color: _kUpdateAccent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Ariami Server v${update.latestVersion}',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Your server is running v${update.currentVersion}',
              style: TextStyle(fontSize: 13.5, color: colors.textSecondary),
            ),
            const SizedBox(height: 18),
            Text(
              isContainerized ? 'Update Docker container' : 'Docker',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
              decoration: BoxDecoration(
                color: colors.base,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: colors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      _kDockerComposeUpdateCommand,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () async {
                      await Clipboard.setData(
                        const ClipboardData(text: _kDockerComposeUpdateCommand),
                      );
                      if (!sheetContext.mounted) return;
                      ScaffoldMessenger.of(sheetContext).showSnackBar(
                        const SnackBar(
                          content: Text('Copied Docker Compose command'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                    icon: Icon(
                      Icons.copy_rounded,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                    tooltip: 'Copy command',
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            if (!isContainerized) ...[
              const SizedBox(height: 12),
              Text(
                'Running the standalone CLI or Desktop server? Download the '
                'latest release from GitHub Releases and restart the server.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: colors.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                onPressed: () {
                  final uri = Uri.tryParse(update.releaseUrl);
                  if (uri != null) {
                    launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('View Release Notes'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
