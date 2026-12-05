import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/download_task.dart';
import '../../services/download/download_manager.dart';
import '../../utils/constants.dart';
import 'global_download_chrome_visibility.dart';

class _DownloadChromeBuilder extends StatefulWidget {
  const _DownloadChromeBuilder({required this.builder});

  final Widget Function(BuildContext, bool isVisible, double? progress, bool showError, Color? errorColor) builder;

  @override
  State<_DownloadChromeBuilder> createState() => _DownloadChromeBuilderState();
}

class _DownloadChromeBuilderState extends State<_DownloadChromeBuilder> with SingleTickerProviderStateMixin {
  final _downloadManager = DownloadManager();
  StreamSubscription<List<DownloadTask>>? _queueSub;
  bool _showError = false;
  String? _lastFailedTaskId;
  late final _flashController = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
  late final _flashColor = ColorTween(begin: Colors.white, end: Colors.red).animate(
    CurvedAnimation(parent: _flashController, curve: Curves.easeInOut),
  );

  @override
  void initState() {
    super.initState();
    _initManager();
  }

  Future<void> _initManager() async {
    await _downloadManager.initialize();
    if (!mounted) return;
    _queueSub = _downloadManager.queueStream.listen((queue) {
      for (final task in queue) {
        if (task.status != DownloadStatus.failed || task.id == _lastFailedTaskId || _showError) continue;
        _lastFailedTaskId = task.id;
        _triggerErrorFlash();
      }
    });
  }

  void _triggerErrorFlash() {
    if (!mounted) return;
    setState(() => _showError = true);
    _flashController.forward().then((_) {
      if (!mounted) return;
      _flashController.reverse().then((_) {
        if (mounted) setState(() => _showError = false);
      });
    });
  }

  @override
  void dispose() {
    _queueSub?.cancel();
    _flashController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chrome = GlobalDownloadChromeVisibility.instance;
    return ListenableBuilder(
      listenable: chrome,
      builder: (_, __) => AnimatedBuilder(
        animation: _flashColor,
        builder: (context, _) =>
            widget.builder(context, chrome.isBarVisible, chrome.sessionProgress, _showError, _flashColor.value),
      ),
    );
  }
}

class DownloadProgressBar extends StatelessWidget {
  const DownloadProgressBar({super.key});

  @override
  Widget build(BuildContext context) => _DownloadChromeBuilder(
        builder: (_, isVisible, progress, showError, errorColor) => AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          height: isVisible ? 4 : 0,
          child: AnimatedOpacity(
            opacity: isVisible ? 1.0 : 0.0,
            duration: const Duration(milliseconds: 300),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              backgroundColor: Colors.grey.withValues(alpha: 0.2),
              valueColor: AlwaysStoppedAnimation<Color>(showError ? errorColor! : Colors.white),
            ),
          ),
        ),
      );
}

class RailDownloadIndicator extends StatelessWidget {
  const RailDownloadIndicator({super.key, this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _DownloadChromeBuilder(
      builder: (context, isVisible, progress, showError, errorColor) {
        final percent = progress != null ? (progress.clamp(0.0, 1.0) * 100).round() : null;
        final ringColor = showError ? (errorColor ?? Colors.red) : Theme.of(context).colorScheme.primary;
        final radius = BorderRadius.circular(12);

        return AnimatedSize(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          child: !isVisible
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tooltip(
                    message: percent != null ? 'Downloading ($percent%) — Tap to view' : 'Downloading — Tap to view',
                    child: Material(
                      color: colors.surfaceHigh,
                      borderRadius: radius,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const ValueKey('tablet-rail-download-indicator'),
                        onTap: onTap,
                        borderRadius: radius,
                        child: Container(
                          width: 54,
                          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
                          decoration: BoxDecoration(
                            borderRadius: radius,
                            border: Border.all(color: colors.border, width: 0.75),
                          ),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            SizedBox(
                              width: 28,
                              height: 28,
                              child: Stack(alignment: Alignment.center, children: [
                                CircularProgressIndicator(
                                  value: progress,
                                  strokeWidth: 2.6,
                                  backgroundColor: colors.textSecondary.withValues(alpha: 0.22),
                                  valueColor: AlwaysStoppedAnimation<Color>(ringColor),
                                ),
                                Icon(Icons.download_rounded, size: 14, color: colors.textPrimary),
                              ]),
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
                          ]),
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
