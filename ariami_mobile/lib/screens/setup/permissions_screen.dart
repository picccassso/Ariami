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

  Future<void> _requestPermission(
    Future<PermissionStatus> Function() request,
    String permissionName,
  ) async {
    setState(() => _isProcessing = true);
    final status = await request();
    if (!mounted) return;
    setState(() => _isProcessing = false);

    if (status.isGranted) {
      _moveToNextStep();
    } else if (_permissionsService.isPermanentlyDenied(status)) {
      _showDialog(
        title: '$permissionName Permission Required',
        message: 'Please enable $permissionName permission in your device settings.',
        cancelLabel: 'Cancel',
        confirmLabel: 'Open Settings',
        useElevatedConfirm: true,
        onConfirm: openAppSettings,
      );
    }
  }

  void _showDialog({
    required String title,
    required String message,
    required String cancelLabel,
    required String confirmLabel,
    required VoidCallback onConfirm,
    bool useElevatedConfirm = false,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        void confirm() {
          Navigator.pop(dialogContext);
          onConfirm();
        }

        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(cancelLabel),
            ),
            if (useElevatedConfirm)
              ElevatedButton(onPressed: confirm, child: Text(confirmLabel))
            else
              TextButton(onPressed: confirm, child: Text(confirmLabel)),
          ],
        );
      },
    );
  }

  void _moveToNextStep() {
    if (_currentStep == 0 && _permissionsService.isStoragePermissionNeeded()) {
      setState(() => _currentStep = 1);
    } else {
      Navigator.pushReplacementNamed(context, '/main');
    }
  }

  void _skipCurrentStep() {
    if (_currentStep == 0) {
      _showDialog(
        title: 'Limited Functionality',
        message: 'Without notifications, you won\'t see playback controls in your notification panel.',
        cancelLabel: 'Go Back',
        confirmLabel: 'Skip Anyway',
        onConfirm: _moveToNextStep,
      );
    } else {
      _showDialog(
        title: 'No Offline Playback',
        message: 'Without storage access, you won\'t be able to download music for offline playback.',
        cancelLabel: 'Go Back',
        confirmLabel: 'Skip Anyway',
        onConfirm: () => Navigator.pushReplacementNamed(context, '/main'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalSteps = _permissionsService.isStoragePermissionNeeded() ? 2 : 1;
    final isNotification = _currentStep == 0;

    return SetupDarkTheme(
      builder: (context) {
        final colors = context.colors;
        final textTheme = Theme.of(context).textTheme;
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('Setup Permissions')),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: ContentWidthLimiter(
                maxWidth: kSetupContentMaxWidth,
                child: Column(
                  children: [
                    Text(
                      'Step ${_currentStep + 1} of $totalSteps',
                      style: TextStyle(fontSize: 14, color: colors.textSecondary),
                    ),
                    const SizedBox(height: 28),
                    Expanded(
                      child: SingleChildScrollView(
                        child: Column(
                          children: [
                            const SizedBox(height: 12),
                            AuthBadge(
                              icon: isNotification
                                  ? Icons.notifications_active_outlined
                                  : Icons.download_for_offline_outlined,
                            ),
                            const SizedBox(height: 20),
                            Text(
                              isNotification ? 'Notification Permission' : 'Storage Permission',
                              style: textTheme.headlineMedium?.copyWith(color: colors.textPrimary),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              isNotification
                                  ? 'Show playback controls in notification panel'
                                  : 'Download music for offline playback',
                              style: textTheme.bodyMedium?.copyWith(
                                color: colors.textSecondary,
                                height: 1.5,
                              ),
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
                                    isNotification
                                        ? '• Control playback without opening the app\n'
                                            '• See what\'s currently playing\n'
                                            '• Quick access to pause/play, skip tracks'
                                        : '• Download songs for offline listening\n'
                                            '• Save mobile data\n'
                                            '• Listen without internet connection',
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
                                onPressed: _isProcessing
                                    ? null
                                    : () => _requestPermission(
                                          isNotification
                                              ? _permissionsService.requestNotificationPermission
                                              : _permissionsService.requestStoragePermission,
                                          isNotification ? 'Notifications' : 'Storage',
                                        ),
                                child: _isProcessing
                                    ? SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Theme.of(context).colorScheme.onPrimary,
                                        ),
                                      )
                                    : Text(
                                        isNotification
                                            ? 'Allow Notifications'
                                            : 'Allow Storage Access',
                                      ),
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
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
