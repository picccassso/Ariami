import 'package:flutter/material.dart';
import 'package:ariami_core/ariami_core.dart';

import '../onboarding/onboarding_copy.dart';
import '../onboarding/setup_scaffold.dart';
import '../services/server_initialization_service.dart';
import '../utils/constants.dart';

class ScanningScreen extends StatefulWidget {
  final String musicFolderPath;
  final String?
  nextRoute; // If set, navigates forward to this route instead of popping

  const ScanningScreen({
    super.key,
    required this.musicFolderPath,
    this.nextRoute,
  });

  @override
  State<ScanningScreen> createState() => _ScanningScreenState();
}

class _ScanningScreenState extends State<ScanningScreen> {
  final AriamiHttpServer _httpServer = AriamiHttpServer();
  String _status = 'Preparing scan...';
  bool _isComplete = false;
  bool _hasFailed = false;
  int _albumCount = 0;
  int _songCount = 0;
  int _scannedFileCount = 0;
  int _skippedFileCount = 0;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _startScan();
  }

  Future<void> _startScan() async {
    setState(() {
      _status = 'Scanning media library...';
      _hasFailed = false;
      _isComplete = false;
      _progress = 0;
    });

    try {
      await ServerInitializationService()
          .configureLibraryCacheAndFeatureFlags(_httpServer);

      await _httpServer.libraryManager.scanMusicFolder(
        widget.musicFolderPath,
        onProgress: (stage, message, percentage) {
          if (!mounted) return;
          setState(() {
            _status = message;
            _progress = (percentage.clamp(0, 100) / 100).toDouble();
          });
        },
      );
      if (_httpServer.libraryManager.library == null) {
        throw StateError('The music library scan did not complete.');
      }

      final diagnostics = _httpServer.libraryManager.latestScanDiagnostics;
      if (!mounted) return;
      setState(() {
        _isComplete = true;
        _progress = 1;
        _albumCount = _httpServer.libraryManager.library?.totalAlbums ?? 0;
        _songCount = _httpServer.libraryManager.library?.totalSongs ?? 0;
        _scannedFileCount = _httpServer.libraryManager.latestScannedFileCount;
        _skippedFileCount = diagnostics.skippedFileCount;
        _status = diagnostics.skippedFileCount > 0
            ? 'Scan complete with ${diagnostics.skippedFileCount} skipped file(s)'
            : 'Scan complete!';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = 'Scan failed: $e';
        _hasFailed = true;
      });
    }
  }

  void _continueAfterScan() {
    if (widget.nextRoute != null) {
      Navigator.pushReplacementNamed(context, widget.nextRoute!);
    } else {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    // No back affordance: abandoning an active scan would leave callers
    // waiting. Completion remains here until the user explicitly continues.
    return SetupScreenScaffold(
      helpTopic: OnboardingCopy.scanning,
      allowBack: false,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_hasFailed) ...[
                const Icon(
                  Icons.error_outline_rounded,
                  size: 80,
                  color: AppColors.danger,
                ),
              ] else if (!_isComplete) ...[
                SizedBox(
                  width: 60,
                  height: 60,
                  child: CircularProgressIndicator(
                    value: _progress > 0 ? _progress : null,
                    strokeWidth: 4,
                    color: AppColors.textPrimary,
                  ),
                ),
              ] else ...[
                const Icon(
                  Icons.check_circle_rounded,
                  size: 80,
                  color: AppColors.textPrimary,
                ),
              ],
              const SizedBox(height: 32),
              Text(
                _hasFailed
                    ? 'Could Not Scan Library'
                    : (_isComplete ? 'Scan Complete' : 'Scanning Library'),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.5,
                  color: AppColors.textPrimary,
                ),
              ),
              if (_hasFailed) ...[
                const SizedBox(height: 16),
                Text(
                  _status,
                  style: const TextStyle(
                    fontSize: 15,
                    color: AppColors.danger,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                ElevatedButton.icon(
                  onPressed: _startScan,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pushReplacementNamed(
                    context,
                    '/folder-selection',
                  ),
                  child: const Text('Choose another folder'),
                ),
              ] else if (!_isComplete) ...[
                const SizedBox(height: 16),
                Text(
                  _status,
                  style: const TextStyle(
                      fontSize: 16, color: AppColors.textSecondary),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: 320,
                  child: LinearProgressIndicator(
                    value: _progress > 0 ? _progress : null,
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(999),
                    color: AppColors.textPrimary,
                    backgroundColor: AppColors.surfaceHigh,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${(_progress * 100).round()}%',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ] else ...[
                const SizedBox(height: 24),
                Container(
                  width: 320,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 20,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '$_scannedFileCount',
                        style: const TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const Text(
                        'FILES SCANNED',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Found $_albumCount albums, $_songCount songs',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                if (_skippedFileCount > 0) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.warning.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                      border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: AppColors.warning,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            '$_skippedFileCount file(s) could not be read and were skipped',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.warning,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 32),
                SizedBox(
                  width: 320,
                  child: ElevatedButton(
                    onPressed: _continueAfterScan,
                    child: const Text('Continue'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
