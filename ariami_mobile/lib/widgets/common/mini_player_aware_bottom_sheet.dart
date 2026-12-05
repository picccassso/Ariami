import 'package:flutter/material.dart';

import '../../services/playback_manager.dart';
import '../../utils/responsive.dart';
import '../download/global_download_chrome_visibility.dart';
import 'bottom_chrome_metrics.dart';
import 'queue_action_confirmation.dart';

class MiniPlayerVisibility extends ChangeNotifier {
  MiniPlayerVisibility._();

  static final instance = MiniPlayerVisibility._();

  int _fullPlayerStackDepth = 0;

  bool get isFullPlayerOnTop => _fullPlayerStackDepth > 0;

  static void pushFullPlayer() {
    instance._fullPlayerStackDepth++;
    instance.notifyListeners();
  }

  static void popFullPlayer() {
    if (instance._fullPlayerStackDepth > 0) {
      instance._fullPlayerStackDepth--;
      instance.notifyListeners();
    }
  }
}

Listenable get miniPlayerPaddingListenables => Listenable.merge([
      PlaybackManager(),
      MiniPlayerVisibility.instance,
      GlobalDownloadChromeVisibility.instance,
    ]);

class MiniPlayerAwareBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, double bottomPadding) builder;

  const MiniPlayerAwareBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: miniPlayerPaddingListenables,
        builder: (ctx, _) => builder(ctx, getMiniPlayerAwareBottomPadding(ctx)),
      );
}

class MiniPlayerScrollPaddingBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, double bottomPadding) builder;

  const MiniPlayerScrollPaddingBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([
          PlaybackManager(),
          GlobalDownloadChromeVisibility.instance,
        ]),
        builder: (ctx, _) =>
            builder(ctx, getMiniPlayerScrollBottomPadding(ctx)),
      );
}

double getMiniPlayerAwareBottomPadding(BuildContext context) =>
    MiniPlayerVisibility.instance.isFullPlayerOnTop
        ? 0.0
        : getMiniPlayerScrollBottomPadding(context);

double getMiniPlayerScrollBottomPadding(BuildContext context) =>
    getBottomChromeHeight(
      context,
      isMiniPlayerVisible: PlaybackManager().currentSong != null,
      isDownloadBarVisible:
          GlobalDownloadChromeVisibility.instance.isBarVisible,
    );

bool isMiniPlayerVisible() =>
    !MiniPlayerVisibility.instance.isFullPlayerOnTop &&
    PlaybackManager().currentSong != null;

class MiniPlayerAwareBottomSheet extends StatelessWidget {
  final Widget child;
  final bool useSafeArea;

  const MiniPlayerAwareBottomSheet({
    super.key,
    required this.child,
    this.useSafeArea = true,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: miniPlayerPaddingListenables,
        builder: (ctx, _) => Padding(
          padding: EdgeInsets.only(bottom: getMiniPlayerAwareBottomPadding(ctx)),
          child: child,
        ),
      );
}

Future<T?> showMiniPlayerAwareBottomSheet<T>({
  required BuildContext context,
  required Widget Function(BuildContext) builder,
  Color? backgroundColor,
  double? elevation,
  ShapeBorder? shape,
  Clip? clipBehavior,
  BoxConstraints? constraints,
  bool isScrollControlled = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  bool useSafeArea = true,
  RouteSettings? routeSettings,
  AnimationController? transitionAnimationController,
  Offset? anchorPoint,
}) {
  dismissQueueActionConfirmation();
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: backgroundColor,
    elevation: elevation,
    shape: shape,
    clipBehavior: clipBehavior,
    constraints:
        constraints ?? const BoxConstraints(maxWidth: kBottomSheetMaxWidth),
    isScrollControlled: isScrollControlled,
    useRootNavigator: useRootNavigator,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: showDragHandle,
    useSafeArea: false,
    routeSettings: routeSettings,
    transitionAnimationController: transitionAnimationController,
    anchorPoint: anchorPoint,
    builder: (ctx) => MiniPlayerAwareBottomSheet(
      useSafeArea: useSafeArea,
      child: builder(ctx),
    ),
  );
}

const double kAriamiSheetCornerRadius = 24.0;

class AriamiSheetHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;

  const AriamiSheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 14)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}

class AriamiSheetSectionTitle extends StatelessWidget {
  final String title;

  const AriamiSheetSectionTitle(this.title, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      );
}

Future<T?> showAriamiSheet<T>({
  required BuildContext context,
  Widget? header,
  List<Widget>? items,
  Widget? child,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useRootNavigator = false,
  Color? backgroundColor,
}) {
  assert(
    (items != null) ^ (child != null),
    'showAriamiSheet requires exactly one of `items` or `child`.',
  );
  dismissQueueActionConfirmation();

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: useRootNavigator,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    showDragHandle: true,
    useSafeArea: false,
    constraints: const BoxConstraints(maxWidth: kBottomSheetMaxWidth),
    backgroundColor: backgroundColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(kAriamiSheetCornerRadius),
      ),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (sheetCtx) => ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.9),
      child: Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom),
        child: SafeArea(
          top: false,
          minimum: EdgeInsets.only(
            bottom: getMiniPlayerAwareBottomPadding(sheetCtx),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (header != null) header,
                if (items != null) ...items,
                if (child != null) child,
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
