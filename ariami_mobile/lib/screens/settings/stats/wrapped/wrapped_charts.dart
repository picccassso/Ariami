import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'wrapped_palettes.dart';

class WrappedGenreDnaBar extends StatelessWidget {
  const WrappedGenreDnaBar({super.key, required this.families, this.height = 16});

  final List<WrappedGenreFamily> families;
  final double height;

  @override
  Widget build(BuildContext context) {
    final top = families.take(6).toList();
    if (top.isEmpty) return const SizedBox.shrink();
    final total = top.fold<double>(0, (s, f) => s + f.share);
    final denom = total > 0 ? total : 1.0;

    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            for (var i = 0; i < top.length; i++) ...[
              if (i > 0) const SizedBox(width: 2),
              Expanded(
                flex: math.max(1, ((top[i].share / denom) * 1000).round()),
                child: Container(color: WrappedPalettes.genreColor(top[i].name)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Widget wrappedBarItem({
  required double heightFactor,
  required Color barColor,
  required String bottomLabel,
  required Color bottomLabelColor,
  String? topLabel,
  Color? topLabelColor,
  Color? borderColor,
  double radius = 4,
  double hPad = 3,
  double labelSize = 11,
  double bottomGap = 5,
  VoidCallback? onTap,
}) =>
    Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (topLabel != null) ...[
                Text(topLabel, style: WrappedType.heading(10.5, color: topLabelColor)),
                const SizedBox(height: 4),
              ],
              Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: heightFactor,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(radius),
                        border: borderColor != null ? Border.all(color: borderColor, width: 1.5) : null,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: bottomGap),
              Text(bottomLabel,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: WrappedType.heading(labelSize, color: bottomLabelColor)),
            ],
          ),
        ),
      ),
    );

class WrappedSeasonsRibbon extends StatelessWidget {
  const WrappedSeasonsRibbon({
    super.key,
    required this.buckets,
    required this.ink,
    required this.mutedInk,
    this.height = 136,
    this.selectedKey,
    this.onSelect,
  });

  final List<WrappedSeasonBucket> buckets;
  final Color ink, mutedInk;
  final double height;
  final String? selectedKey;
  final ValueChanged<WrappedSeasonBucket>? onSelect;

  @override
  Widget build(BuildContext context) {
    if (buckets.isEmpty) return const SizedBox.shrink();
    final maxMs = buckets.fold<int>(1, (m, b) => math.max(m, b.listenedMs));

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final b in buckets)
            wrappedBarItem(
              heightFactor: b.listenedMs <= 0 ? 0.06 : (b.listenedMs / maxMs).clamp(0.14, 1.0),
              barColor: b.plays == 0
                  ? mutedInk.withValues(alpha: 0.18)
                  : WrappedPalettes.genreColor(b.topFamily).withValues(
                      alpha: selectedKey == null || selectedKey == b.key ? 1.0 : 0.45),
              borderColor: selectedKey == b.key ? ink : null,
              radius: 3,
              hPad: 2,
              labelSize: 10,
              bottomLabel: b.label.length > 3 ? b.label.substring(b.label.length - 2) : b.label,
              bottomLabelColor: selectedKey == b.key ? ink : mutedInk,
              onTap: onSelect == null || b.plays == 0 ? null : () => onSelect!(b),
            ),
        ],
      ),
    );
  }
}

class WrappedCircadianClock extends StatelessWidget {
  const WrappedCircadianClock({
    super.key,
    required this.circadian,
    required this.ink,
    required this.mutedInk,
    this.size = 176,
  });

  final WrappedCircadian circadian;
  final Color ink, mutedInk;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _CircadianClockPainter(
            hourlyMs: circadian.hourlyMs,
            peakHour: circadian.peakHour,
            familyByDaypart: {for (final w in circadian.windows) w.id: w.topFamily},
            ink: ink,
            mutedInk: mutedInk,
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('PEAK', style: WrappedType.kicker(mutedInk)),
                Text(formatWrappedHour(circadian.peakHour),
                    style: WrappedType.poster(size * 0.17, color: ink)),
              ],
            ),
          ),
        ),
      );
}

class _CircadianClockPainter extends CustomPainter {
  _CircadianClockPainter({
    required this.hourlyMs,
    required this.peakHour,
    required this.familyByDaypart,
    required this.ink,
    required this.mutedInk,
  });

  final List<int> hourlyMs;
  final int peakHour;
  final Map<String, String?> familyByDaypart;
  final Color ink, mutedInk;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.shortestSide / 2 - 14;
    final innerR = outerR * 0.48;
    final maxMs = hourlyMs.fold<int>(1, math.max);
    final ringPaint = Paint()
      ..color = mutedInk.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas
      ..drawCircle(center, innerR, ringPaint)
      ..drawCircle(center, outerR, ringPaint);

    for (var h = 0; h < 24; h++) {
      final ms = h < hourlyMs.length ? hourlyMs[h] : 0;
      final angle = -math.pi / 2 + (h / 24) * math.pi * 2;
      final daypart = switch (h) {
        >= 5 && <= 11 => 'morning',
        >= 12 && <= 16 => 'afternoon',
        >= 17 && <= 21 => 'evening',
        _ => 'late_night',
      };
      final color = WrappedPalettes.genreColor(familyByDaypart[daypart]);
      final barLen = innerR + (outerR - innerR) * (ms / maxMs).clamp(0.08, 1.0);
      canvas.drawLine(
        center + Offset.fromDirection(angle, innerR + 3),
        center + Offset.fromDirection(angle, barLen),
        Paint()
          ..color = h == peakHour ? ink : color.withValues(alpha: ms > 0 ? 0.9 : 0.2)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = h == peakHour ? 5.0 : 3.6,
      );
    }

    for (final (hour, text) in const [(0, '12A'), (6, '6A'), (12, '12P'), (18, '6P')]) {
      final angle = -math.pi / 2 + (hour / 24) * math.pi * 2;
      final tp = TextPainter(
        text: TextSpan(text: text, style: WrappedType.heading(9.5, color: mutedInk)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center + Offset.fromDirection(angle, outerR + 8) - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _CircadianClockPainter old) =>
      old.peakHour != peakHour || old.hourlyMs != hourlyMs;
}

class WrappedDecadeBars extends StatelessWidget {
  const WrappedDecadeBars({
    super.key,
    required this.decades,
    required this.accent,
    required this.ink,
    required this.mutedInk,
    this.height = 118,
    this.selectedIndex,
    this.onSelect,
  });

  final List<WrappedDecadeBucket> decades;
  final Color accent, ink, mutedInk;
  final double height;
  final int? selectedIndex;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    if (decades.isEmpty) return const SizedBox.shrink();
    final maxShare = decades.fold<double>(0.01, (m, d) => math.max(m, d.share));

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < decades.length; i++)
            wrappedBarItem(
              heightFactor: (decades[i].share / maxShare).clamp(0.14, 1.0),
              topLabel: '${(decades[i].share * 100).round()}%',
              topLabelColor: selectedIndex == i ? accent : ink,
              barColor: (selectedIndex != null ? selectedIndex == i : decades[i].share == maxShare)
                  ? accent
                  : ink.withValues(alpha: selectedIndex != null ? 0.32 : 0.35),
              bottomLabel: decades[i].label,
              bottomLabelColor: selectedIndex == i ? ink : mutedInk,
              labelSize: selectedIndex != null ? 11.5 : 11,
              onTap: onSelect == null
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      onSelect!(i);
                    },
            ),
        ],
      ),
    );
  }
}
