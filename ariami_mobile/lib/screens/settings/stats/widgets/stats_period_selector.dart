import 'package:flutter/material.dart';

import '../../../../services/stats/period_stats_loader.dart';
import '../../../../utils/constants.dart';

class StatsPeriodSelector extends StatelessWidget {
  const StatsPeriodSelector({
    super.key,
    required this.range,
    required this.canStepBack,
    required this.canStepForward,
    required this.onStep,
    required this.onPickDay,
    required this.onSelectGranularity,
  });

  static const _granularities = [
    (StatsRangeKind.day, 'Day'),
    (StatsRangeKind.week, 'Week'),
    (StatsRangeKind.month, 'Month'),
    (StatsRangeKind.year, 'Year'),
    (StatsRangeKind.all, 'All'),
  ];

  final StatsRange range;
  final bool canStepBack, canStepForward;
  final ValueChanged<int> onStep;
  final VoidCallback onPickDay;
  final ValueChanged<StatsRangeKind> onSelectGranularity;

  Widget _chevron(ColorScheme cs, IconData icon, bool enabled, VoidCallback onTap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon,
              size: 26,
              color: enabled ? cs.onSurface : cs.onSurfaceVariant.withValues(alpha: 0.35)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppTheme.tileRadius),
        border: Border.all(color: context.colors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _chevron(cs, Icons.chevron_left_rounded, canStepBack, () => onStep(-1)),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: range.isSingleDay ? onPickDay : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(range.title(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.heading(16, color: cs.onSurface)),
                        if (range.isSingleDay) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.calendar_today_rounded, size: 13, color: cs.onSurfaceVariant),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              _chevron(cs, Icons.chevron_right_rounded, canStepForward, () => onStep(1)),
            ],
          ),
          Row(
            children: [
              for (final (kind, label) in _granularities)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: StatsSegmentChip(
                      label: label,
                      selected: kind == StatsRangeKind.day ? range.isSingleDay : range.kind == kind,
                      onTap: () => onSelectGranularity(kind),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class StatsSegmentChip extends StatelessWidget {
  const StatsSegmentChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final bool selected, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = !enabled
        ? cs.onSurfaceVariant.withValues(alpha: 0.4)
        : (selected ? cs.onSecondary : cs.onSurfaceVariant);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? cs.secondary : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.tileRadius),
        ),
        child: Text(label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: fg)),
      ),
    );
  }
}
