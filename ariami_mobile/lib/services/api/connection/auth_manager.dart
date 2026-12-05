import 'dart:async';

import 'connection_persistence_manager.dart';

class AuthManager {
  final ConnectionPersistenceManager _persistence;
  final void Function()? _onSessionExpired;

  String? _sessionToken;
  String? _userId;
  String? _username;
  final _sessionExpiredController = StreamController<void>.broadcast();

  AuthManager({
    required ConnectionPersistenceManager persistence,
    void Function()? onSessionExpired,
  })  : _persistence = persistence,
        _onSessionExpired = onSessionExpired;

  Stream<void> get sessionExpiredStream => _sessionExpiredController.stream;
  String? get sessionToken => _sessionToken;
  String? get userId => _userId;
  String? get username => _username;
  bool get isAuthenticated => _sessionToken != null;

  Map<String, String>? get authHeaders =>
      (_sessionToken == null || _sessionToken!.isEmpty)
          ? null
          : {'Authorization': 'Bearer $_sessionToken'};

  Future<void> loadAuthInfo() async {
    final authData = await _persistence.loadAuthInfo();
    _sessionToken = authData['sessionToken'];
    _userId = authData['userId'];
    _username = authData['username'];
  }

  Future<void> setAuthInfo({
    required String sessionToken,
    required String userId,
    required String username,
  }) async {
    _sessionToken = sessionToken;
    _userId = userId;
    _username = username;
    await _persistence.saveAuthInfo(
      sessionToken: sessionToken,
      userId: userId,
      username: username,
    );
  }

  Future<void> clearAuthInfo() async {
    _sessionToken = null;
    _userId = null;
    _username = null;
    await _persistence.clearAuthInfo();
  }

  Future<void> updateSessionToken(String token) async {
    _sessionToken = token;
    await _persistence.saveSessionToken(token);
  }

  Future<void> handleSessionExpired() async {
    await clearAuthInfo();
    _sessionExpiredController.add(null);
    _onSessionExpired?.call();
  }

  void dispose() => _sessionExpiredController.close();
}
