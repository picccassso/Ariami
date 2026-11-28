import 'package:flutter/material.dart';
import 'dart:io';
import 'package:url_launcher/url_launcher.dart';
import '../../services/mobile_tailscale_service.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/auth_card.dart';
import '../../widgets/common/setup_dark_theme.dart';

class TailscaleCheckScreen extends StatefulWidget {
  const TailscaleCheckScreen({super.key});

  @override
  State<TailscaleCheckScreen> createState() => _TailscaleCheckScreenState();
}

class _TailscaleCheckScreenState extends State<TailscaleCheckScreen> {
  final _tailscaleService = MobileTailscaleService();
  TailscaleStatus _status = TailscaleStatus.checking;

  @override
  void initState() {
    super.initState();
    _checkTailscale();
  }

  Future<void> _checkTailscale() async {
    setState(() {
      _status = TailscaleStatus.checking;
    });

    final status = await _tailscaleService.checkTailscaleStatus();

    setState(() {
      _status = status;
    });
  }

  Future<void> _openTailscaleStore() async {
    final url = _tailscaleService.getInstallUrl();
    if (url.isNotEmpty) {
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SetupDarkTheme(
      builder: (context) {
        final colors = context.colors;
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('Connect to Your Server')),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxWidth: kSetupContentMaxWidth),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colors.surfaceHigh,
                          borderRadius:
                              BorderRadius.circular(AppTheme.panelRadius),
                          border: Border.all(color: colors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Local network',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'If your phone is on the same Wi-Fi as your desktop, you can connect directly with no extra setup.',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: colors.textSecondary,
                                height: 1.45,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Remote access',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'To use Ariami away from home, install and connect Tailscale on both your desktop and phone.',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: colors.textSecondary,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 28),
                      _buildStatusIcon(colors),
                      const SizedBox(height: 20),
                      Text(
                        _getStatusTitle(),
                        style: Theme.of(context)
                            .textTheme
                            .headlineMedium
                            ?.copyWith(color: colors.textPrimary),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _getStatusDescription(),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.textSecondary,
                              height: 1.5,
                            ),
                        textAlign: TextAlign.center,
                      ),
                      if (_status != TailscaleStatus.connected &&
                          _status != TailscaleStatus.checking) ...[
                        const SizedBox(height: 24),
                        _buildInstructions(colors),
                      ],
                      const SizedBox(height: 28),
                      _buildActionButtons(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStatusIcon(PlayerColors colors) {
    switch (_status) {
      case TailscaleStatus.connected:
        return Icon(
          Icons.check_circle_outline_rounded,
          size: 56,
          color: Colors.green[400],
        );
      case TailscaleStatus.notDetected:
        return const AuthBadge(icon: Icons.info_outline_rounded);
      case TailscaleStatus.installedNotConnected:
        return Icon(
          Icons.warning_amber_rounded,
          size: 56,
          color: Colors.orange[400],
        );
      case TailscaleStatus.checking:
        return const SizedBox(
          width: 48,
          height: 48,
          child: CircularProgressIndicator(strokeWidth: 3),
        );
    }
  }

  String _getStatusTitle() {
    switch (_status) {
      case TailscaleStatus.connected:
        return 'Tailscale Ready';
      case TailscaleStatus.notDetected:
        return 'Tailscale Optional';
      case TailscaleStatus.installedNotConnected:
        return 'Tailscale Not Connected';
      case TailscaleStatus.checking:
        return 'Checking Remote Access...';
    }
  }

  String _getStatusDescription() {
    switch (_status) {
      case TailscaleStatus.connected:
        return 'Tailscale is active. Local setup will work, and remote access will be available too.';
      case TailscaleStatus.notDetected:
        return 'Tailscale was not detected. You can continue with local setup now, but you will need Tailscale later for remote access.';
      case TailscaleStatus.installedNotConnected:
        return 'Tailscale is installed but not connected. You can still continue with local setup, or connect Tailscale now for remote access.';
      case TailscaleStatus.checking:
        return 'Please wait while we check whether Tailscale is available for remote access.';
    }
  }

  Widget _buildInstructions(PlayerColors colors) {
    final instructions = _tailscaleService.getSetupInstructions();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceHigh,
        borderRadius: BorderRadius.circular(AppTheme.panelRadius),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Remote Access Setup',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          ...instructions.map((instruction) => Padding(
                padding: const EdgeInsets.only(bottom: 6.0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('• ',
                        style: TextStyle(
                            fontSize: 14, color: colors.textSecondary)),
                    Expanded(
                      child: Text(
                        instruction,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: colors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              )),
        ],
      ),
    );
  }

  Widget _buildActionButtons() {
    if (_status == TailscaleStatus.checking) {
      return const SizedBox.shrink();
    }

    final actions = <Widget>[];

    if (_status == TailscaleStatus.notDetected) {
      actions.add(
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton.icon(
            onPressed: _openTailscaleStore,
            icon: const Icon(Icons.download, size: 18),
            label: Text(
              Platform.isAndroid ? 'Open Play Store' : 'Open App Store',
            ),
          ),
        ),
      );
    }

    actions.addAll([
      SizedBox(
        width: double.infinity,
        height: 48,
        child: OutlinedButton.icon(
          onPressed: _checkTailscale,
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Check Again'),
        ),
      ),
      SizedBox(
        width: double.infinity,
        height: 48,
        child: ElevatedButton(
          onPressed: () {
            Navigator.pushNamed(context, '/setup/scanner');
          },
          child: Text(
            _status == TailscaleStatus.connected
                ? 'Continue to Scanner'
                : 'Continue with Local Setup',
          ),
        ),
      ),
    ]);

    return Column(
      children: [
        for (final action in actions) ...[
          action,
          if (action != actions.last) const SizedBox(height: 12),
        ],
      ],
    );
  }
}
