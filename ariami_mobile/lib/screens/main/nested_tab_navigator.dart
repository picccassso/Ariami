import 'package:flutter/material.dart';
import '../../utils/constants.dart';

class NestedTabNavigator extends StatefulWidget {
  const NestedTabNavigator({
    super.key,
    required this.navigatorKey,
    required this.onGenerateRoute,
    this.onBackAtRoot,
    this.initialRoute = '/',
    this.isActive = true,
    this.onCanPopChanged,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final RouteFactory onGenerateRoute;
  final VoidCallback? onBackAtRoot;
  final ValueChanged<bool>? onCanPopChanged;
  final String initialRoute;
  final bool isActive;

  @override
  State<NestedTabNavigator> createState() => _NestedTabNavigatorState();
}

class _NestedTabNavigatorState extends State<NestedTabNavigator> {
  bool _nestedCanPop = false;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !widget.isActive) return;
        final navigator = widget.navigatorKey.currentState;
        if (_nestedCanPop || (navigator?.canPop() ?? false)) {
          navigator?.maybePop();
          return;
        }
        if (!(await navigator?.maybePop() ?? false)) {
          widget.onBackAtRoot?.call();
        }
      },
      child: NotificationListener<NavigationNotification>(
        onNotification: (notification) {
          final effectiveCanPop =
              (widget.navigatorKey.currentState?.canPop() ?? false) ||
                  notification.canHandlePop;
          if (effectiveCanPop != _nestedCanPop) {
            setState(() => _nestedCanPop = effectiveCanPop);
            widget.onCanPopChanged?.call(effectiveCanPop);
          }
          if (!widget.isActive) return true;
          // Always claim canHandlePop so the OS does not exit when at root.
          if (!notification.canHandlePop) {
            const NavigationNotification(canHandlePop: true).dispatch(context);
            return true;
          }
          return false;
        },
        child: Theme(
          data: Theme.of(context).copyWith(
            pageTransitionsTheme: AppTheme.nestedNavigatorPageTransitions,
          ),
          child: Navigator(
            key: widget.navigatorKey,
            initialRoute: widget.initialRoute,
            onGenerateRoute: widget.onGenerateRoute,
          ),
        ),
      ),
    );
  }
}
