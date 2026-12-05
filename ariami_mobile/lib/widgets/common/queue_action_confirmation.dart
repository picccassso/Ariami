import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/playback_manager.dart';
import '../../utils/constants.dart';
import 'mini_player_aware_bottom_sheet.dart';

OverlayEntry? _queueConfirmationEntry;
Timer? _queueConfirmationTimer;
DateTime? _lastQueueConfirmationTime;
String? _lastQueueConfirmationMessage;

void dismissQueueActionConfirmation() {
  _queueConfirmationTimer?.cancel();
  _queueConfirmationTimer = null;
  _queueConfirmationEntry?.remove();
  _queueConfirmationEntry = null;
}

void showQueueActionConfirmation(
  BuildContext context, {
  String message = 'Added to end of queue',
  String? actionLabel,
  VoidCallback? onAction,
  String? secondaryActionLabel,
  VoidCallback? onSecondaryAction,
  Duration duration = const Duration(seconds: 3),
}) {
  final now = DateTime.now();
  if (_lastQueueConfirmationTime != null &&
      _lastQueueConfirmationMessage == message &&
      now.difference(_lastQueueConfirmationTime!) <
          const Duration(milliseconds: 500)) {
    return;
  }
  _lastQueueConfirmationTime = now;
  _lastQueueConfirmationMessage = message;

  final overlay = Overlay.maybeOf(context);
  if (overlay == null) return;

  dismissQueueActionConfirmation();

  // Freeze bottom offset once so live chrome changes never bounce the toast.
  final bottomOffset = getMiniPlayerAwareBottomPadding(context) + 24;
  VoidCallback? wrap(VoidCallback? cb) => cb == null
      ? null
      : () {
          dismissQueueActionConfirmation();
          cb();
        };

  _queueConfirmationEntry = OverlayEntry(
    builder: (_) => _QueueActionConfirmation(
      bottomOffset: bottomOffset,
      message: message,
      actionLabel: actionLabel,
      onAction: wrap(onAction),
      secondaryActionLabel: secondaryActionLabel,
      onSecondaryAction: wrap(onSecondaryAction),
    ),
  );
  overlay.insert(_queueConfirmationEntry!);
  _queueConfirmationTimer = Timer(duration, dismissQueueActionConfirmation);
}

void showUndoToast(
  BuildContext context,
  String message, {
  required VoidCallback onUndo,
}) =>
    showQueueActionConfirmation(
      context,
      message: message,
      actionLabel: 'Undo',
      onAction: onUndo,
      duration: const Duration(seconds: 5),
    );

void showQueueAdditionToast(
  BuildContext context, {
  required String message,
  required int firstIndex,
  int count = 1,
  String? secondaryActionLabel,
  VoidCallback? onSecondaryAction,
}) {
  if (firstIndex < 0 || count <= 0) {
    showQueueActionConfirmation(context, message: message);
    return;
  }
  showQueueActionConfirmation(
    context,
    message: message,
    actionLabel: 'Undo',
    onAction: () => unawaited(_undoQueueAddition(firstIndex, count)),
    duration: const Duration(seconds: 5),
    secondaryActionLabel: secondaryActionLabel,
    onSecondaryAction: onSecondaryAction,
  );
}

Future<void> _undoQueueAddition(int firstIndex, int count) async {
  final manager = PlaybackManager();
  for (var i = count - 1; i >= 0; i--) {
    await manager.removeQueueItem(firstIndex + i);
  }
}

class _QueueActionConfirmation extends StatefulWidget {
  final double bottomOffset;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  const _QueueActionConfirmation({
    required this.bottomOffset,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
  });

  @override
  State<_QueueActionConfirmation> createState() =>
      _QueueActionConfirmationState();
}

class _QueueActionConfirmationState extends State<_QueueActionConfirmation>
    with SingleTickerProviderStateMixin {
  bool _isVisible = false;
  double _dragDx = 0;
  double _width = 0;
  int _dragSign = 1;

  late final _leaveController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed) dismissQueueActionConfirmation();
    });

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _isVisible = true);
    });
  }

  @override
  void dispose() {
    _leaveController.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    if (_leaveController.isAnimating) return;
    setState(() {
      _dragDx += details.delta.dx;
      _dragSign = _dragDx < 0 ? -1 : 1;
    });
  }

  void _onDragEnd(DragEndDetails details) {
    if (_leaveController.isAnimating) return;
    final pastThreshold = _width > 0 && _dragDx.abs() > _width * 0.25;
    final flung = details.velocity.pixelsPerSecond.dx.abs() > 600;
    if (pastThreshold || flung) {
      _leaveController.forward();
    } else {
      setState(() => _dragDx = 0);
    }
  }

  Widget _actionButton(
    BuildContext context, {
    required String label,
    required VoidCallback onTap,
    required Color color,
    required FontWeight weight,
    required EdgeInsets padding,
  }) =>
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: Text(
            label,
            style: Theme.of(context)
                .textTheme
                .labelLarge
                ?.copyWith(color: color, fontWeight: weight),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasAction = widget.actionLabel != null && widget.onAction != null;
    final hasSecondary =
        widget.secondaryActionLabel != null && widget.onSecondaryAction != null;

    final bar = Material(
      color: colors.surfaceContainerHigh.withValues(alpha: 0.97),
      borderRadius: BorderRadius.circular(AppTheme.panelRadius),
      elevation: 4,
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.panelRadius),
          border: Border.all(
            color: colors.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Text(
                  widget.message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (hasAction)
              _actionButton(
                context,
                label: widget.actionLabel!,
                onTap: widget.onAction!,
                color: colors.primary,
                weight: FontWeight.w700,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              ),
            if (hasSecondary)
              _actionButton(
                context,
                label: widget.secondaryActionLabel!,
                onTap: widget.onSecondaryAction!,
                color: colors.onSurface.withValues(alpha: 0.6),
                weight: FontWeight.w600,
                padding: const EdgeInsets.fromLTRB(8, 12, 16, 12),
              ),
          ],
        ),
      ),
    );

    return Positioned(
      left: 20,
      right: 20,
      bottom: widget.bottomOffset,
      child: AnimatedSlide(
        offset: _isVisible ? Offset.zero : const Offset(0, 1.2),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: _isVisible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: LayoutBuilder(
            builder: (_, constraints) {
              _width = constraints.maxWidth;
              return GestureDetector(
                onHorizontalDragUpdate: _onDragUpdate,
                onHorizontalDragEnd: _onDragEnd,
                child: AnimatedBuilder(
                  animation: _leaveController,
                  builder: (_, child) {
                    final leave = _leaveController.value;
                    final dx = (_dragDx + _dragSign * leave * _width) / _width;
                    return FractionalTranslation(
                      translation: Offset(dx, 0),
                      child: Opacity(opacity: 1 - leave, child: child),
                    );
                  },
                  child: (hasAction || hasSecondary)
                      ? bar
                      : IgnorePointer(child: bar),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
