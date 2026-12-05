import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../utils/constants.dart';
import '../utils/shared_preferences_cache.dart';
import 'color_extraction_service.dart';
import 'playback_manager.dart';

enum ThemeSource {
  systemNeutral,
  lightNeutral,
  darkNeutral,
  preset,
  custom,
  dynamicCoverArt,
  staticCoverArt,
}

enum _LegacyThemeSource { preset, custom, dynamicCoverArt, staticCoverArt }

class ThemeService extends ChangeNotifier {
  static final ThemeService _instance = ThemeService._internal();
  factory ThemeService() => _instance;
  ThemeService._internal();

  static const _themeModeKey = 'theme_mode';
  static const _themeSourceKey = 'theme_source';
  static const _appearanceSourceKey = 'appearance_source';
  static const _presetColorKey = 'theme_preset_color';
  static const _customColorKey = 'theme_custom_color';
  static const _staticCoverArtColorKey = 'theme_static_cover_art_color';
  static const _staticSongIdKey = 'static_song_id';
  static const _staticSongTitleKey = 'static_song_title';
  static const _staticSongArtistKey = 'static_song_artist';
  static const _staticSongAlbumIdKey = 'static_song_album_id';
  static const _movingBackdropKey = 'moving_backdrop';
  static const _defaultWhite = Color(0xFFFFFFFF);
  static const _defaultDynamic = Color(0xFF6E7A86);

  final ColorExtractionService _colorService = ColorExtractionService();
  final PlaybackManager _playbackManager = PlaybackManager();

  ThemeSource _themeSource = ThemeSource.darkNeutral;
  Color _presetColor = _defaultWhite;
  Color _customColor = _defaultWhite;
  Color _staticCoverArtColor = _defaultWhite;
  Color _dynamicCoverArtColor = _defaultDynamic;
  List<Color>? _dynamicCoverArtAmbient;

  String? _staticSongId;
  String? _staticSongTitle;
  String? _staticSongArtist;
  String? _staticSongAlbumId;
  bool _movingBackdrop = false;

  ThemeMode get themeMode => switch (_themeSource) {
        ThemeSource.systemNeutral => ThemeMode.system,
        ThemeSource.lightNeutral => ThemeMode.light,
        _ => ThemeMode.dark,
      };

  ThemeSource get themeSource => _themeSource;
  Color get presetColor => _presetColor;
  Color get customColor => _customColor;
  Color get staticCoverArtColor => _staticCoverArtColor;
  String? get staticSongId => _staticSongId;
  String? get staticSongTitle => _staticSongTitle;
  String? get staticSongArtist => _staticSongArtist;
  String? get staticSongAlbumId => _staticSongAlbumId;
  bool get movingBackdrop => _movingBackdrop;

  bool get _isNeutralSource => switch (_themeSource) {
        ThemeSource.systemNeutral ||
        ThemeSource.lightNeutral ||
        ThemeSource.darkNeutral =>
          true,
        _ => false,
      };

  Color get currentSeedColor => switch (_themeSource) {
        ThemeSource.systemNeutral ||
        ThemeSource.lightNeutral ||
        ThemeSource.darkNeutral =>
          Colors.white,
        ThemeSource.preset => _presetColor,
        ThemeSource.custom => _customColor,
        ThemeSource.staticCoverArt => _staticCoverArtColor,
        ThemeSource.dynamicCoverArt => _dynamicCoverArtColor,
      };

  List<Color>? get currentAmbientColors =>
      _themeSource == ThemeSource.dynamicCoverArt
          ? _dynamicCoverArtAmbient
          : null;

  ThemeData get lightTheme => _isNeutralSource
      ? AppTheme.buildNeutralTheme(brightness: Brightness.light)
      : AppTheme.buildColorSourceTheme(
          seedColor: currentSeedColor,
          ambient: currentAmbientColors,
        );

  ThemeData get darkTheme => _isNeutralSource
      ? AppTheme.buildNeutralTheme(brightness: Brightness.dark)
      : AppTheme.buildColorSourceTheme(
          seedColor: currentSeedColor,
          ambient: currentAmbientColors,
        );

  void init() {
    _loadSettings();
    _colorService.addListener(_onColorsChanged);
    _playbackManager.addListener(_onPlaybackChanged);
    if (_playbackManager.currentSong != null) {
      _colorService.extractColorsForSong(_playbackManager.currentSong);
      _syncDynamicColor();
    }
  }

  void _onPlaybackChanged() {
    if (_playbackManager.currentSong != null) {
      _colorService.extractColorsForSong(_playbackManager.currentSong);
    }
  }

  void _loadSettings() {
    if (sharedPrefs.getInt(_presetColorKey) case final v?) {
      _presetColor = Color(v);
    }
    if (sharedPrefs.getInt(_customColorKey) case final v?) {
      _customColor = Color(v);
    }
    if (sharedPrefs.getInt(_staticCoverArtColorKey) case final v?) {
      _staticCoverArtColor = Color(v);
    }
    _staticSongId = sharedPrefs.getString(_staticSongIdKey);
    _staticSongTitle = sharedPrefs.getString(_staticSongTitleKey);
    _staticSongArtist = sharedPrefs.getString(_staticSongArtistKey);
    _staticSongAlbumId = sharedPrefs.getString(_staticSongAlbumIdKey);
    _movingBackdrop = sharedPrefs.getBool(_movingBackdropKey) ?? false;

    final savedSource = _readEnum(_appearanceSourceKey, ThemeSource.values);
    if (savedSource != null) {
      _themeSource = savedSource;
      return;
    }
    _themeSource = _migrateLegacySelection();
    unawaited(sharedPrefs.setInt(_appearanceSourceKey, _themeSource.index));
  }

  ThemeSource _migrateLegacySelection() {
    final legacySource = _readEnum(_themeSourceKey, _LegacyThemeSource.values);
    if (legacySource == null) return ThemeSource.darkNeutral;
    if (legacySource == _LegacyThemeSource.preset &&
        _presetColor.toARGB32() == Colors.white.toARGB32()) {
      return switch (_readEnum(_themeModeKey, ThemeMode.values) ?? ThemeMode.dark) {
        ThemeMode.system => ThemeSource.systemNeutral,
        ThemeMode.light => ThemeSource.lightNeutral,
        ThemeMode.dark => ThemeSource.darkNeutral,
      };
    }
    return switch (legacySource) {
      _LegacyThemeSource.preset => ThemeSource.preset,
      _LegacyThemeSource.custom => ThemeSource.custom,
      _LegacyThemeSource.dynamicCoverArt => ThemeSource.dynamicCoverArt,
      _LegacyThemeSource.staticCoverArt => ThemeSource.staticCoverArt,
    };
  }

  T? _readEnum<T>(String key, List<T> values) {
    final index = sharedPrefs.getInt(key);
    return (index != null && index >= 0 && index < values.length)
        ? values[index]
        : null;
  }

  void _onColorsChanged() {
    if (_themeSource == ThemeSource.dynamicCoverArt) _syncDynamicColor();
  }

  void _syncDynamicColor() {
    final song = _playbackManager.currentSong;
    if (song == null) return;
    final expectedCacheId = song.albumId ?? 'song_${song.id}';
    if (_colorService.currentCacheId != expectedCacheId) return;

    final colors = _colorService.currentColors;
    final color = colors.themeSeed;
    if (color == null) return;
    final ambient = colors.ambientColors;
    if (_dynamicCoverArtColor == color &&
        listEquals(_dynamicCoverArtAmbient, ambient)) {
      return;
    }
    _dynamicCoverArtColor = color;
    _dynamicCoverArtAmbient = ambient;
    if (_themeSource == ThemeSource.dynamicCoverArt) notifyListeners();
  }

  Future<void> setThemeSource(ThemeSource source) async {
    if (_themeSource == source) return;
    _themeSource = source;
    await sharedPrefs.setInt(_appearanceSourceKey, source.index);
    if (source == ThemeSource.dynamicCoverArt) {
      _syncDynamicColor();
      unawaited(_colorService.extractColorsForSong(_playbackManager.currentSong));
    }
    notifyListeners();
  }

  void resetToDefaults() {
    _presetColor = _defaultWhite;
    _customColor = _defaultWhite;
    _staticCoverArtColor = _defaultWhite;
    _dynamicCoverArtColor = _defaultDynamic;
    _dynamicCoverArtAmbient = null;
    _staticSongId = null;
    _staticSongTitle = null;
    _staticSongArtist = null;
    _staticSongAlbumId = null;
    _movingBackdrop = false;
    _themeSource = ThemeSource.darkNeutral;
  }

  Future<void> setMovingBackdrop(bool enabled) async {
    if (_movingBackdrop == enabled) return;
    _movingBackdrop = enabled;
    await sharedPrefs.setBool(_movingBackdropKey, enabled);
    notifyListeners();
  }

  Future<void> setPresetColor(Color color) async {
    if (_presetColor == color) return;
    _presetColor = color;
    await sharedPrefs.setInt(_presetColorKey, color.toARGB32());
    if (_themeSource == ThemeSource.preset) notifyListeners();
  }

  Future<void> setCustomColor(Color color) async {
    if (_customColor == color) return;
    _customColor = color;
    await sharedPrefs.setInt(_customColorKey, color.toARGB32());
    if (_themeSource == ThemeSource.custom) notifyListeners();
  }

  Future<void> setStaticSong(
    String id,
    String title,
    String artist,
    String? albumId,
    Color color,
  ) async {
    _staticSongId = id;
    _staticSongTitle = title;
    _staticSongArtist = artist;
    _staticSongAlbumId = albumId;
    _staticCoverArtColor = color;
    await Future.wait([
      sharedPrefs.setString(_staticSongIdKey, id),
      sharedPrefs.setString(_staticSongTitleKey, title),
      sharedPrefs.setString(_staticSongArtistKey, artist),
      if (albumId != null)
        sharedPrefs.setString(_staticSongAlbumIdKey, albumId)
      else
        sharedPrefs.remove(_staticSongAlbumIdKey),
      sharedPrefs.setInt(_staticCoverArtColorKey, color.toARGB32()),
    ]);
    if (_themeSource == ThemeSource.staticCoverArt) notifyListeners();
  }

  @override
  void dispose() {
    _colorService.removeListener(_onColorsChanged);
    _playbackManager.removeListener(_onPlaybackChanged);
    super.dispose();
  }
}
