import 'dart:async';

import 'package:flutter/material.dart';

import '../../../models/download_task.dart';
import '../../../services/api/connection_service.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/common/confirm_dialog.dart';
import '../../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../../widgets/common/queue_action_confirmation.dart';
import '../../../widgets/settings/settings_header.dart';
import 'downloads_controller.dart';
import 'downloads_state.dart';
import 'widgets/album_sections.dart';
import 'widgets/download_all_card.dart';
import 'widgets/download_mode_card.dart';
import 'widgets/download_ui_kit.dart';
import 'widgets/overview_cards.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  late final DownloadsController _controller;
  final ConnectionService _connectionService = ConnectionService();
  StreamSubscription<bool>? _connectionSubscription;
  bool _wasConnected = false;
  bool _isReconnectPromptVisible = false;
  bool _isRefreshingLyrics = false;

  @override
  void initState() {
    super.initState();
    _controller = DownloadsController()..addListener(_onControllerChanged);
    _wasConnected = _connectionService.isConnected;
    _connectionSubscription = _connectionService.connectionStateStream.listen(
      (isConnected) {
        final reconnected = !_wasConnected && isConnected;
        _wasConnected = isConnected;
        final interrupted = _controller.state.interruptedDownloadCount;
        if (reconnected && mounted && interrupted > 0) {
          unawaited(_showReconnectRecoveryPrompt(interrupted));
        }
      },
    );
  }

  @override
  void dispose() {
    _connectionSubscription?.cancel();
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _showReconnectRecoveryPrompt(int count) async {
    if (!mounted || _isReconnectPromptVisible) return;
    _isReconnectPromptVisible = true;
    try {
      final resume = await showConfirmDialog(
        context,
        title: 'Connection Restored',
        message:
            '$count interrupted download${count == 1 ? '' : 's'} are waiting. Resume now?',
        confirmLabel: 'Resume All',
        cancelLabel: 'Keep Paused',
      );
      if (mounted && resume == true) {
        await _controller.downloadManager.resumeInterruptedDownloads();
      }
    } finally {
      _isReconnectPromptVisible = false;
    }
  }

  Future<void> _confirmAndRun(
    String title,
    String message,
    String confirmLabel,
    Future<void> Function() action, {
    String cancelLabel = 'Cancel',
  }) async {
    final confirmed = await showConfirmDialog(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      destructive: true,
    );
    if (confirmed == true) await action();
  }

  Future<void> _refreshLyrics() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!_connectionService.isConnected) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Connect to your server to refresh lyrics.')),
      );
      return;
    }
    setState(() => _isRefreshingLyrics = true);
    final saved = await _controller.downloadManager
        .syncDownloadedLyrics(refreshAll: true);
    if (!mounted) return;
    setState(() => _isRefreshingLyrics = false);
    messenger.showSnackBar(SnackBar(
      content: Text(
        saved == 0
            ? 'No lyrics to update.'
            : 'Updated lyrics for $saved song${saved == 1 ? '' : 's'}.',
      ),
    ));
  }

  void _removeDownload(DownloadTask task) {
    _controller.downloadManager.cancelDownload(task.id);
    showUndoToast(
      context,
      'Removed "${task.title}"',
      onUndo: () => unawaited(_controller.redownload(task)),
    );
  }

  Future<void> _runDownloadAll(BulkDownloadKind kind) async {
    final ok = await _controller.downloadAll(kind);
    if (ok || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          "Couldn't start downloads — check the server connection and try again",
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dm = _controller.downloadManager;
    final state = _controller.state;
    final hasDownloadedSongs = state.counts.songs.downloaded > 0;
    final hasAnythingToDelete = hasDownloadedSongs ||
        state.hasCompleted ||
        state.hasAnyInProgress ||
        state.hasAnyFailed;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Downloads'),
        titleTextStyle: DownloadColors.text(isDark, 20, FontWeight.bold),
        centerTitle: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.lyrics_outlined),
            onPressed:
                hasDownloadedSongs && !_isRefreshingLyrics ? _refreshLyrics : null,
            tooltip: 'Refresh lyrics',
          ),
          IconButton(
            icon: Icon(
              Icons.delete_outline,
              color: hasAnythingToDelete ? null : Theme.of(context).disabledColor,
            ),
            onPressed: hasAnythingToDelete
                ? () => unawaited(_confirmAndRun(
                      'Clear All Downloads',
                      'Are you sure you want to delete all downloaded songs? This action cannot be undone.',
                      'Delete All',
                      dm.clearAllDownloads,
                    ))
                : null,
            tooltip: 'Clear all downloads',
          ),
        ],
      ),
      body: ContentWidthLimiter(
        child: FutureBuilder<void>(
          future: _controller.initializeFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Text('Error initializing downloads: ${snapshot.error}'),
              );
            }

            return StreamBuilder<List<DownloadTask>>(
              stream: dm.queueStream,
              initialData: dm.queue,
              builder: (context, queueSnapshot) {
                _controller.syncVisibleQueueState(queueSnapshot.data ?? []);
                final current = _controller.state;

                return CustomScrollView(
                  slivers: [
                    SliverList(
                      delegate: SliverChildListDelegate([
                        buildDownloadsSummaryCard(isDark, _controller.overallProgress),
                        buildStatisticsCard(
                          isDark,
                          sizeMB: dm.getTotalDownloadedSizeMB(),
                          stats: dm.getQueueStats(),
                          activeCount: dm.activeDownloadCount,
                        ),
                        DownloadModeCard(
                          isDark: isDark,
                          currentQuality: current.effectiveDownloadQuality,
                          onQualityChanged: (q) =>
                              unawaited(_controller.setDownloadQuality(q)),
                        ),
                        downloadToggleTile(
                          icon: Icons.autorenew_rounded,
                          title: 'Auto-Resume On Launch',
                          subtitle: current.autoResumeInterruptedOnLaunch
                              ? 'Interrupted downloads resume automatically when the app reopens.'
                              : 'Show a prompt to continue or keep paused when reopening the app.',
                          value: current.autoResumeInterruptedOnLaunch,
                          isDark: isDark,
                          onChanged: (v) => unawaited(
                            _controller.setAutoResumeInterruptedOnLaunch(v),
                          ),
                        ),
                        downloadToggleTile(
                          icon: Icons.ac_unit_rounded,
                          title: 'Cooler Downloads',
                          subtitle: current.coolerDownloads
                              ? 'Downloads are paced to reduce heat and battery drain. Large downloads take longer.'
                              : 'Pace bulk downloads to keep the phone cooler, at the cost of speed.',
                          value: current.coolerDownloads,
                          isDark: isDark,
                          onChanged: (v) =>
                              unawaited(_controller.setCoolerDownloads(v)),
                        ),
                        if (current.interruptedDownloadCount > 0)
                          buildInterruptionRecoveryCard(
                            isDark,
                            interruptedCount: current.interruptedDownloadCount,
                            onResumeAll: () =>
                                unawaited(dm.resumeInterruptedDownloads()),
                            onCancelAll: () => unawaited(_confirmAndRun(
                              'Cancel Remaining Downloads',
                              'This will remove all downloads that were paused after connection loss. Already completed songs stay saved.',
                              'Cancel Remaining',
                              dm.cancelInterruptedDownloads,
                              cancelLabel: 'Keep Paused',
                            )),
                          ),
                        DownloadAllCard(
                          isDark: isDark,
                          counts: current.counts,
                          activeBulkDownloads: current.activeBulkDownloads,
                          isDisabled: dm.hasActiveOrPendingDownloads,
                          onDownload: (k) => unawaited(_runDownloadAll(k)),
                        ),
                        buildCacheSectionCard(
                          context,
                          isDark,
                          cache: current.cache,
                          onLimitChanged: (v) =>
                              _controller.setCacheLimitDuringDrag(v.round()),
                          onLimitChangeEnd: (v) =>
                              unawaited(_controller.commitCacheLimit(v.round())),
                          onClearCache: () => unawaited(_confirmAndRun(
                            'Clear Song Cache',
                            'This will remove cached songs used for streaming. Artwork and explicitly downloaded songs will not be affected.',
                            'Clear',
                            _controller.clearCache,
                          )),
                        ),
                        const SizedBox(height: 8),
                      ]),
                    ),
                    if (current.hasAnyInProgress)
                      ..._buildAlbumSection(
                        'In progress',
                        current.inProgressAlbums,
                        (album, isLast, isExpanded) => InProgressAlbumCard(
                          key: ValueKey('in_progress_${album.key}'),
                          album: album,
                          controller: _controller,
                          isDark: isDark,
                          isLast: isLast,
                          isExpanded: isExpanded,
                        ),
                      ),
                    if (current.hasCompleted) ...[
                      const SliverToBoxAdapter(child: SettingsHeader('Downloaded')),
                      ..._buildDownloadedSlivers(current, isDark),
                    ],
                    if (current.hasAnyFailed)
                      ..._buildAlbumSection(
                        'Failed',
                        current.failedAlbums,
                        (album, isLast, isExpanded) => FailedAlbumCard(
                          key: ValueKey('failed_${album.key}'),
                          album: album,
                          controller: _controller,
                          isDark: isDark,
                          isLast: isLast,
                          isExpanded: isExpanded,
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: getMiniPlayerScrollBottomPadding(context) + 16,
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }

  List<Widget> _buildAlbumSection(
    String title,
    List<AlbumGroup> albums,
    Widget Function(AlbumGroup album, bool isLast, bool isExpanded) buildCard,
  ) =>
      [
        SliverToBoxAdapter(child: SettingsHeader(title)),
        SliverList.builder(
          itemCount: albums.length,
          itemBuilder: (context, i) => buildCard(
            albums[i],
            i == albums.length - 1,
            _controller.state.expandedAlbums.contains(albums[i].key),
          ),
        ),
      ];

  List<Widget> _buildDownloadedSlivers(DownloadsState state, bool isDark) {
    final slivers = <Widget>[];
    final groups = state.completedGroups;
    for (final (i, (:albumId, :songs)) in groups.indexed) {
      final isLast = i == groups.length - 1;
      final isSingles = albumId == null;
      final expandKey = albumId ?? DownloadedAlbumCard.singlesKey;
      final isExpanded = state.expandedAlbums.contains(expandKey);
      final name =
          isSingles ? 'Singles' : (songs.first.albumName ?? 'Unknown Album');

      slivers.add(
        SliverToBoxAdapter(
          child: DownloadedAlbumCard(
            albumId: albumId,
            songs: songs,
            isDark: isDark,
            isLast: isSingles && isExpanded ? true : isLast,
            isExpanded: isExpanded,
            onToggleExpand: () => _controller.toggleAlbumExpanded(expandKey),
            onDelete: () => unawaited(_confirmAndRun(
              'Delete $name',
              'Are you sure you want to delete ${songs.length} downloaded song${songs.length != 1 ? 's' : ''} from "$name"? This action cannot be undone.',
              'Delete',
              () => _controller.downloadManager.deleteAlbumDownloads(albumId),
            )),
            onRemoveSong: isSingles ? null : _removeDownload,
          ),
        ),
      );

      if (isSingles && isExpanded) {
        slivers.add(
          SliverList.builder(
            itemCount: songs.length,
            itemBuilder: (context, songIndex) => Container(
              color: DownloadColors.expandedBg(isDark),
              child: AlbumSongItem(
                task: songs[songIndex],
                isDark: isDark,
                isLast: songIndex == songs.length - 1,
                onRemove: () => _removeDownload(songs[songIndex]),
              ),
            ),
          ),
        );
        if (!isLast) {
          slivers.add(SliverToBoxAdapter(child: downloadDivider(isDark)));
        }
      }
    }
    return slivers;
  }
}
