import 'package:flutter/material.dart';
import '../../../../widgets/common/mini_player_aware_bottom_sheet.dart';

Future<void> showCollectionContextMenu({
  required BuildContext context,
  required AriamiSheetHeader header,
  required String noun,
  required bool isFullyDownloaded,
  required bool isPinned,
  required VoidCallback onPlay,
  required VoidCallback onAddToQueue,
  required VoidCallback onDownload,
  required VoidCallback onTogglePin,
  required VoidCallback onSelectMultiple,
}) {
  ListTile actionTile(IconData icon, String title, VoidCallback action) =>
      ListTile(
        leading: Icon(icon),
        title: Text(title),
        onTap: () {
          Navigator.pop(context);
          action();
        },
      );

  return showAriamiSheet<void>(
    context: context,
    header: header,
    items: [
      actionTile(Icons.play_arrow, 'Play $noun', onPlay),
      actionTile(
        isPinned ? Icons.push_pin : Icons.push_pin_outlined,
        isPinned ? 'Unpin' : 'Pin to Top',
        onTogglePin,
      ),
      actionTile(Icons.queue_music, 'Add to End of Queue', onAddToQueue),
      actionTile(Icons.playlist_add_check, 'Select Multiple', onSelectMultiple),
      if (isFullyDownloaded)
        const ListTile(
          leading: Icon(Icons.check, color: Colors.green),
          title: Text('Downloaded'),
          enabled: false,
        )
      else
        actionTile(Icons.download, 'Download $noun', onDownload),
    ],
  );
}
