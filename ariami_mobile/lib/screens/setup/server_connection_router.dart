import 'package:flutter/material.dart';

import '../../models/server_info.dart';
import '../../services/api/connection_service.dart';

Future<void> routeForServerInfo(
  BuildContext context,
  ServerInfo serverInfo,
  ConnectionService connectionService,
) async {
  if (serverInfo.authRequired && !serverInfo.legacyMode) {
    Navigator.pushReplacementNamed(context, '/auth/login', arguments: serverInfo);
    return;
  }
  if (serverInfo.legacyMode) {
    Navigator.pushReplacementNamed(context, '/auth/register', arguments: serverInfo);
    return;
  }

  await connectionService.connectToServer(serverInfo);
  if (context.mounted) {
    Navigator.pushReplacementNamed(context, '/setup/permissions');
  }
}
