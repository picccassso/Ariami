import 'package:flutter/material.dart';

import 'library_item_chrome.dart';

class CreatePlaylistListItem extends StatelessWidget {
  const CreatePlaylistListItem({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return libraryListRow(
      context,
      onTap: onTap,
      leading: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
          border: Border.all(color: cs.outline.withValues(alpha: 0.3), width: 1.5),
        ),
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(shape: BoxShape.circle, color: cs.surface),
            child: Icon(Icons.add_rounded, size: 24, color: cs.primary),
          ),
        ),
      ),
      title: Text('Create Playlist', style: libraryListTitleStyle(context, color: cs.onSurface)),
    );
  }
}

class ImportFromServerListItem extends StatelessWidget {
  const ImportFromServerListItem({
    super.key,
    required this.serverPlaylistCount,
    required this.onTap,
  });
  final int serverPlaylistCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return libraryListRow(
      context,
      onTap: onTap,
      leading: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [cs.secondary, cs.primary],
          ),
        ),
        child: const Icon(Icons.cloud_download_rounded, size: 28, color: Colors.white),
      ),
      title: Text(
        'Import from Server',
        style: libraryListTitleStyle(context, color: cs.secondary),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '$serverPlaylistCount new available',
        style: libraryListSubtitleStyle(context),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
