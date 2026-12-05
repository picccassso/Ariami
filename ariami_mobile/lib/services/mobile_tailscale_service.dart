import 'dart:io';

enum TailscaleStatus {
  connected,
  notDetected,
  installedNotConnected,
  checking,
}

class MobileTailscaleService {
  Future<TailscaleStatus> checkTailscaleStatus() async {
    try {
      final keywords = Platform.isAndroid
          ? const ['tun', 'tailscale']
          : Platform.isIOS
              ? const ['utun']
              : const <String>[];
      if (keywords.isEmpty) return TailscaleStatus.notDetected;

      final interfaces = await NetworkInterface.list();
      final connected = interfaces.any(
        (iface) => keywords.any(iface.name.toLowerCase().contains),
      );
      return connected ? TailscaleStatus.connected : TailscaleStatus.notDetected;
    } catch (_) {
      return TailscaleStatus.notDetected;
    }
  }

  String getInstallUrl() {
    if (Platform.isAndroid) {
      return 'https://play.google.com/store/apps/details?id=com.tailscale.ipn';
    }
    if (Platform.isIOS) {
      return 'https://apps.apple.com/us/app/tailscale/id1470499037';
    }
    return '';
  }

  List<String> getSetupInstructions() {
    if (Platform.isAndroid) {
      return const [
        'Install Tailscale from Google Play',
        'Grant VPN permissions to Tailscale',
        'Sign in to your Tailscale account',
        'Ensure VPN is connected',
      ];
    }
    if (Platform.isIOS) {
      return const [
        'Install Tailscale from the App Store',
        'Enable VPN in Settings > Tailscale',
        'Sign in to your Tailscale account',
        'Ensure VPN is active',
      ];
    }
    return const [];
  }
}
