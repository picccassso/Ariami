import 'package:flutter/material.dart';
import 'dart:async';
import '../../models/download_task.dart';
import '../../services/download/download_manager.dart';
import '../../utils/constants.dart';
import 'global_download_chrome_visibility.dart';

class DownloadProgressBar extends StatefulWidget {
  const DownloadProgressBar({super.key});

  @override
  State<DownloadProgressBar> createState() => _DownloadProgressBarState();
}

class _DownloadProgressBarState extends State<DownloadProgressBar>
    with SingleTickerProviderStateMixin {
  final DownloadManager _downloadManager = DownloadManager();

  StreamSubscription<List<DownloadTask>>? _queueSubscription;

  bool _showError = false;
  String? _lastFailedTaskId;

  late AnimationController _errorFlashController;
  late Animation<Color?> _errorColorAnimation;

  @override
  void initState() {
    super.initState();

    _errorFlashController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    _errorColorAnimation = ColorTween(
      begin: Colors.white,
      end: Colors.red,
    ).animate(CurvedAnimation(
      parent: _errorFlashController,
      curve: Curves.easeInOut,
    ));

    _initializeDownloadManager();
  }

  Future<void> _initializeDownloadManager() async {
    await _downloadManager.initialize();

    _queueSubscription = _downloadManager.queueStream.listen((queue) {
      for (final task in queue) {
        if (task.status != DownloadStatus.failed) {
          continue;
        }
        if (task.id == _lastFailedTaskId || _showError) {
          continue;
        }
        _lastFailedTaskId = task.id;
        _triggerErrorFlash();
      }
    });
  }

  void _triggerErrorFlash() {
    setState(() {
      _showError = true;
    });

    _errorFlashController.forward().then((_) {
      _errorFlashController.reverse().then((_) {
        if (mounted) {
          setState(() {
            _showError = false;
          });
        }
      });
    });
  }

  @override
  void dispose() {
    _queueSubscription?.cancel();
    _errorFlashController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: GlobalDownloadChromeVisibility.instance,
      builder: (context, _) {
        final chrome = GlobalDownloadChromeVisibility.instance;
        final isVisible = chrome.isBarVisible;
        final sessionProgress = chrome.sessionProgress;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          height: isVisible ? 4 : 0,
          child: AnimatedOpacity(
            opacity: isVisible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 300),
            child: AnimatedBuilder(
              animation: _errorColorAnimation,
              builder: (context, child) {
                return LinearProgressIndicator(
                  value: sessionProgress,
                  minHeight: 4,
                  backgroundColor: Colors.grey.withValues(alpha: 0.2),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    _showError ? _errorColorAnimation.value! : Colors.white,
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// Compact circular download progress indicator for the slim tablet navigation
/// rail. Replaces the thin 4px phone bar (which looked like a stray line inside
/// a 72px rail) with a clear progress ring, download icon, and percentage.
class RailDownloadIndicator extends StatefulWidget {
  const RailDownloadIndicator({
    super.key,
    this.onTap,
  });

  final VoidCallback? onTap;

  @override
  State<RailDownloadIndicator> createState() => _RailDownloadIndicatorState();
}

class _RailDownloadIndicatorState extends State<RailDownloadIndicator>
    with SingleTickerProviderStateMixin {
  final DownloadManager _downloadManager = DownloadManager();
  StreamSubscription<List<DownloadTask>>? _queueSubscription;
  bool _showError = false;
  String? _lastFailedTaskId;

  late AnimationController _errorFlashController;
  late Animation<Color?> _errorColorAnimation;

  @override
  void initState() {
    super.initState();
    _errorFlashController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _errorColorAnimation = ColorTween(
      begin: Colors.white,
      end: Colors.red,
    ).animate(CurvedAnimation(
      parent: _errorFlashController,
      curve: Curves.easeInOut,
    ));
    _initializeDownloadManager();
  }

  Future<void> _initializeDownloadManager() async {
    await _downloadManager.initialize();
    _queueSubscription = _downloadManager.queueStream.listen((queue) {
      for (final task in queue) {
        if (task.status != DownloadStatus.failed) continue;
        if (task.id == _lastFailedTaskId || _showError) continue;
        _lastFailedTaskId = task.id;
        _triggerErrorFlash();
      }
    });
  }

  void _triggerErrorFlash() {
    if (!mounted) return;
    setState(() => _showError = true);
    _errorFlashController.forward().then((_) {
      _errorFlashController.reverse().then((_) {
        if (mounted) setState(() => _showError = false);
      });
    });
  }

  @override
  void dispose() {
    _queueSubscription?.cancel();
    _errorFlashController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return ListenableBuilder(
      listenable: GlobalDownloadChromeVisibility.instance,
      builder: (context, _) {
        final chrome = GlobalDownloadChromeVisibility.instance;
        final isVisible = chrome.isBarVisible;
        final progress = chrome.sessionProgress;
        final percent =
            progress != null ? (progress.clamp(0.0, 1.0) * 100).round() : null;

        return AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: isVisible
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tooltip(
                    message: percent != null
                        ? 'Downloading ($percent%) — Tap to view'
                        : 'Downloading — Tap to view',
                    child: Material(
                      color: colors.surfaceHigh,
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('tablet-rail-download-indicator'),
                        onTap: widget.onTap,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 54,
                          padding: const EdgeInsets.symmetric(
                            vertical: 7,
                            horizontal: 4,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: colors.border,
                              width: 0.75,
                            ),
                          ),
                          child: AnimatedBuilder(
                            animation: _errorColorAnimation,
                            builder: (context, _) {
                              final ringColor = _showError
                                  ? (_errorColorAnimation.value ?? Colors.red)
                                  : Theme.of(context).colorScheme.primary;
                              return Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        CircularProgressIndicator(
                                          value: progress,
                                          strokeWidth: 2.6,
                                          backgroundColor: colors.textSecondary
                                              .withValues(alpha: 0.22),
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                            ringColor,
                                          ),
                                        ),
                                        Icon(
                                          Icons.download_rounded,
                                          size: 14,
                                          color: colors.textPrimary,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    percent != null ? '$percent%' : '...',
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textPrimary,
                                      fontFeatures: AppTheme.tabular,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        );
      },
    );
  }
}
