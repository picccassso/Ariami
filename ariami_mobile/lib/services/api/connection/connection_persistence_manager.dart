import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../models/server_info.dart';

class ConnectionPersistenceManager {
  static const _serverInfoKey = 'server_info';
  static const _sessionIdKey = 'session_id';
  static const _sessionTokenKey = 'session_token';
  static const _userIdKey = 'user_id';
  static const _usernameKey = 'username';
  static const _deviceIdKey = 'device_id';

  final SharedPreferences? _prefs;
  final FlutterSecureStorage? _secureStorage;

  ConnectionPersistenceManager({
    SharedPreferences? prefs,
    FlutterSecureStorage? secureStorage,
  })  : _prefs = prefs,
        _secureStorage = secureStorage;

  Future<SharedPreferences> _getPrefs() async =>
      _prefs ?? SharedPreferences.getInstance();

  FlutterSecureStorage get _storage =>
      _secureStorage ?? const FlutterSecureStorage();

  Future<void> saveConnectionInfo(
    ServerInfo serverInfo,
    String sessionId,
  ) async {
    final prefs = await _getPrefs();
    // Never write single-use QR registrationToken to plaintext preferences.
    final json = serverInfo.toJson()..remove('registrationToken');
    await prefs.setString(_serverInfoKey, jsonEncode(json));
    await prefs.setString(_sessionIdKey, sessionId);
  }

  Future<ServerInfo?> loadServerInfo() async {
    final serverJson = (await _getPrefs()).getString(_serverInfoKey);
    if (serverJson == null) return null;
    try {
      return ServerInfo.fromJson(
        Map<String, dynamic>.from(jsonDecode(serverJson) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<String?> loadSessionId() async =>
      (await _getPrefs()).getString(_sessionIdKey);

  Future<void> clearConnectionInfo() async {
    final prefs = await _getPrefs();
    await prefs.remove(_serverInfoKey);
    await prefs.remove(_sessionIdKey);
  }

  Future<void> saveAuthInfo({
    required String sessionToken,
    required String userId,
    required String username,
  }) async {
    await _storage.write(key: _sessionTokenKey, value: sessionToken);
    await _storage.write(key: _userIdKey, value: userId);
    await _storage.write(key: _usernameKey, value: username);
  }

  Future<Map<String, String?>> loadAuthInfo() async => {
        'sessionToken': await _storage.read(key: _sessionTokenKey),
        'userId': await _storage.read(key: _userIdKey),
        'username': await _storage.read(key: _usernameKey),
      };

  Future<void> clearAuthInfo() async {
    await _storage.delete(key: _sessionTokenKey);
    await _storage.delete(key: _userIdKey);
    await _storage.delete(key: _usernameKey);
  }

  Future<void> saveSessionToken(String token) =>
      _storage.write(key: _sessionTokenKey, value: token);

  Future<String?> loadSessionToken() => _storage.read(key: _sessionTokenKey);

  Future<void> saveDeviceId(String deviceId) async =>
      (await _getPrefs()).setString(_deviceIdKey, deviceId);

  Future<String?> loadDeviceId() async =>
      (await _getPrefs()).getString(_deviceIdKey);

  Future<void> clearDeviceId() async =>
      (await _getPrefs()).remove(_deviceIdKey);
}
