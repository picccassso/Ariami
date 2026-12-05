import 'bool_preference_service.dart';

class StackPlayNextService extends BoolPreferenceService {
  static const preferenceKey = 'stack_play_next';
  static final StackPlayNextService _instance =
      StackPlayNextService._internal();
  factory StackPlayNextService() => _instance;
  StackPlayNextService._internal() : super(preferenceKey);
}
