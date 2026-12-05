import 'dart:io';

import 'package:permission_handler/permission_handler.dart' hide openAppSettings;
import 'package:permission_handler/permission_handler.dart' as ph
    show openAppSettings;

class PermissionsService {
  Future<PermissionStatus> requestNotificationPermission() async =>
      Platform.isAndroid || Platform.isIOS
          ? Permission.notification.request()
          : PermissionStatus.granted;

  Future<PermissionStatus> requestStoragePermission() async {
    if (!Platform.isAndroid) return PermissionStatus.granted;
    final statuses = await [
      Permission.audio,
      Permission.photos,
      Permission.videos,
    ].request();
    return statuses[Permission.audio] ?? PermissionStatus.denied;
  }

  bool isPermanentlyDenied(PermissionStatus status) =>
      status.isPermanentlyDenied;

  Future<bool> openAppSettings() => ph.openAppSettings();

  bool isStoragePermissionNeeded() => Platform.isAndroid;
}
