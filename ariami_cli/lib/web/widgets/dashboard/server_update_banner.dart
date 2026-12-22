import 'package:ariami_core/services/update/server_update_checker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../utils/constants.dart';
import '../../utils/web_clipboard.dart';

const String kDockerComposeUpdateCommand =
    'docker compose pull && docker compose up -d';

class ServerUpdateBanner extends StatelessWidget {
  const ServerUpdateBanner({
    super.key,
    required this.update,
    required this.onShowDetails,
    required this.onDismiss,
  });

  final ServerUpdateInfo update;
  final VoidCallback onShowDetails;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(
            Icons.system_update_alt_rounded,
            size: 18,
            color: AppTheme.warning,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Update available: Ariami Server v${update.latestVersion} '
              '(running v${update.currentVersion})',
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            onPressed: onShowDetails,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.warning,
              side: BorderSide(color: AppTheme.warning.withValues(alpha: 0.45)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('How to update'),
          ),
          const SizedBox(width: 4),
          IconButton(
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 18),
            color: AppTheme.textSecondary,
            tooltip: 'Dismiss until next version',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

Future<void> showServerUpdateDialog(
  BuildContext context, {
  required ServerUpdateInfo update,
  required bool isContainerized,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        side: const BorderSide(color: AppTheme.border),
      ),
      title: const Text(
        'Ariami Server Update Available',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: AppTheme.textPrimary,
        ),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'v${update.currentVersion} → v${update.latestVersion}',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.warning,
              ),
            ),
            const SizedBox(height: 14),
            if (isContainerized) ...[
              const Text(
                'Update your container with Docker Compose:',
                style: AppTheme.meta,
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                decoration: BoxDecoration(
                  color: AppTheme.base,
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: SelectableText(
                        kDockerComposeUpdateCommand,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12.5,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () async {
                        final copied =
                            await copyToClipboard(kDockerComposeUpdateCommand);
                        if (!dialogContext.mounted) return;
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              copied
                                  ? 'Copied Docker Compose command.'
                                  : 'Could not copy automatically. Select and copy the command.',
                            ),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      color: AppTheme.textSecondary,
                      tooltip: 'Copy command',
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Using docker run? Pull the latest image with '
                'docker pull ghcr.io/picccassso/ariami-cli:latest and recreate '
                'your container with the same volumes.',
                style: AppTheme.meta,
              ),
            ] else ...[
              const Text(
                'Download the latest Ariami CLI release zip for your platform '
                'from GitHub Releases, replace the existing installation, and '
                'restart the server.',
                style: AppTheme.meta,
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            final uri = Uri.tryParse(update.releaseUrl);
            if (uri != null) {
              launchUrl(uri, webOnlyWindowName: '_blank');
            }
          },
          child: const Text('View Release Notes'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}
