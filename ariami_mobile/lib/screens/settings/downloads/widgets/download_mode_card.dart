import 'package:flutter/material.dart';

import '../../../../models/quality_settings.dart';
import '../../../../widgets/settings/option_sheet.dart';
import 'download_ui_kit.dart';

class DownloadModeCard extends StatelessWidget {
  const DownloadModeCard({
    super.key,
    required this.isDark,
    this.currentQuality,
    this.onQualityChanged,
    this.downloadQuality,
    this.downloadOriginal,
    this.onChanged,
  });

  final bool isDark;
  final DownloadQuality? currentQuality;
  final ValueChanged<DownloadQuality>? onQualityChanged;
  final StreamingQuality? downloadQuality;
  final bool? downloadOriginal;
  final ValueChanged<bool>? onChanged;

  DownloadQuality get _effectiveQuality {
    if (currentQuality != null) return currentQuality!;
    if (downloadOriginal == true) return DownloadQuality.original;
    if (downloadQuality != null) {
      return DownloadQuality.fromSettings(
        quality: downloadQuality!,
        isOriginal: downloadOriginal ?? false,
      );
    }
    return DownloadQuality.high;
  }

  void _showQualityPicker(BuildContext context) => showOptionSheet<DownloadQuality>(
        context,
        header: 'Download quality',
        values: DownloadQuality.values,
        current: _effectiveQuality,
        iconOf: downloadQualityIcon,
        titleOf: (q) => q.displayName,
        subtitleOf: (q) => q.description,
        onSelected: (quality) {
          onQualityChanged?.call(quality);
          onChanged?.call(quality == DownloadQuality.original);
        },
      );

  @override
  Widget build(BuildContext context) {
    final quality = _effectiveQuality;
    final onSurfaceVariant = Theme.of(context).colorScheme.onSurfaceVariant;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _showQualityPicker(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(Icons.speed_rounded, size: 20, color: DownloadColors.fg(isDark)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Download Quality', style: DownloadColors.text(isDark, 14, FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      quality.description,
                      style: DownloadColors.text(isDark, 12, FontWeight.w500, color: DownloadColors.muted(isDark)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        quality.displayName,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: DownloadColors.text(isDark, 14, FontWeight.w500, color: onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.chevron_right_rounded, color: onSurfaceVariant, size: 20),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
