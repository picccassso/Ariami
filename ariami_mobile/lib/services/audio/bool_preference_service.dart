import 'package:flutter/foundation.dart';

import '../../utils/shared_preferences_cache.dart';

abstract class BoolPreferenceService extends ChangeNotifier {
  final String _key;
  final bool _defaultValue;

  bool _initialized = false;
  bool _isEnabled;

  BoolPreferenceService(this._key, {bool defaultValue = false})
      : _defaultValue = defaultValue,
        _isEnabled = defaultValue;

  bool get isEnabled => _isEnabled;

  void initialize() {
    if (_initialized) return;
    _isEnabled = sharedPrefs.getBool(_key) ?? _defaultValue;
    _initialized = true;
  }

  Future<void> setEnabled(bool enabled) async {
    initialize();
    if (_isEnabled == enabled) return;
    _isEnabled = enabled;
    notifyListeners();
    await sharedPrefs.setBool(_key, enabled);
  }

  @visibleForTesting
  void resetForTesting() {
    _initialized = false;
    _isEnabled = _defaultValue;
  }
}
