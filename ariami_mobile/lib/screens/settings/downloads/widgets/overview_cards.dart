import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../services/download/download_queue.dart';
import '../../../../utils/constants.dart';
import '../downloads_state.dart';
import 'download_ui_kit.dart';

Widget buildDownloadsSummaryCard(
  bool isDark,
  ValueListenable<OverallProgressSummary> summary,
) =>
    ValueListenableBuilder<OverallProgressSummary>(
      valueListenable: summary,
      builder: (context, value, _) {
        if (!value.hasActivity) return const SizedBox.shrink();
        final prefix = value.isPaused ? 'Paused' : 'Downloading';
        final headline =
            value.totalSongs > 0 && value.completedSongs <= value.totalSongs
                ? '$prefix ${value.completedSongs} of ${value.totalSongs}'
                : '$prefix ${value.inProgressSongs}';

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141414) : Colors.white,
            borderRadius: BorderRadius.circular(AppTheme.tileRadius),
            border: Border.all(
              color: isDark ? const Color(0xFF222222) : const Color(0xFFEEEEEE),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: DownloadColors.surface(isDark),
                      borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                    ),
                    child: Center(
                      child: value.isPaused
                          ? const Icon(Icons.pause_rounded, size: 20, color: DownloadColors.amber)
                          : const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2.5),
                            ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      headline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DownloadColors.text(isDark, 15, FontWeight.w800, spacing: 0.1),
                    ),
                  ),
                  Text(
                    '${value.percentage}%',
                    style: DownloadColors.text(isDark, 16, FontWeight.w900, spacing: 0.2),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              downloadProgressBar(
                isDark,
                value: value.totalSongs > 0 ? value.progress : null,
              ),
            ],
          ),
        );
      },
    );

Widget buildStatisticsCard(
  bool isDark, {
  required double sizeMB,
  required QueueStats stats,
  required int activeCount,
}) =>
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Offline Library',
                style: DownloadColors.text(isDark, 15, FontWeight.w700, spacing: 0.2),
              ),
              if (activeCount > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: DownloadColors.fg(isDark),
                    borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                  ),
                  child: Text(
                    '$activeCount active',
                    style: DownloadColors.text(
                      isDark,
                      10,
                      FontWeight.w800,
                      color: isDark ? Colors.black : Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            '${sizeMB.toStringAsFixed(1)} MB',
            style: DownloadColors.text(isDark, 32, FontWeight.w900, spacing: -1.0),
          ),
          const SizedBox(height: 4),
          Text(
            '${stats.completed} songs saved locally',
            style: DownloadColors.text(
              isDark,
              13,
              FontWeight.w500,
              color: DownloadColors.muted(isDark),
            ),
          ),
        ],
      ),
    );

Widget buildInterruptionRecoveryCard(
  bool isDark, {
  required int interruptedCount,
  required VoidCallback onResumeAll,
  required VoidCallback onCancelAll,
}) =>
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sectionTitleRow(Icons.wifi_off_rounded, 'Interrupted Downloads', isDark),
          const SizedBox(height: 10),
          Text(
            '$interruptedCount download${interruptedCount == 1 ? '' : 's'} paused after connection loss.',
            style: DownloadColors.text(
              isDark,
              12,
              FontWeight.w500,
              color: isDark ? Colors.grey[500] : Colors.grey[700],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: onResumeAll,
                  icon: const Icon(Icons.play_arrow_rounded, size: 16),
                  label: const Text('Resume All'),
                  style: downloadTileButtonStyle(isDark),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: onCancelAll,
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('Cancel Remaining'),
                  style: downloadTileButtonStyle(
                    isDark,
                    foregroundColor: DownloadColors.danger,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

Widget buildCacheSectionCard(
  BuildContext context,
  bool isDark, {
  required CacheStats cache,
  required ValueChanged<double> onLimitChanged,
  required ValueChanged<double> onLimitChangeEnd,
  required VoidCallback onClearCache,
}) =>
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          sectionTitleRow(Icons.cached_rounded, 'Song Cache', isDark),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${cache.sizeMB.toStringAsFixed(1)} MB',
                    style: DownloadColors.text(isDark, 24, FontWeight.w800),
                  ),
                  Text(
                    'of ${cache.limitMB} MB limit',
                    style: DownloadColors.text(
                      isDark,
                      12,
                      FontWeight.w500,
                      color: DownloadColors.muted(isDark),
                    ),
                  ),
                ],
              ),
              Text(
                '${cache.songCount} songs',
                style: DownloadColors.text(
                  isDark,
                  12,
                  FontWeight.w600,
                  color: isDark ? Colors.grey[400] : Colors.grey[700],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          downloadProgressBar(
            isDark,
            height: 8,
            value: cache.limitMB > 0
                ? (cache.sizeMB / cache.limitMB).clamp(0.0, 1.0)
                : 0.0,
          ),
          const SizedBox(height: 20),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            ),
            child: Slider(
              value: cache.limitMB.toDouble(),
              min: 100,
              max: 2000,
              divisions: 19,
              label: '${cache.limitMB} MB',
              activeColor: DownloadColors.fg(isDark),
              inactiveColor: DownloadColors.track(isDark),
              onChanged: onLimitChanged,
              onChangeEnd: onLimitChangeEnd,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton.icon(
              onPressed: cache.sizeMB > 0 ? onClearCache : null,
              icon: const Icon(Icons.delete_sweep_rounded, size: 20),
              label: const Text(
                'Clear Song Cache',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              style: downloadTileButtonStyle(isDark),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Song cache is automatically managed when you stream. Artwork cache is separate and does not use this limit.',
            style: DownloadColors.text(
              isDark,
              11,
              FontWeight.w400,
              color: isDark ? Colors.grey[600] : Colors.grey[500],
              height: 1.4,
            ),
          ),
        ],
      ),
    );
