import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../services/api/connection_service.dart';
import '../../services/theme_service.dart';
import '../../utils/server_disconnect.dart';
import '../../widgets/common/confirm_dialog.dart';

AppBar settingsAppBar(
  BuildContext context,
  String title, {
  List<Widget>? actions,
  bool chevronBack = true,
}) {
  final colorScheme = Theme.of(context).colorScheme;
  return AppBar(
    title: Text(title),
    titleTextStyle: TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.bold,
      color: colorScheme.onSurface,
    ),
    centerTitle: false,
    backgroundColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    leading: chevronBack
        ? IconButton(
            icon: Icon(LucideIcons.chevronLeft, size: 20, color: colorScheme.onSurface),
            onPressed: () => Navigator.pop(context),
          )
        : null,
    actions: actions,
  );
}

Switch settingsSwitch(
  ColorScheme colorScheme, {
  required bool value,
  required ValueChanged<bool> onChanged,
}) =>
    Switch(
      value: value,
      activeThumbColor: colorScheme.onPrimary,
      activeTrackColor: colorScheme.primary,
      inactiveThumbColor: colorScheme.onSurfaceVariant,
      inactiveTrackColor: colorScheme.surfaceContainerHighest,
      onChanged: onChanged,
    );

Future<bool> confirmAndLogout(
  BuildContext context,
  ConnectionService connectionService, {
  VoidCallback? onConfirmed,
  bool pushRootRoute = false,
}) async {
  final confirmed = await showConfirmDialog(
    context,
    title: 'Log out',
    message: 'Are you sure you want to log out of this account?',
    confirmLabel: 'Log out',
    destructive: true,
  );
  if (confirmed != true) return false;

  onConfirmed?.call();
  final serverInfo = connectionService.serverInfo;
  try {
    await connectionService.logout();
    await ThemeService().setThemeSource(ThemeSource.darkNeutral);
    if (!context.mounted) return true;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (serverInfo != null) {
      navigator.pushNamedAndRemoveUntil('/auth/login', (_) => false, arguments: serverInfo);
    } else if (pushRootRoute) {
      navigator.pushNamedAndRemoveUntil('/', (_) => false);
    } else {
      navigateToWelcomeScreen(context);
    }
    return true;
  } catch (_) {
    return false;
  }
}
