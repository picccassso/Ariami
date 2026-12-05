import 'package:flutter/material.dart';

import 'queue_action_confirmation.dart';

class SwipeToQueue extends StatefulWidget {
  final Widget child;
  final VoidCallback onAddToQueue;
  final VoidCallback? onRemove;
  final bool addToQueueEnabled;
  final Key itemKey;

  const SwipeToQueue({
    super.key,
    required this.child,
    required this.onAddToQueue,
    required this.itemKey,
    this.onRemove,
    this.addToQueueEnabled = true,
  });

  @override
  State<SwipeToQueue> createState() => _SwipeToQueueState();
}

class _SwipeToQueueState extends State<SwipeToQueue> {
  bool _queueActionLocked = false;

  Future<bool> _handleConfirmDismiss(
    BuildContext context,
    DismissDirection direction,
  ) async {
    if (direction == DismissDirection.startToEnd) {
      if (widget.addToQueueEnabled && !_queueActionLocked) {
        _queueActionLocked = true;
        widget.onAddToQueue();
        showQueueActionConfirmation(context);
        Future<void>.delayed(const Duration(milliseconds: 700), () {
          if (mounted) _queueActionLocked = false;
        });
      }
      return false;
    }
    return direction == DismissDirection.endToStart && widget.onRemove != null;
  }

  @override
  Widget build(BuildContext context) {
    final canRemove = widget.onRemove != null;
    if (!widget.addToQueueEnabled && !canRemove) return widget.child;

    return Dismissible(
      key: widget.itemKey,
      direction: switch ((widget.addToQueueEnabled, canRemove)) {
        (true, true) => DismissDirection.horizontal,
        (true, false) => DismissDirection.startToEnd,
        (false, true) => DismissDirection.endToStart,
        (false, false) => DismissDirection.none,
      },
      dismissThresholds: {
        DismissDirection.startToEnd: 0.24,
        if (canRemove) DismissDirection.endToStart: 0.6,
      },
      background: Container(
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 24),
        color: const Color(0xFF1DB954),
        child: const Icon(
          Icons.playlist_add_rounded,
          color: Colors.white,
          size: 34,
        ),
      ),
      secondaryBackground: canRemove
          ? Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 16),
              color: Colors.red,
              child: const Icon(Icons.delete, color: Colors.white),
            )
          : null,
      confirmDismiss: (direction) => _handleConfirmDismiss(context, direction),
      onDismissed: (_) => widget.onRemove?.call(),
      child: widget.child,
    );
  }
}
