import 'dart:io';

import 'package:flutter/material.dart';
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
    setState(() => _status = TailscaleStatus.checking);
    final status = await _tailscaleService.checkTailscaleStatus();
    if (mounted) setState(() => _status = status);
  }

  Future<void> _openTailscaleStore() async {
    final url = _tailscaleService.getInstallUrl();
    if (url.isEmpty) return;
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  (Widget icon, String title, String description) _statusPresentation() =>
      switch (_status) {
        TailscaleStatus.connected => (
            Icon(Icons.check_circle_outline_rounded, size: 56, color: Colors.green[400]),
            'Tailscale Ready',
            'Tailscale is active. Local setup will work, and remote access will be available too.',
          ),
        TailscaleStatus.notDetected => (
            const AuthBadge(icon: Icons.info_outline_rounded),
            'Tailscale Optional',
            'Tailscale was not detected. You can continue with local setup now, but you will need Tailscale later for remote access.',
          ),
        TailscaleStatus.installedNotConnected => (
            Icon(Icons.warning_amber_rounded, size: 56, color: Colors.orange[400]),
            'Tailscale Not Connected',
            'Tailscale is installed but not connected. You can still continue with local setup, or connect Tailscale now for remote access.',
          ),
        TailscaleStatus.checking => (
            const SizedBox(width: 48, height: 48, child: CircularProgressIndicator(strokeWidth: 3)),
            'Checking Remote Access...',
            'Please wait while we check whether Tailscale is available for remote access.',
          ),
      };

  Widget _panel(PlayerColors colors, Widget child) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colors.surfaceHigh,
          borderRadius: BorderRadius.circular(AppTheme.panelRadius),
          border: Border.all(color: colors.border),
        ),
        child: child,
      );

  Widget _actionButton(Widget child) =>
      SizedBox(width: double.infinity, height: 48, child: child);

  @override
  Widget build(BuildContext context) {
    final (statusIcon, statusTitle, statusDescription) = _statusPresentation();
    return SetupDarkTheme(
      builder: (context) {
        final colors = context.colors;
        final textTheme = Theme.of(context).textTheme;
        final headingStyle = TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: colors.textPrimary,
        );
        final bodyStyle = TextStyle(
          fontSize: 13.5,
          color: colors.textSecondary,
          height: 1.45,
        );

        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('Connect to Your Server')),
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: kSetupContentMaxWidth),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _panel(
                        colors,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Local network', style: headingStyle),
                            const SizedBox(height: 4),
                            Text(
                              'If your phone is on the same Wi-Fi as your desktop, you can connect directly with no extra setup.',
                              style: bodyStyle,
                            ),
                            const SizedBox(height: 14),
                            Text('Remote access', style: headingStyle),
                            const SizedBox(height: 4),
                            Text(
                              'To use Ariami away from home, install and connect Tailscale on both your desktop and phone.',
                              style: bodyStyle,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 28),
                      statusIcon,
                      const SizedBox(height: 20),
                      Text(
                        statusTitle,
                        style: textTheme.headlineMedium?.copyWith(color: colors.textPrimary),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        statusDescription,
                        style: textTheme.bodyMedium?.copyWith(color: colors.textSecondary, height: 1.5),
                        textAlign: TextAlign.center,
                      ),
                      if (_status != TailscaleStatus.connected &&
                          _status != TailscaleStatus.checking) ...[
                        const SizedBox(height: 24),
                        _panel(
                          colors,
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Remote Access Setup', style: headingStyle),
                              const SizedBox(height: 10),
                              for (final step in _tailscaleService.getSetupInstructions())
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('• ', style: TextStyle(fontSize: 14, color: colors.textSecondary)),
                                      Expanded(child: Text(step, style: bodyStyle)),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 28),
                      if (_status != TailscaleStatus.checking) ...[
                        if (_status == TailscaleStatus.notDetected) ...[
                          _actionButton(
                            OutlinedButton.icon(
                              onPressed: _openTailscaleStore,
                              icon: const Icon(Icons.download, size: 18),
                              label: Text(
                                Platform.isAndroid ? 'Open Play Store' : 'Open App Store',
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        _actionButton(
                          OutlinedButton.icon(
                            onPressed: _checkTailscale,
                            icon: const Icon(Icons.refresh, size: 18),
                            label: const Text('Check Again'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        _actionButton(
                          ElevatedButton(
                            onPressed: () => Navigator.pushNamed(context, '/setup/scanner'),
                            child: Text(
                              _status == TailscaleStatus.connected
                                  ? 'Continue to Scanner'
                                  : 'Continue with Local Setup',
                            ),
                          ),
                        ),
                      ],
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
}
