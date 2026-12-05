import 'package:flutter/material.dart';
import '../../../models/api_models.dart';

enum DeletePlaylistAction { cancel, restore, permanent }

class DeletePlaylistDialog extends StatelessWidget {
  final PlaylistModel playlist;
  final bool isImported;

  const DeletePlaylistDialog({
    super.key,
    required this.playlist,
    required this.isImported,
  });

  @override
  Widget build(BuildContext context) {
    final red = FilledButton.styleFrom(backgroundColor: Colors.red);
    void pop(DeletePlaylistAction a) => Navigator.pop(context, a);

    return AlertDialog(
      title: Text(isImported ? 'Delete Imported Playlist' : 'Delete Playlist'),
      content: isImported
          ? const Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('This playlist was imported from your server.'),
                SizedBox(height: 12),
                Text('What would you like to do?', style: TextStyle(fontWeight: FontWeight.w500)),
              ],
            )
          : Text('Are you sure you want to delete "${playlist.name}"?'),
      actions: [
        TextButton(onPressed: () => pop(DeletePlaylistAction.cancel), child: const Text('Cancel')),
        if (isImported) ...[
          OutlinedButton.icon(
            onPressed: () => pop(DeletePlaylistAction.restore),
            icon: const Icon(Icons.restore),
            label: const Text('Delete & Restore Original'),
          ),
          FilledButton.icon(
            onPressed: () => pop(DeletePlaylistAction.permanent),
            style: red,
            icon: const Icon(Icons.delete_forever),
            label: const Text('Delete Permanently'),
          ),
        ] else
          FilledButton(
            onPressed: () => pop(DeletePlaylistAction.permanent),
            style: red,
            child: const Text('Delete'),
          ),
      ],
    );
  }
}

Future<DeletePlaylistAction> showDeletePlaylistDialog(
  BuildContext context,
  PlaylistModel playlist, {
  required bool isImported,
}) async =>
    await showDialog<DeletePlaylistAction>(
      context: context,
      builder: (_) => DeletePlaylistDialog(playlist: playlist, isImported: isImported),
    ) ??
    DeletePlaylistAction.cancel;
