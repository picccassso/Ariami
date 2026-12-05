import '../api/connection_service.dart';
import 'offline_playback_service.dart';

enum ManualOfflineReconnectOutcome { success, authFailure, networkFailure }

enum LibraryRefreshOutcome {
  ok,
  showSyncFailedSnack,
  showSessionExpiredSnack,
  showManualReconnectFailedSnack,
  navigateToWelcomeScreen,
}

Future<ManualOfflineReconnectOutcome> reconnectFromManualOffline({
  required OfflinePlaybackService offline,
  required ConnectionService connection,
}) async {
  await offline.setManualOfflineMode(false);
  if (await connection.tryRestoreConnection()) {
    return ManualOfflineReconnectOutcome.success;
  }
  if (connection.didLastRestoreFailForAuth) {
    return ManualOfflineReconnectOutcome.authFailure;
  }
  await offline.setManualOfflineMode(true);
  return ManualOfflineReconnectOutcome.networkFailure;
}
