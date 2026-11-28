import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../services/permissions_service.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/auth_card.dart';
import '../../widgets/common/setup_dark_theme.dart';

class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> {
  final _permissionsService = PermissionsService();
  int _currentStep = 0;
  bool _isProcessing = false;

  Future<void> _requestNotificationPermission() async {
    setState(() {
      _isProcessing = true;
    });

    final status = await _permissionsService.requestNotificationPermission();

    setState(() {
      _isProcessing = false;
    });

    if (status.isGranted) {
      _moveToNextStep();
    } else if (_permissionsService.isPermanentlyDenied(status)) {
      _showPermanentlyDeniedDialog('Notifications');
    }
  }

  Future<void> _requestStoragePermission() async {
    setState(() {
      _isProcessing = true;
    });

    final status = await _permissionsService.requestStoragePermission();

    setState(() {
      _isProcessing = false;
    });

    if (status.isGranted) {
      _moveToNextStep();
    } else if (_permissionsService.isPermanentlyDenied(status)) {
      _showPermanentlyDeniedDialog('Storage');
    }
  }

  void _showPermanentlyDeniedDialog(String permissionName) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$permissionName Permission Required'),
        content: Text(
          'Please enable $permissionName permission in your device settings.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              openAppSettings();
            },
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }

  void _moveToNextStep() {
    if (_currentStep == 0) {
      // From notification to storage (or finish if iOS)
      if (_permissionsService.isStoragePermissionNeeded()) {
        setState(() {
          _currentStep = 1;
        });
      } else {
        _finishSetup();
      }
    } else {
      _finishSetup();
    }
  }

  void _skipCurrentStep() {
    if (_currentStep == 0) {
      _showSkipWarning(
        'Limited Functionality',
        'Without notifications, you won\'t see playback controls in your notification panel.',
        () => _moveToNextStep(),
      );
    } else {
      _showSkipWarning(
        'No Offline Playback',
        'Without storage access, you won\'t be able to download music for offline playback.',
        () => _finishSetup(),
      );
    }
  }

  void _showSkipWarning(String title, String message, VoidCallback onConfirm) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Go Back'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              onConfirm();
            },
            child: const Text('Skip Anyway'),
          ),
        ],
      ),
    );
  }

  void _finishSetup() {
    Navigator.pushReplacementNamed(context, '/main');
  }

  @override
  Widget build(BuildContext context) {
    return SetupDarkTheme(
      builder: (context) => Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Setup Permissions')),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: ContentWidthLimiter(
              maxWidth: kSetupContentMaxWidth,
              child: Column(
                children: [
                  _buildProgressIndicator(context),
                  const SizedBox(height: 28),
                  Expanded(
                    child: _currentStep == 0
                        ? _buildPermissionStep(
                            context,
                            icon: Icons.notifications_active_outlined,
                            title: 'Notification Permission',
                            subtitle:
                                'Show playback controls in notification panel',
                            reasons:
                                '• Control playback without opening the app\n'
                                '• See what\'s currently playing\n'
                                '• Quick access to pause/play, skip tracks',
                            allowText: 'Allow Notifications',
                            onAllow: _requestNotificationPermission,
                          )
                        : _buildPermissionStep(
                            context,
                            icon: Icons.download_for_offline_outlined,
                            title: 'Storage Permission',
                            subtitle: 'Download music for offline playback',
                            reasons:
                                '• Download songs for offline listening\n'
                                '• Save mobile data\n'
                                '• Listen without internet connection',
                            allowText: 'Allow Storage Access',
                            onAllow: _requestStoragePermission,
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProgressIndicator(BuildContext context) {
    final totalSteps = _permissionsService.isStoragePermissionNeeded() ? 2 : 1;

    return Text(
      'Step ${_currentStep + 1} of $totalSteps',
      style: TextStyle(fontSize: 14, color: context.colors.textSecondary),
    );
  }

  Widget _buildPermissionStep(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required String reasons,
    required String allowText,
    required VoidCallback onAllow,
  }) {
    final colors = context.colors;
    return SingleChildScrollView(
      child: Column(
        children: [
          const SizedBox(height: 12),
          AuthBadge(icon: icon),
          const SizedBox(height: 20),
          Text(
            title,
            style: Theme.of(context)
                .textTheme
                .headlineMedium
                ?.copyWith(color: colors.textPrimary),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: colors.textSecondary, height: 1.5),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          Container(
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
                  'Why we need this',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  reasons,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.5,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _isProcessing ? null : onAllow,
              child: _isProcessing
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Theme.of(context).colorScheme.onPrimary,
                      ),
                    )
                  : Text(allowText),
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: _isProcessing ? null : _skipCurrentStep,
            style: TextButton.styleFrom(foregroundColor: colors.textSecondary),
            child: const Text('Skip'),
          ),
        ],
      ),
    );
  }
}
