import 'package:flutter/foundation.dart';
import '../../utils/shared_preferences_cache.dart';

enum SearchMode { standard, spotify }

extension SearchModeDetails on SearchMode {
  String get label => switch (this) {
        SearchMode.standard => 'Standard',
        SearchMode.spotify => 'Spotify Mode',
      };

  String get description => switch (this) {
        SearchMode.standard =>
          'Manual — keyboard will not appear until the search bar is tapped',
        SearchMode.spotify =>
          'Automatic — keyboard opens immediately when entering search',
      };
}

class SearchSettingsService extends ChangeNotifier {
  static final SearchSettingsService _instance =
      SearchSettingsService._internal();
  factory SearchSettingsService() => _instance;
  SearchSettingsService._internal();

  static const preferenceKey = 'search_mode';
  static const recentSearchesLimitKey = 'recent_searches_limit';
  static const recentSearchesIsCustomKey = 'recent_searches_is_custom';
  static const recentSongsKey = 'recent_songs';

  static const int standardRecentSearchesLimit = 30;
  static const int minRecentSearchesLimit = 5;
  static const int maxRecentSearchesLimit = 500;

  bool _initialized = false;
  SearchMode _mode = SearchMode.spotify;
  bool _isCustomRecentLimit = false;
  int _customRecentLimit = standardRecentSearchesLimit;

  SearchMode get mode => _mode;
  bool get isSpotifyMode => _mode == SearchMode.spotify;
  bool get isCustomRecentLimit => _isCustomRecentLimit;
  int get customRecentLimit => _customRecentLimit;
  int get recentSearchesLimit =>
      _isCustomRecentLimit ? _customRecentLimit : standardRecentSearchesLimit;
  String get recentSearchesLimitLabel => _isCustomRecentLimit
      ? 'Custom ($_customRecentLimit)'
      : 'Standard ($standardRecentSearchesLimit)';

  void initialize() {
    if (_initialized) return;
    try {
      _mode = sharedPrefs.getString(preferenceKey) == 'standard'
          ? SearchMode.standard
          : SearchMode.spotify;
      _isCustomRecentLimit =
          sharedPrefs.getBool(recentSearchesIsCustomKey) ?? false;
      final savedLimit = sharedPrefs.getInt(recentSearchesLimitKey);
      _customRecentLimit = savedLimit != null
          ? savedLimit.clamp(minRecentSearchesLimit, maxRecentSearchesLimit)
          : standardRecentSearchesLimit;
      _initialized = true;
    } catch (_) {
      _mode = SearchMode.spotify;
      _isCustomRecentLimit = false;
      _customRecentLimit = standardRecentSearchesLimit;
    }
  }

  Future<void> setMode(SearchMode mode) async {
    initialize();
    if (_mode == mode) return;
    _mode = mode;
    notifyListeners();
    await sharedPrefs.setString(
      preferenceKey,
      mode == SearchMode.standard ? 'standard' : 'spotify',
    );
  }

  Future<void> setRecentSearchesLimit({
    required bool isCustom,
    int? customLimit,
  }) async {
    initialize();
    final clampedCustom = (customLimit ?? _customRecentLimit).clamp(
      minRecentSearchesLimit,
      maxRecentSearchesLimit,
    );
    final changed =
        _isCustomRecentLimit != isCustom || _customRecentLimit != clampedCustom;

    _isCustomRecentLimit = isCustom;
    _customRecentLimit = clampedCustom;

    try {
      await sharedPrefs.setBool(
        recentSearchesIsCustomKey,
        _isCustomRecentLimit,
      );
      await sharedPrefs.setInt(recentSearchesLimitKey, _customRecentLimit);

      final jsonList = sharedPrefs.getStringList(recentSongsKey);
      if (jsonList != null && jsonList.length > recentSearchesLimit) {
        await sharedPrefs.setStringList(
          recentSongsKey,
          jsonList.sublist(0, recentSearchesLimit),
        );
      }
    } catch (_) {}

    if (changed) notifyListeners();
  }

  @visibleForTesting
  void resetForTesting({
    SearchMode defaultMode = SearchMode.spotify,
    bool defaultIsCustom = false,
    int defaultCustomLimit = standardRecentSearchesLimit,
  }) {
    _initialized = false;
    _mode = defaultMode;
    _isCustomRecentLimit = defaultIsCustom;
    _customRecentLimit = defaultCustomLimit;
  }
}
