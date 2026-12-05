import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';

import '../../../../models/download_task.dart';
import '../../../../services/api/connection_service.dart';
import '../../../../services/download/download_manager.dart';
import '../downloads_controller.dart';
import '../downloads_state.dart';
import 'download_ui_kit.dart';

int _totalBytes(List<DownloadTask> tasks) =>
    tasks.fold(0, (sum, task) => sum + task.bytesDownloaded);

Widget _albumGroupArt(AlbumGroup album, bool isDark) => downloadThumbArt(
      cacheId: album.albumId ?? 'song_${album.songs.first.songId}',
      artworkUrl: album.albumArt,
      fallbackIcon:
          album.albumId == null ? Icons.music_note_rounded : Icons.album_rounded,
      isDark: isDark,
    );

Widget _statusSongRow({
  Key? key,
  required bool isDark,
  required bool isLast,
  required Widget leading,
  required Widget body,
  required List<Widget> actions,
  Widget? bottom,
  bool alignTop = false,
  bool repaintBoundary = false,
}) {
  final column = Column(
    key: repaintBoundary ? null : key,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment:
                  alignTop ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              children: [
                SizedBox(width: 28, height: 28, child: Center(child: leading)),
                const SizedBox(width: 12),
                Expanded(child: body),
                ...actions,
              ],
            ),
            if (bottom != null) bottom,
          ],
        ),
      ),
      if (!isLast) downloadDivider(isDark, left: 56, subtle: true),
    ],
  );
  return repaintBoundary ? RepaintBoundary(key: key, child: column) : column;
}

class InProgressAlbumCard extends StatelessWidget {
  const InProgressAlbumCard({
    super.key,
    required this.album,
    required this.controller,
    required this.isDark,
    required this.isLast,
    required this.isExpanded,
  });

  final AlbumGroup album;
  final DownloadsController controller;
  final bool isDark;
  final bool isLast;
  final bool isExpanded;

  @override
  Widget build(BuildContext context) {
    final progress = controller.albumProgressFor(album.key);
    final parts = [
      if (album.downloadingCount > 0) '${album.downloadingCount} downloading',
      if (album.queuedCount > 0) '${album.queuedCount} queued',
      if (album.pausedCount > 0) '${album.pausedCount} paused',
    ];
    final stats = parts.isNotEmpty
        ? parts.join(' • ')
        : '${album.totalCount} song${album.totalCount == 1 ? '' : 's'}';

    return CollapsibleAlbumTile(
      isDark: isDark,
      isLast: isLast,
      isExpanded: isExpanded,
      onToggleExpand: () => controller.toggleAlbumExpanded(album.key),
      useRepaintBoundary: true,
      leading: _albumGroupArt(album, isDark),
      title: album.albumName,
      subtitle: album.albumArtist,
      statusText: stats,
      trailing: ValueListenableBuilder<AlbumProgressSnapshot>(
        valueListenable: progress,
        builder: (context, snapshot, _) => Text(
          '${snapshot.percentage}%',
          style: DownloadColors.text(isDark, 13, FontWeight.w900, spacing: 0.2),
        ),
      ),
      headerBottom: Padding(
        padding: const EdgeInsets.only(top: 10),
        child: ValueListenableBuilder<AlbumProgressSnapshot>(
          valueListenable: progress,
          builder: (context, snapshot, _) => downloadProgressBar(
            isDark,
            height: 4,
            radius: 8,
            value: snapshot.bytesTotal > 0 ? snapshot.progress : null,
          ),
        ),
      ),
      expandedChild: Column(
        children: [
          for (final (i, song) in album.songs.indexed)
            _buildSongRow(song, i == album.songs.length - 1),
        ],
      ),
    );
  }

  Widget _buildSongRow(DownloadTask task, bool isLastSong) {
    final dm = controller.downloadManager;
    final status = task.status;
    final canToggle =
        status == DownloadStatus.downloading || status == DownloadStatus.paused;
    final canCancel = canToggle || status == DownloadStatus.pending;

    return _statusSongRow(
      key: ValueKey(task.id),
      isDark: isDark,
      isLast: isLastSong,
      repaintBoundary: true,
      leading: switch (status) {
        DownloadStatus.downloading => const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        DownloadStatus.paused => const Icon(
            Icons.pause_circle_filled_rounded,
            size: 20,
            color: DownloadColors.amber,
          ),
        DownloadStatus.pending => Icon(
            Icons.schedule_rounded,
            size: 18,
            color: isDark ? Colors.grey[600] : Colors.grey[400],
          ),
        _ => const SizedBox.shrink(),
      },
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            task.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DownloadColors.text(isDark, 13, FontWeight.w700, spacing: 0.1),
          ),
          if (task.trackNumber != null) ...[
            const SizedBox(height: 2),
            Text(
              'Track ${task.trackNumber}',
              style: DownloadColors.text(
                isDark,
                10,
                FontWeight.w500,
                color: DownloadColors.muted(isDark),
              ),
            ),
          ],
        ],
      ),
      actions: [
        if (canToggle)
          circleActionButton(
            icon: status == DownloadStatus.downloading
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
            isDark: isDark,
            onPressed: () {
              if (status == DownloadStatus.downloading) {
                dm.pauseDownload(task.id);
              } else {
                dm.resumeDownload(task.id);
              }
            },
          ),
        if (canCancel) ...[
          const SizedBox(width: 6),
          circleActionButton(
            icon: Icons.close_rounded,
            isDark: isDark,
            tint: DownloadColors.danger,
            onPressed: () => dm.cancelDownload(task.id),
          ),
        ],
      ],
      bottom: switch (status) {
        DownloadStatus.downloading => Padding(
            padding: const EdgeInsets.only(top: 8),
            child: ValueListenableBuilder<DownloadProgress>(
              valueListenable: controller.taskProgressFor(task),
              builder: (context, value, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  downloadProgressBar(
                    isDark,
                    height: 3,
                    radius: 6,
                    value: value.totalBytes > 0 ? value.progress : null,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${value.percentage}% • ${formatBytes(value.bytesDownloaded)} / ${formatBytes(value.totalBytes)}',
                    style: DownloadColors.text(
                      isDark,
                      10,
                      FontWeight.w600,
                      color: DownloadColors.muted(isDark),
                      spacing: 0.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        DownloadStatus.paused || DownloadStatus.pending => Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              status == DownloadStatus.paused ? 'Paused' : 'Queued',
              style: DownloadColors.text(
                isDark,
                10,
                status == DownloadStatus.paused ? FontWeight.w700 : FontWeight.w600,
                color: status == DownloadStatus.paused
                    ? DownloadColors.amber
                    : DownloadColors.muted(isDark),
                spacing: 0.3,
              ),
            ),
          ),
        _ => null,
      },
    );
  }
}

class FailedAlbumCard extends StatelessWidget {
  const FailedAlbumCard({
    super.key,
    required this.album,
    required this.controller,
    required this.isDark,
    required this.isLast,
    required this.isExpanded,
  });

  final AlbumGroup album;
  final DownloadsController controller;
  final bool isDark;
  final bool isLast;
  final bool isExpanded;

  @override
  Widget build(BuildContext context) {
    final dm = controller.downloadManager;
    return CollapsibleAlbumTile(
      isDark: isDark,
      isLast: isLast,
      isExpanded: isExpanded,
      onToggleExpand: () => controller.toggleAlbumExpanded(album.key),
      useRepaintBoundary: true,
      leading: _albumGroupArt(album, isDark),
      title: album.albumName,
      subtitle: album.albumArtist,
      statusText: '${album.failedCount} failed',
      statusColor: DownloadColors.danger,
      statusFontWeight: FontWeight.w700,
      statusLetterSpacing: 0.3,
      trailing: album.songs.any((s) => s.canRetry())
          ? SizedBox(
              height: 32,
              child: ElevatedButton.icon(
                onPressed: () => controller.retryAlbum(album.albumId),
                icon: const Icon(Icons.refresh_rounded, size: 14),
                label: const Text('Retry all'),
                style: downloadTileButtonStyle(
                  isDark,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 32),
                  textStyle: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
                ),
              ),
            )
          : null,
      expandedChild: Column(
        children: [
          for (final (i, task) in album.songs.indexed)
            _statusSongRow(
              key: ValueKey(task.id),
              isDark: isDark,
              isLast: i == album.songs.length - 1,
              alignTop: true,
              leading: const Icon(Icons.error_rounded, size: 18, color: DownloadColors.danger),
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DownloadColors.text(isDark, 13, FontWeight.w700, spacing: 0.1),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    task.errorMessage ?? 'Download failed',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: DownloadColors.text(
                      isDark,
                      11,
                      FontWeight.w600,
                      color: DownloadColors.danger,
                    ),
                  ),
                ],
              ),
              actions: [
                if (task.canRetry()) ...[
                  const SizedBox(width: 8),
                  circleActionButton(
                    icon: Icons.refresh_rounded,
                    isDark: isDark,
                    onPressed: () => dm.retryDownload(task.id),
                    tooltip: 'Retry',
                  ),
                ],
                const SizedBox(width: 6),
                circleActionButton(
                  icon: Icons.close_rounded,
                  isDark: isDark,
                  tint: DownloadColors.danger,
                  onPressed: () => dm.cancelDownload(task.id),
                  tooltip: 'Dismiss',
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class DownloadedAlbumCard extends StatelessWidget {
  const DownloadedAlbumCard({
    super.key,
    required this.albumId,
    required this.songs,
    required this.isDark,
    required this.isLast,
    required this.isExpanded,
    required this.onToggleExpand,
    required this.onDelete,
    this.onRemoveSong,
  });

  static const singlesKey = 'singles';

  final String? albumId;
  final List<DownloadTask> songs;
  final bool isDark;
  final bool isLast;
  final bool isExpanded;
  final VoidCallback onToggleExpand;
  final VoidCallback onDelete;
  final void Function(DownloadTask task)? onRemoveSong;

  @override
  Widget build(BuildContext context) {
    final isSingles = albumId == null;
    final first = songs.isNotEmpty ? songs.first : null;
    final baseUrl = ConnectionService().apiClient?.baseUrl;

    return CollapsibleAlbumTile(
      isDark: isDark,
      isLast: isLast,
      isExpanded: isExpanded,
      onToggleExpand: onToggleExpand,
      leading: downloadThumbArt(
        cacheId: isSingles ? (first != null ? 'song_${first.songId}' : '') : albumId!,
        artworkUrl: isSingles
            ? (first != null && baseUrl != null ? '$baseUrl/song-artwork/${first.songId}' : null)
            : first?.albumArt,
        fallbackIcon: isSingles ? Icons.music_note_rounded : Icons.album_rounded,
        isDark: isDark,
        isEmpty: isSingles && first == null,
      ),
      title: isSingles ? 'Singles' : (first?.albumName ?? 'Unknown Album'),
      subtitle: isSingles ? 'Songs without album' : (first?.albumArtist ?? first?.artist ?? ''),
      statusText: '${songs.length} songs • ${formatBytes(_totalBytes(songs))}',
      trailing: circleActionButton(
        icon: Icons.delete_outline_rounded,
        isDark: isDark,
        size: 36,
        iconSize: 20,
        tint: DownloadColors.danger.withValues(alpha: 0.8),
        onPressed: onDelete,
        tooltip: isSingles ? 'Delete all singles' : 'Delete album',
      ),
      expandedChild: onRemoveSong == null
          ? null
          : Column(
              children: [
                for (final (i, song) in songs.indexed)
                  AlbumSongItem(
                    task: song,
                    isDark: isDark,
                    isLast: i == songs.length - 1,
                    onRemove: () => onRemoveSong!(song),
                  ),
              ],
            ),
    );
  }
}

class AlbumSongItem extends StatelessWidget {
  const AlbumSongItem({
    super.key,
    required this.task,
    required this.isDark,
    required this.isLast,
    required this.onRemove,
  });

  final DownloadTask task;
  final bool isDark;
  final bool isLast;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final baseUrl = ConnectionService().apiClient?.baseUrl;
    final hasAlbum = task.albumId != null;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              downloadThumbArt(
                cacheId: hasAlbum ? task.albumId! : 'song_${task.songId}',
                artworkUrl: baseUrl == null
                    ? null
                    : hasAlbum
                        ? '$baseUrl/artwork/${task.albumId}'
                        : '$baseUrl/song-artwork/${task.songId}',
                fallbackIcon: Icons.music_note_rounded,
                isDark: isDark,
                size: 44,
                fallbackIconSize: 20,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DownloadColors.text(isDark, 14, FontWeight.w700, spacing: 0.1),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      task.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DownloadColors.text(
                        isDark,
                        11,
                        FontWeight.w500,
                        color: DownloadColors.muted(isDark),
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                formatBytes(task.bytesDownloaded),
                style: DownloadColors.text(
                  isDark,
                  11,
                  FontWeight.w600,
                  color: DownloadColors.muted(isDark),
                ),
              ),
              const SizedBox(width: 12),
              circleActionButton(
                icon: Icons.close_rounded,
                isDark: isDark,
                tint: DownloadColors.danger.withValues(alpha: 0.8),
                onPressed: onRemove,
                tooltip: 'Remove song',
              ),
            ],
          ),
        ),
        if (!isLast) downloadDivider(isDark, left: 76, subtle: true),
      ],
    );
  }
}
