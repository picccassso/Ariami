import 'bool_preference_service.dart';

class KeepQueueOnTapService extends BoolPreferenceService {
  static const preferenceKey = 'keep_queue_on_tap';
  static final KeepQueueOnTapService _instance =
      KeepQueueOnTapService._internal();
  factory KeepQueueOnTapService() => _instance;
  KeepQueueOnTapService._internal() : super(preferenceKey);
}
