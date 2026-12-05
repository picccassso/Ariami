import 'dart:async';

import 'package:ariami_core/utils/format.dart';

import '../../../utils/shared_preferences_cache.dart';

enum PlaytimeUnit { hours, minutes, minutesCompact }

class PlaytimeFormat {
  static const _hintSeenKey = 'stats_playtime_hint_seen';
  static const _unitKey = 'stats_playtime_unit';

  PlaytimeUnit unit = PlaytimeUnit.hours;
  bool hintPending = false;
  int lastTotalMs = 0;

  PlaytimeFormat.load() {
    final unitIndex = sharedPrefs.getInt(_unitKey) ?? 0;
    unit = PlaytimeUnit.values[unitIndex.clamp(0, PlaytimeUnit.values.length - 1)];
    hintPending = !(sharedPrefs.getBool(_hintSeenKey) ?? false);
  }

  String formatPlaytime(Duration duration) {
    lastTotalMs = duration.inMilliseconds;
    return formatDurationShort(duration);
  }

  String formatDurationShort(Duration duration) => switch (unit) {
        PlaytimeUnit.minutes => '${duration.inMinutes}m',
        PlaytimeUnit.minutesCompact => duration.inMinutes < 1000
            ? '${duration.inMinutes}m'
            : formatThousandsCompact(duration.inMinutes),
        PlaytimeUnit.hours => duration.inHours > 0
            ? '${duration.inHours}h'
            : '${duration.inMinutes}m',
      };

  bool advance() {
    var next = PlaytimeUnit.values[(unit.index + 1) % PlaytimeUnit.values.length];
    if (next == PlaytimeUnit.minutesCompact &&
        Duration(milliseconds: lastTotalMs).inMinutes < 1000) {
      next = PlaytimeUnit.hours;
    }
    unit = next;
    final firstTap = hintPending;
    hintPending = false;
    unawaited(sharedPrefs.setInt(_unitKey, unit.index));
    if (firstTap) unawaited(sharedPrefs.setBool(_hintSeenKey, true));
    return firstTap;
  }
}
