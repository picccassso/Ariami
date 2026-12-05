import 'bool_preference_service.dart';

class PlayButtonsFollowPlaybackService extends BoolPreferenceService {
  static const preferenceKey = 'play_buttons_follow_playback';
  static final PlayButtonsFollowPlaybackService _instance =
      PlayButtonsFollowPlaybackService._internal();
  factory PlayButtonsFollowPlaybackService() => _instance;
  PlayButtonsFollowPlaybackService._internal() : super(preferenceKey);
}
