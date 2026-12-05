import 'package:flutter/material.dart';
import '../../models/quality_settings.dart';
import '../../utils/constants.dart';
import '../common/mini_player_aware_bottom_sheet.dart';

class OptionSheetTile extends StatelessWidget {
  const OptionSheetTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title, subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(AppTheme.tileRadius);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        color: selected ? cs.primary : Colors.transparent,
        borderRadius: radius,
        child: ListTile(
          leading: Icon(icon, color: selected ? cs.onPrimary : cs.onSurfaceVariant, size: 20),
          title: Text(
            title,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: selected ? cs.onPrimary : cs.onSurface),
          ),
          subtitle: Text(
            subtitle,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: selected ? cs.onPrimary.withValues(alpha: 0.7) : cs.onSurfaceVariant,
            ),
          ),
          trailing: selected ? Icon(Icons.check_circle_rounded, color: cs.onPrimary, size: 20) : null,
          onTap: onTap,
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
    );
  }
}

void showOptionSheet<T>(
  BuildContext context, {
  required String header,
  required List<T> values,
  required T current,
  required IconData Function(T) iconOf,
  required String Function(T) titleOf,
  required String Function(T) subtitleOf,
  required void Function(T) onSelected,
}) =>
    showAriamiSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      header: AriamiSheetSectionTitle(header),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final value in values)
            OptionSheetTile(
              icon: iconOf(value),
              title: titleOf(value),
              subtitle: subtitleOf(value),
              selected: value == current,
              onTap: () {
                Navigator.pop(context);
                onSelected(value);
              },
            ),
        ],
      ),
    );

IconData downloadQualityIcon(DownloadQuality quality) => switch (quality) {
      DownloadQuality.original => Icons.audio_file_rounded,
      DownloadQuality.high => Icons.high_quality_rounded,
      DownloadQuality.medium => Icons.sd_rounded,
      DownloadQuality.low => Icons.data_saver_on_rounded,
    };
