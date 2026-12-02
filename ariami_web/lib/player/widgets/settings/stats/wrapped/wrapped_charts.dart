import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';

import 'wrapped_palettes.dart';

/// Stacked horizontal DNA bar of top Genre Families.
class WrappedGenreDnaBar extends StatelessWidget {
  const WrappedGenreDnaBar({
    super.key,
    required this.families,
    this.height = 18,
  });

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
                child: Tooltip(
                  message:
                      '${top[i].name} · ${(top[i].share * 100).round()}%',
                  child: Container(
                    color: WrappedPalettes.genreColor(top[i].name),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 12-month (or multi-year) Musical Seasons genre-colored bar ribbon.
class WrappedSeasonsRibbon extends StatelessWidget {
  const WrappedSeasonsRibbon({
    super.key,
    required this.buckets,
    required this.ink,
    required this.mutedInk,
    this.height = 148,
    this.selectedKey,
    this.onSelect,
  });

  final List<WrappedSeasonBucket> buckets;
  final Color ink;
  final Color mutedInk;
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
          for (final bucket in buckets)
            Expanded(
              child: GestureDetector(
                onTap: onSelect == null || bucket.plays == 0
                    ? null
                    : () => onSelect!(bucket),
                child: MouseRegion(
                  cursor: onSelect != null && bucket.plays > 0
                      ? SystemMouseCursors.click
                      : MouseCursor.defer,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2.5),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: bucket.listenedMs <= 0
                                  ? 0.05
                                  : (bucket.listenedMs / maxMs).clamp(0.12, 1.0),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                decoration: BoxDecoration(
                                  color: bucket.plays == 0
                                      ? mutedInk.withValues(alpha: 0.18)
                                      : WrappedPalettes.genreColor(
                                          bucket.topFamily,
                                        ).withValues(
                                          alpha: selectedKey == null ||
                                                  selectedKey == bucket.key
                                              ? 1.0
                                              : 0.45,
                                        ),
                                  borderRadius: BorderRadius.circular(3),
                                  border: selectedKey == bucket.key
                                      ? Border.all(color: ink, width: 1.5)
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          bucket.label,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: WrappedType.heading(
                            11,
                            color: selectedKey == bucket.key ? ink : mutedInk,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 24-hour radial Circadian Clock colored by time-of-day dominant genre.
class WrappedCircadianClock extends StatelessWidget {
  const WrappedCircadianClock({
    super.key,
    required this.circadian,
    required this.ink,
    required this.mutedInk,
    this.size = 190,
  });

  final WrappedCircadian circadian;
  final Color ink;
  final Color mutedInk;
  final double size;

  @override
  Widget build(BuildContext context) {
    final familyByDaypart = {
      for (final w in circadian.windows) w.id: w.topFamily,
    };
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _CircadianClockPainter(
          hourlyMs: circadian.hourlyMs,
          peakHour: circadian.peakHour,
          familyByDaypart: familyByDaypart,
          ink: ink,
          mutedInk: mutedInk,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('PEAK', style: WrappedType.kicker(mutedInk)),
              Text(
                formatWrappedHour(circadian.peakHour),
                style: WrappedType.poster(size * 0.17, color: ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
  final Color ink;
  final Color mutedInk;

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
    canvas.drawCircle(center, innerR, ringPaint);
    canvas.drawCircle(center, outerR, ringPaint);

    for (var h = 0; h < 24; h++) {
      final ms = h < hourlyMs.length ? hourlyMs[h] : 0;
      final frac = (ms / maxMs).clamp(0.08, 1.0);
      final angle = -math.pi / 2 + (h / 24) * math.pi * 2;
      final daypart = switch (h) {
        >= 5 && <= 11 => 'morning',
        >= 12 && <= 16 => 'afternoon',
        >= 17 && <= 21 => 'evening',
        _ => 'late_night',
      };
      final color = WrappedPalettes.genreColor(familyByDaypart[daypart]);
      final barLen = innerR + (outerR - innerR) * frac;
      final paint = Paint()
        ..color = h == peakHour ? ink : color.withValues(alpha: ms > 0 ? 0.9 : 0.2)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = h == peakHour ? 5.5 : 4.0;
      final p1 = Offset(
        center.dx + math.cos(angle) * (innerR + 3),
        center.dy + math.sin(angle) * (innerR + 3),
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * barLen,
        center.dy + math.sin(angle) * barLen,
      );
      canvas.drawLine(p1, p2, paint);
    }

    // Cardinal hour ticks
    const labels = [(0, '12A'), (6, '6A'), (12, '12P'), (18, '6P')];
    for (final (hour, text) in labels) {
      final angle = -math.pi / 2 + (hour / 24) * math.pi * 2;
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: WrappedType.heading(10, color: mutedInk),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pos = Offset(
        center.dx + math.cos(angle) * (outerR + 8) - tp.width / 2,
        center.dy + math.sin(angle) * (outerR + 8) - tp.height / 2,
      );
      tp.paint(canvas, pos);
    }
  }

  @override
  bool shouldRepaint(covariant _CircadianClockPainter old) =>
      old.peakHour != peakHour || old.hourlyMs != hourlyMs;
}

/// Release-Decade Time Machine histogram.
class WrappedDecadeBars extends StatelessWidget {
  const WrappedDecadeBars({
    super.key,
    required this.decades,
    required this.accent,
    required this.ink,
    required this.mutedInk,
    this.height = 128,
  });

  final List<WrappedDecadeBucket> decades;
  final Color accent;
  final Color ink;
  final Color mutedInk;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (decades.isEmpty) return const SizedBox.shrink();
    final maxShare = decades.fold<double>(0.01, (m, d) => math.max(m, d.share));

    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final d in decades)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      '${(d.share * 100).round()}%',
                      style: WrappedType.heading(11, color: ink),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: FractionallySizedBox(
                          heightFactor: (d.share / maxShare).clamp(0.14, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: d.share == maxShare
                                  ? accent
                                  : ink.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      d.label,
                      style: WrappedType.heading(12, color: mutedInk),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
