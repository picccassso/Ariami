import 'dart:async';
import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../models/song.dart';
import '../../services/offline/offline_playback_service.dart';
import '../../services/playback_manager.dart';
import '../../utils/artwork_url.dart';
import '../../utils/constants.dart';
import '../common/cached_artwork.dart';
import '../common/mini_player_aware_bottom_sheet.dart';
import '../common/playing_bars.dart';
import '../common/track_badge.dart';
import '../player/progress_fill.dart' show ProgressFill;
import 'queue_display_order.dart';

class ReorderableQueueList extends StatefulWidget {
  final List<Song> songs;
  final int currentIndex;
  final Function(int oldIndex, int newIndex) onReorder;
  final Function(int index)? onTap, onRemove;

  const ReorderableQueueList({
    super.key,
    required this.songs,
    required this.currentIndex,
    required this.onReorder,
    this.onTap,
    this.onRemove,
  });

  @override
  State<ReorderableQueueList> createState() => _ReorderableQueueListState();
}

class _ReorderableQueueListState extends State<ReorderableQueueList> {
  final _offline = OfflinePlaybackService();
  Map<String, bool> _availability = {};
  String? _signature;
  int _generation = 0;
  StreamSubscription<OfflineMode>? _offlineSub;

  @override
  void initState() {
    super.initState();
    _refreshAvailability();
    _offlineSub = _offline.offlineModeStream.listen((_) => _refreshAvailability(force: true));
  }

  @override
  void didUpdateWidget(ReorderableQueueList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_sig(oldWidget.songs) != _sig(widget.songs)) _refreshAvailability();
  }

  @override
  void dispose() {
    _offlineSub?.cancel();
    super.dispose();
  }

  String _sig(List<Song> songs) => (songs.map((s) => s.id).toSet().toList()..sort()).join('\u{1f}');

  Future<void> _refreshAvailability({bool force = false}) async {
    final sig = _sig(widget.songs);
    if (!force && _signature == sig && _availability.isNotEmpty) return;

    final gen = ++_generation;
    final offline = _offline.isOffline;
    final next = {
      for (final s in widget.songs) s.id: offline ? await _offline.isSongAvailableOffline(s.id) : true,
    };
    if (mounted && gen == _generation) setState(() { _availability = next; _signature = sig; });
  }

  Widget _buildRow(Song song, int displayIndex, {required bool isCurrent}) {
    final realIndex = QueueDisplayOrder.displayIndexToReal(displayIndex, widget.songs.length, widget.currentIndex);
    final rowKey = ObjectKey(song);
    return QueueItem(
      key: rowKey,
      rowKey: rowKey,
      song: song,
      index: displayIndex,
      isCurrentlyPlaying: isCurrent,
      isAvailable: _availability[song.id] ?? true,
      onTap: widget.onTap != null ? () => widget.onTap!(realIndex) : null,
      onRemove: widget.onRemove != null ? () => widget.onRemove!(realIndex) : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.songs.isEmpty) {
      final outline = Theme.of(context).colorScheme.outline;
      return Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(LucideIcons.listMusic, size: 64, color: outline),
          const SizedBox(height: 16),
          Text('Queue is empty', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: outline)),
        ]),
      );
    }

    final displayed = QueueDisplayOrder.songsInDisplayOrder(widget.songs, widget.currentIndex);
    final upcoming = displayed.sublist(1);
    return Column(children: [
      _buildRow(displayed.first, 0, isCurrent: true),
      Expanded(
        child: ReorderableListView.builder(
          padding: EdgeInsets.only(bottom: getMiniPlayerScrollBottomPadding(context)),
          itemCount: upcoming.length,
          onReorderItem: (oldIdx, newIdx) => widget.onReorder(oldIdx + 1, newIdx + (oldIdx < newIdx ? 2 : 1)),
          itemBuilder: (_, idx) => _buildRow(upcoming[idx], idx + 1, isCurrent: false),
        ),
      ),
    ]);
  }
}

class QueueItem extends StatelessWidget {
  final Key rowKey;
  final Song song;
  final int index;
  final bool isCurrentlyPlaying, isAvailable;
  final VoidCallback? onTap, onRemove;

  const QueueItem({
    super.key,
    required this.rowKey,
    required this.song,
    required this.index,
    required this.isCurrentlyPlaying,
    this.isAvailable = true,
    this.onTap,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final artwork = resolveSongArtwork(songId: song.id, albumId: song.albumId);
    final playback = PlaybackManager();
    final grip = Icon(
      LucideIcons.gripHorizontal,
      color: isCurrentlyPlaying || !isAvailable ? colors.textSecondary.withValues(alpha: 0.3) : colors.textSecondary,
      size: 20,
    );

    return Dismissible(
      key: rowKey,
      direction: onRemove != null ? DismissDirection.endToStart : DismissDirection.none,
      dismissThresholds: const {DismissDirection.endToStart: 0.6},
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: colors.surfaceHigh,
        child: Icon(LucideIcons.trash2, color: colors.textSecondary, size: 24),
      ),
      onDismissed: (_) => onRemove?.call(),
      child: Opacity(
        opacity: isAvailable ? 1.0 : 0.4,
        child: Stack(children: [
          Positioned.fill(
            child: isCurrentlyPlaying ? ProgressFill(fill: colors.fill) : const SizedBox.shrink(),
          ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: isAvailable ? onTap : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(children: [
                  SizedBox(
                    width: 28,
                    child: Center(
                      child: isCurrentlyPlaying
                          ? ListenableBuilder(
                              listenable: playback,
                              builder: (_, __) => PlayingBars(
                                playing: playback.isPlaying,
                                color: colors.textPrimary,
                                size: 14,
                              ),
                            )
                          : Text(
                              '$index',
                              style: TextStyle(fontSize: 13, color: colors.textSecondary, fontFeatures: AppTheme.tabular),
                            ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CachedArtwork(
                    albumId: artwork.cacheId,
                    artworkUrl: artwork.url,
                    width: 44,
                    height: 44,
                    fit: BoxFit.cover,
                    borderRadius: BorderRadius.circular(AppTheme.coverRadius),
                    fallback: Container(
                      width: 44,
                      height: 44,
                      color: colors.surfaceHigh,
                      child: Icon(LucideIcons.music, color: colors.textSecondary, size: 22),
                    ),
                    fallbackIcon: LucideIcons.music,
                    fallbackIconSize: 22,
                    sizeHint: ArtworkSizeHint.thumbnail,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Flexible(
                          child: Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colors.textPrimary),
                          ),
                        ),
                        TrackBadge(hasLyrics: song.hasLyrics, isInstrumental: song.isInstrumental),
                      ]),
                      const SizedBox(height: 2),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: colors.textSecondary),
                      ),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    formatDurationMinSec(song.duration),
                    style: TextStyle(fontSize: 12.5, color: colors.textSecondary, fontFeatures: AppTheme.tabular),
                  ),
                  const SizedBox(width: 12),
                  isCurrentlyPlaying || !isAvailable ? grip : ReorderableDragStartListener(index: index, child: grip),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
