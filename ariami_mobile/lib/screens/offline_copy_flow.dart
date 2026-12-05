import 'package:flutter/material.dart';

class OfflineCopyBanner extends StatelessWidget {
  final String itemType;
  const OfflineCopyBanner({super.key, required this.itemType});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(12),
      color: scheme.secondaryContainer,
      child: Text(
        'Offline copy: this $itemType is no longer available on the server.',
        style: TextStyle(color: scheme.onSecondaryContainer),
      ),
    );
  }
}

Future<bool> showOfflineCopyNotice(
  BuildContext context, {
  required String itemType,
  required String removeLabel,
}) =>
    _confirmDialog(
      context,
      'Offline copy kept',
      'Just a heads up - this $itemType has been deleted from the server.',
      'Keep offline copy',
      removeLabel,
    );

Future<bool> confirmRemoveDownloads(
  BuildContext context, {
  required String name,
  required String itemType,
}) =>
    _confirmDialog(
      context,
      'Remove downloads for "$name"?',
      'This deletes the downloaded files for this $itemType from your device. '
          'You can download it again anytime.',
      'Cancel',
      'Remove',
      destructive: true,
    );

Future<bool> _confirmDialog(
  BuildContext context,
  String title,
  String content,
  String cancelLabel,
  String confirmLabel, {
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancelLabel)),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              confirmLabel,
              style: destructive ? TextStyle(color: Theme.of(ctx).colorScheme.error) : null,
            ),
          ),
        ],
      ),
    ) ==
    true;
