library;

import 'dart:convert';

import 'package:ariami_core/models/server_origin.dart';

import '../models/server_info.dart';

class QrPayloadResult {
  final ServerInfo? serverInfo;
  final String? error;

  const QrPayloadResult._({this.serverInfo, this.error});

  bool get isValid => serverInfo != null;

  factory QrPayloadResult.ok(ServerInfo serverInfo) =>
      QrPayloadResult._(serverInfo: serverInfo);

  factory QrPayloadResult.fail(String error) => QrPayloadResult._(error: error);
}

class QrPayloadParser {
  static const int maxPayloadLength = 4096;
  static const int _maxHostLength = 253;
  static const int _maxNameLength = 120;
  static const int _maxVersionLength = 40;
  static const int _maxTokenLength = 128;
  static const int _maxPublicOriginLength = 512;

  static const String _notAriamiMessage =
      'This isn\'t an Ariami pairing code. Scan the QR shown by your '
      'desktop server.';

  static final RegExp _hostPattern =
      RegExp(r'^[A-Za-z0-9]([A-Za-z0-9.\-]*[A-Za-z0-9])?$');
  static final RegExp _tokenPattern = RegExp(r'^[A-Za-z0-9]+$');

  static QrPayloadResult _fail() => QrPayloadResult.fail(_notAriamiMessage);

  static QrPayloadResult parse(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > maxPayloadLength) return _fail();

    final dynamic decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return _fail();
    }
    if (decoded is! Map) return _fail();
    final json = Map<String, dynamic>.from(decoded);

    final server = _validHost(json['server']);
    final port = json['port'];
    if (server == null || port is! int || port < 1 || port > 65535) {
      return _fail();
    }

    final lanServer = _optionalHost(json['lanServer']);
    final tailscaleServer = _optionalHost(json['tailscaleServer']);
    if ((json['lanServer'] != null && lanServer == null) ||
        (json['tailscaleServer'] != null && tailscaleServer == null)) {
      return _fail();
    }

    String? publicOrigin;
    final rawPublicOrigin = json['publicOrigin'];
    if (rawPublicOrigin != null) {
      if (rawPublicOrigin is! String ||
          rawPublicOrigin.length > _maxPublicOriginLength) {
        return _fail();
      }
      publicOrigin = normalizeSecurePublicOrigin(rawPublicOrigin);
      if (publicOrigin == null) return _fail();
    }

    final authRequired = json['authRequired'];
    final legacyMode = json['legacyMode'];
    if ((authRequired != null && authRequired is! bool) ||
        (legacyMode != null && legacyMode is! bool)) {
      return _fail();
    }

    String? registrationToken;
    final rawToken = json['registrationToken'];
    if (rawToken != null) {
      if (rawToken is! String ||
          rawToken.isEmpty ||
          rawToken.length > _maxTokenLength ||
          !_tokenPattern.hasMatch(rawToken)) {
        return _fail();
      }
      registrationToken = rawToken;
    }

    final name = _cappedString(json['name'], _maxNameLength);
    final version = _cappedString(json['version'], _maxVersionLength);
    final rawLimits = json['downloadLimits'];
    if (name == null ||
        version == null ||
        (rawLimits != null && rawLimits is! Map)) {
      return _fail();
    }

    try {
      return QrPayloadResult.ok(ServerInfo.fromJson(<String, dynamic>{
        'server': server,
        'lanServer': lanServer,
        'lanServerAlias': _optionalAlias(json['lanServerAlias']),
        'tailscaleServer': tailscaleServer,
        'tailscaleServerAlias': _optionalAlias(json['tailscaleServerAlias']),
        'publicOrigin': publicOrigin,
        'port': port,
        'name': name.isEmpty ? server : name,
        'version': version,
        'authRequired': authRequired ?? false,
        'legacyMode': legacyMode ?? true,
        'registrationToken': registrationToken,
        'downloadLimits': rawLimits == null
            ? null
            : Map<String, dynamic>.from(rawLimits as Map),
      }));
    } catch (_) {
      return _fail();
    }
  }

  static String? _optionalHost(dynamic value) =>
      value == null ? null : _validHost(value);

  static String? _optionalAlias(dynamic value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isNotEmpty && trimmed.length <= 40 ? trimmed : null;
  }

  static String? _validHost(dynamic value) {
    if (value is! String) return null;
    final host = value.trim();
    if (host.isEmpty || host.length > _maxHostLength) return null;
    if (host.contains(':')) {
      final uri = Uri.tryParse('http://[$host]:1/');
      return uri != null && uri.host.isNotEmpty ? host : null;
    }
    return _hostPattern.hasMatch(host) ? host : null;
  }

  static String? _cappedString(dynamic value, int maxLength) {
    if (value == null) return '';
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.length <= maxLength
        ? trimmed
        : trimmed.substring(0, maxLength);
  }
}
