import 'package:flutter/material.dart';

import '../../../../utils/constants.dart';
import '../downloads_state.dart';
import 'download_ui_kit.dart';

class DownloadAllCard extends StatelessWidget {
  const DownloadAllCard({
    super.key,
    required this.isDark,
    required this.counts,
    required this.activeBulkDownloads,
    required this.onDownload,
    this.isDisabled = false,
  });

  final bool isDark;
  final LibraryDownloadCounts counts;
  final Set<BulkDownloadKind> activeBulkDownloads;
  final void Function(BulkDownloadKind kind) onDownload;
  final bool isDisabled;

  @override
  Widget build(BuildContext context) {
    final rows = [
      (BulkDownloadKind.songs, Icons.music_note_rounded, 'All Songs', counts.songs, 'songs'),
      (BulkDownloadKind.albums, Icons.album_rounded, 'All Albums', counts.albums, 'albums'),
      (BulkDownloadKind.playlists, Icons.playlist_play_rounded, 'All Playlists', counts.playlists, 'songs'),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sectionTitleRow(Icons.download_for_offline_rounded, 'Quick Download', isDark),
          const SizedBox(height: 20),
          for (final (i, (kind, icon, label, pair, unit)) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: 16),
            _buildRow(kind, icon, label, pair, unit),
          ],
          const SizedBox(height: 16),
          Text(
            'Downloads are optimized and processed in the background.',
            style: DownloadColors.text(
              isDark,
              11,
              FontWeight.w400,
              color: isDark ? Colors.grey[600] : Colors.grey[500],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(
    BulkDownloadKind kind,
    IconData icon,
    String label,
    CountPair pair,
    String unit,
  ) {
    final fg = DownloadColors.fg(isDark);
    final allDone = pair.downloaded >= pair.total && pair.total > 0;
    final disabled = counts.isLoading || pair.total == 0 || allDone || isDisabled;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: DownloadColors.surface(isDark),
              borderRadius: BorderRadius.circular(AppTheme.tileRadius),
            ),
            child: Icon(icon, size: 20, color: fg),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: DownloadColors.text(isDark, 15, FontWeight.w700, spacing: 0.1)),
                const SizedBox(height: 2),
                Text(
                  counts.isLoading
                      ? 'Loading library data...'
                      : allDone
                          ? 'All matched $unit downloaded'
                          : '${pair.downloaded} / ${pair.total} $unit saved',
                  style: DownloadColors.text(
                    isDark,
                    12,
                    FontWeight.w500,
                    color: counts.isLoading
                        ? (isDark ? Colors.grey[600] : Colors.grey[500])
                        : allDone
                            ? Colors.green[600]
                            : DownloadColors.muted(isDark),
                    spacing: counts.isLoading ? null : 0.1,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 44,
            height: 44,
            child: activeBulkDownloads.contains(kind)
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : IconButton(
                    icon: Icon(
                      allDone ? Icons.check_circle_rounded : Icons.arrow_downward_rounded,
                      size: 24,
                      color: disabled ? fg.withValues(alpha: 0.1) : fg,
                    ),
                    onPressed: disabled ? null : () => onDownload(kind),
                    style: IconButton.styleFrom(
                      backgroundColor: DownloadColors.surface(isDark),
                      shape: const CircleBorder(),
                    ),
                    tooltip: allDone ? 'Already downloaded' : 'Download $label',
                  ),
          ),
        ],
      ),
    );
  }
}
