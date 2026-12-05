import 'dart:async';

import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../models/playback_queue.dart';
import '../models/song.dart';
import '../services/color_extraction_service.dart';
import '../utils/constants.dart';
import '../utils/responsive.dart';
import '../widgets/common/queue_action_confirmation.dart';
import '../widgets/queue/reorderable_queue_list.dart';

class QueueScreen extends StatefulWidget {
  final PlaybackQueue queue;
  final Function(int oldIndex, int newIndex)? onReorder;
  final FutureOr<void> Function(int index)? onTap;
  final FutureOr<QueueItemRemoval?> Function(int index)? onRemove;
  final FutureOr<void> Function(QueueItemRemoval removal)? onUndoRemove;
  final FutureOr<void> Function()? onClear;

  const QueueScreen({
    super.key,
    required this.queue,
    this.onReorder,
    this.onTap,
    this.onRemove,
    this.onUndoRemove,
    this.onClear,
  });

  @override
  State<QueueScreen> createState() => _QueueScreenState();
}

class _QueueScreenState extends State<QueueScreen> {
  Future<void> _run(FutureOr<void> Function() action) async {
    await action();
    if (mounted) setState(() {});
  }

  Future<void> _handleRemove(int index) async {
    final removal = await widget.onRemove?.call(index);
    if (!mounted) return;
    setState(() {});
    if (removal != null && widget.onUndoRemove != null) {
      showUndoToast(
        context,
        'Removed "${removal.song.title}"',
        onUndo: () => unawaited(_run(() => widget.onUndoRemove!(removal))),
      );
    }
  }

  void _showClearDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear Up next?'),
        content: const Text(
          'This will remove all upcoming songs. Your current song will keep playing.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              unawaited(_run(() => widget.onClear?.call()));
            },
            child: const Text('Clear'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.queue.songs.isEmpty
        ? const <Song>[]
        : widget.queue.songs.sublist(widget.queue.currentIndex.clamp(0, widget.queue.length - 1));
    final total = visible.fold(Duration.zero, (acc, s) => acc + s.duration);
    final count = visible.length;

    return Theme(
      data: AppTheme.buildColorSourceTheme(
        seedColor: ColorExtractionService().currentColors.primary,
      ),
      child: Builder(
        builder: (themedCtx) {
          final scheme = Theme.of(themedCtx).colorScheme;
          return Scaffold(
            backgroundColor: scheme.surface,
            appBar: AppBar(
              title: const Text('Up next'),
              centerTitle: true,
              backgroundColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              leading: IconButton(
                icon: Icon(LucideIcons.chevronLeft, size: 20, color: scheme.onSurface),
                onPressed: () => Navigator.pop(context),
              ),
              actions: [
                if (count > 1 && widget.onClear != null)
                  IconButton(
                    icon: Icon(LucideIcons.trash2, color: scheme.onSurface),
                    onPressed: () => _showClearDialog(themedCtx),
                    tooltip: 'Clear Up next',
                  ),
              ],
            ),
            body: ContentWidthLimiter(
              child: Column(
                children: [
                  if (widget.queue.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '$count song${count != 1 ? 's' : ''}, ${formatClockDuration(total)}',
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: AppTheme.tabular,
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: ReorderableQueueList(
                      songs: widget.queue.songs,
                      currentIndex: widget.queue.currentIndex,
                      onReorder: (oldIndex, newIndex) {
                        if (oldIndex < newIndex) newIndex -= 1;
                        widget.onReorder?.call(oldIndex, newIndex);
                        setState(() {});
                      },
                      onTap: widget.onTap != null ? (i) => unawaited(_run(() => widget.onTap!(i))) : null,
                      onRemove: widget.onRemove != null ? (i) => unawaited(_handleRemove(i)) : null,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
