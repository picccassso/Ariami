import 'dart:async';
import 'dart:math' as math;

import 'package:ariami_core/utils/kick_detector.dart';
import 'package:just_audio/just_audio.dart';

class AudioLevelMeter {
  AudioLevelMeter._();
  static final instance = AudioLevelMeter._();

  final _detector = KickDetector();
  int _holders = 0;
  bool _reading = false;
  double _kick = 0;

  void acquire() {
    if (_holders++ == 0) unawaited(_setEnabled(true));
  }

  void release() {
    if (--_holders > 0) return;
    _holders = 0;
    _kick = 0;
    unawaited(_setEnabled(false));
  }

  double sample() {
    if (_holders > 0 && !_reading) {
      _reading = true;
      unawaited(_read());
    }
    final kick = _kick;
    _kick = 0;
    return kick;
  }

  Future<void> _read() async {
    try {
      final levels = await NativeLevelMeter.levels();
      if (levels == null || _holders == 0) return;
      for (final level in levels.values) {
        _kick = math.max(_kick, _detector.update(level, levels.blockSeconds));
      }
    } catch (_) {
    } finally {
      _reading = false;
    }
  }

  Future<void> _setEnabled(bool enabled) async {
    try {
      await NativeLevelMeter.setEnabled(enabled);
    } catch (_) {}
  }
}
