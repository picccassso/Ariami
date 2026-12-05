import 'bool_preference_service.dart';

const Duration speculativeGaplessHeadroom = Duration(seconds: 20);

bool hasSpeculativeGaplessHeadroom({
  required Duration position,
  required Duration bufferedPosition,
  Duration? duration,
  Duration requiredHeadroom = speculativeGaplessHeadroom,
}) =>
    (duration != null &&
        duration > Duration.zero &&
        bufferedPosition >= duration) ||
    bufferedPosition - position >= requiredHeadroom;

class GaplessPlaybackService extends BoolPreferenceService {
  static const preferenceKey = 'gapless_playback_enabled';
  static final GaplessPlaybackService _instance =
      GaplessPlaybackService._internal();
  factory GaplessPlaybackService() => _instance;
  GaplessPlaybackService._internal() : super(preferenceKey, defaultValue: true);
}
