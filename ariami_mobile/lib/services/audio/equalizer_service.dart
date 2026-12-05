import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ariami_core/models/equalizer_presets.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

export 'package:ariami_core/models/equalizer_presets.dart' show EqParameters;

class EqualizerService extends ChangeNotifier {
  static final EqualizerService _instance = EqualizerService._internal();
  factory EqualizerService() => _instance;
  EqualizerService._internal();

  static const String customPresetName = 'Custom';
  static const String _enabledKey = 'eq_enabled';
  static const String _selectedPresetKey = 'eq_selected_preset';
  static const String _customGainsKey = 'eq_custom_gains';
  static const String _userPresetsKey = 'eq_user_presets';
  static const String _flatPresetName = 'Flat';
  static const Duration _persistDebounce = Duration(milliseconds: 400);

  final AndroidEqualizer androidEqualizer = AndroidEqualizer();
  final DarwinEqualizer darwinEqualizer = DarwinEqualizer(
    frequencies: equalizerCanonicalFrequencies,
  );

  AndroidEqualizerParameters? _androidParameters;
  EqParameters? _parameters;
  Future<void>? _initializeFuture;
  bool _initialized = false;
  bool _isEnabled = false;
  String _selectedPresetName = _flatPresetName;
  List<EqualizerPoint> _customCurve = canonicalEqualizerCurve(
    equalizerBuiltInPresetGains[_flatPresetName]!,
  );
  List<UserEqualizerPreset> _userPresets = [];
  List<double> _currentBandGains = [];
  Timer? _persistTimer;

  static bool _checkPlatform(bool Function() check) {
    if (kIsWeb) return false;
    try {
      return check();
    } catch (_) {
      return false;
    }
  }

  static bool get isAndroidPlatform => _checkPlatform(() => Platform.isAndroid);
  static bool get isDarwinPlatform =>
      _checkPlatform(() => Platform.isIOS || Platform.isMacOS);

  bool get isSupported => isAndroidPlatform || isDarwinPlatform;
  bool get isEnabled => _isEnabled;
  String get selectedPresetName => _selectedPresetName;
  List<String> get builtInPresetNames =>
      equalizerBuiltInPresetGains.keys.toList(growable: false);
  List<String> get userPresetNames =>
      [for (final p in _userPresets) p.name];
  EqParameters? get parameters => _parameters;
  List<double> get currentBandGains => List.unmodifiable(_currentBandGains);

  Future<void> initialize() {
    if (_initialized) return Future.value();
    return _initializeFuture ??= _initialize();
  }

  Future<void> setEnabled(bool enabled) async {
    if (_isEnabled == enabled) return;
    _isEnabled = enabled;
    await _savePref((p) => p.setBool(_enabledKey, _isEnabled), 'enabled state');
    await _applyEnabled();
    notifyListeners();
  }

  Future<void> applyPreset(String name) async {
    final curve = _curveForPreset(name);
    if (curve == null) {
      throw ArgumentError.value(name, 'name', 'Unknown equalizer preset');
    }
    _selectedPresetName = name;
    await _applyCurveToDevice(curve);
    await _saveSelectedPreset();
    notifyListeners();
  }

  Future<void> resetToFlat() => applyPreset(_flatPresetName);

  Future<void> setBandGain(int bandIndex, double gainDb) async {
    final params = _parameters;
    if (params == null) return;
    RangeError.checkValidIndex(bandIndex, params.bandFrequencies, 'bandIndex');

    final clampedGain = _clampGain(gainDb, params);
    await _setDeviceBandGain(bandIndex, clampedGain);

    if (_currentBandGains.length != params.bandCount) {
      _currentBandGains = List<double>.filled(params.bandCount, 0);
    }
    _currentBandGains[bandIndex] = clampedGain;
    _selectedPresetName = customPresetName;
    _customCurve = _currentDeviceCurve(params);

    _persistTimer?.cancel();
    _persistTimer = Timer(_persistDebounce, () {
      _saveSelectedPreset();
      _saveCustomCurve();
    });
    notifyListeners();
  }

  Future<void> saveCurrentAsPreset(String name) async {
    final normalized = name.trim();
    if (normalized.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Preset name cannot be empty');
    }
    if (isReservedPresetName(normalized)) {
      throw ArgumentError.value(name, 'name', 'Preset name is reserved');
    }
    final params = _parameters;
    if (params == null) return;

    final preset = UserEqualizerPreset(normalized, _currentDeviceCurve(params));
    final idx = _userPresets.indexWhere((p) => p.name == normalized);
    _userPresets = [
      if (idx == -1) ...[..._userPresets, preset] else ...[
        ..._userPresets.take(idx),
        preset,
        ..._userPresets.skip(idx + 1),
      ],
    ];
    _selectedPresetName = normalized;
    await _saveUserPresets();
    await _saveSelectedPreset();
    notifyListeners();
  }

  bool isReservedPresetName(String name) {
    final lower = name.trim().toLowerCase();
    return lower == customPresetName.toLowerCase() ||
        equalizerBuiltInPresetGains.keys.any((k) => k.toLowerCase() == lower);
  }

  Future<void> deleteUserPreset(String name) async {
    final idx = _userPresets.indexWhere((p) => p.name == name);
    if (idx == -1) return;

    _userPresets = [
      ..._userPresets.take(idx),
      ..._userPresets.skip(idx + 1),
    ];
    if (_selectedPresetName == name) {
      _selectedPresetName = customPresetName;
      if (_parameters case final params?) {
        _customCurve = _currentDeviceCurve(params);
        await _saveCustomCurve();
      }
      await _saveSelectedPreset();
    }
    await _saveUserPresets();
    notifyListeners();
  }

  Future<void> _initialize() async {
    await _loadPrefs();
    if (isSupported) {
      try {
        await _applyEnabled();
      } catch (e) {
        debugPrint('[EqualizerService] Error applying enabled state: $e');
      }
      if (isDarwinPlatform) {
        final p = darwinEqualizer.parameters;
        await _bindPlatformParameters(
          minDecibels: p.minDecibels,
          maxDecibels: p.maxDecibels,
          frequencies: [for (final b in p.bands) b.centerFrequency],
          gains: [for (final b in p.bands) b.gain],
        );
      } else {
        androidEqualizer.parameters.then((p) async {
          _androidParameters = p;
          await _bindPlatformParameters(
            minDecibels: p.minDecibels,
            maxDecibels: p.maxDecibels,
            frequencies: [for (final b in p.bands) b.centerFrequency],
            gains: [for (final b in p.bands) b.gain],
          );
          notifyListeners();
        }).catchError((Object e) {
          debugPrint('[EqualizerService] Error loading parameters: $e');
        });
      }
    }
    _initialized = true;
    notifyListeners();
  }

  Future<void> _bindPlatformParameters({
    required double minDecibels,
    required double maxDecibels,
    required List<double> frequencies,
    required List<double> gains,
  }) async {
    _parameters = EqParameters(
      minDecibels: minDecibels,
      maxDecibels: maxDecibels,
      bandFrequencies: List.unmodifiable(frequencies),
    );
    _currentBandGains = gains;
    await _applyCurveToDevice(_activeCurve);
  }

  Future<void> _loadPrefs() async {
    final flatCurve =
        canonicalEqualizerCurve(equalizerBuiltInPresetGains[_flatPresetName]!);
    try {
      final prefs = await SharedPreferences.getInstance();
      _isEnabled = prefs.getBool(_enabledKey) ?? false;
      _selectedPresetName =
          prefs.getString(_selectedPresetKey) ?? _flatPresetName;
      _customCurve =
          decodeEqualizerCurve(prefs.getString(_customGainsKey)) ?? flatCurve;
      _userPresets =
          decodeUserEqualizerPresets(prefs.getString(_userPresetsKey)) ?? [];
      if (_curveForPreset(_selectedPresetName) == null) {
        _selectedPresetName = customPresetName;
      }
    } catch (e) {
      debugPrint('[EqualizerService] Error loading settings: $e');
      _isEnabled = false;
      _selectedPresetName = _flatPresetName;
      _customCurve = flatCurve;
      _userPresets = [];
    }
  }

  Future<void> _savePref(
    Future<void> Function(SharedPreferences prefs) write,
    String label,
  ) async {
    try {
      await write(await SharedPreferences.getInstance());
    } catch (e) {
      debugPrint('[EqualizerService] Error saving $label: $e');
    }
  }

  Future<void> _saveSelectedPreset() => _savePref(
        (p) => p.setString(_selectedPresetKey, _selectedPresetName),
        'selected preset',
      );

  Future<void> _saveCustomCurve() => _savePref(
        (p) => p.setString(
          _customGainsKey,
          jsonEncode(encodeEqualizerCurve(_customCurve)),
        ),
        'custom gains',
      );

  Future<void> _saveUserPresets() => _savePref(
        (p) => p.setString(
          _userPresetsKey,
          jsonEncode([for (final preset in _userPresets) preset.toJson()]),
        ),
        'user presets',
      );

  Future<void> _applyEnabled() async {
    if (isAndroidPlatform) {
      await androidEqualizer.setEnabled(_isEnabled);
    } else if (isDarwinPlatform) {
      await darwinEqualizer.setEnabled(_isEnabled);
    }
  }

  Future<void> _setDeviceBandGain(int bandIndex, double gainDb) async {
    if (isAndroidPlatform) {
      await _androidParameters?.bands[bandIndex].setGain(gainDb);
    } else if (isDarwinPlatform) {
      await darwinEqualizer.parameters.bands[bandIndex].setGain(gainDb);
    }
  }

  Future<void> _applyCurveToDevice(List<EqualizerPoint> curve) async {
    final params = _parameters;
    if (params == null) return;
    final gains = <double>[];
    for (var i = 0; i < params.bandCount; i++) {
      final gain = _clampGain(
        interpolateEqualizerGain(curve, params.bandFrequencies[i]),
        params,
      );
      await _setDeviceBandGain(i, gain);
      gains.add(gain);
    }
    _currentBandGains = gains;
  }

  List<EqualizerPoint> get _activeCurve =>
      _curveForPreset(_selectedPresetName) ?? _customCurve;

  List<EqualizerPoint>? _curveForPreset(String name) {
    if (name == customPresetName) return _customCurve;
    if (equalizerBuiltInPresetGains[name] case final gains?) {
      return canonicalEqualizerCurve(gains);
    }
    for (final preset in _userPresets) {
      if (preset.name == name) return preset.curve;
    }
    return null;
  }

  double _clampGain(double gain, EqParameters params) =>
      gain.clamp(params.minDecibels, params.maxDecibels).toDouble();

  List<EqualizerPoint> _currentDeviceCurve(EqParameters params) => [
        for (var i = 0; i < params.bandCount; i++)
          EqualizerPoint(
            params.bandFrequencies[i],
            i < _currentBandGains.length ? _currentBandGains[i] : 0,
          ),
      ];
}
