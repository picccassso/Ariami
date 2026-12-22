library;

import 'package:ariami_core/models/server_origin.dart';
import 'package:ariami_core/services/update/server_update_checker.dart';

class ServerInfo {
  final String server;
  final String? lanServer;
  final String? lanServerAlias;
  final String? tailscaleServer;
  final String? tailscaleServerAlias;
  final int port;
  final String? publicOrigin;
  final String name;
  final String version;
  final bool isContainerized;
  final ServerUpdateInfo? serverUpdate;
  final bool authRequired;
  final bool legacyMode;
  final String? registrationToken;
  final DownloadLimits downloadLimits;

  ServerInfo({
    required this.server,
    this.lanServer,
    this.lanServerAlias,
    this.tailscaleServer,
    this.tailscaleServerAlias,
    required this.port,
    String? publicOrigin,
    required this.name,
    required this.version,
    this.isContainerized = false,
    this.serverUpdate,
    this.authRequired = false,
    this.legacyMode = true,
    this.registrationToken,
    this.downloadLimits = DownloadLimits.fallback,
  }) : publicOrigin = _validatePublicOrigin(publicOrigin);

  factory ServerInfo.fromJson(Map<String, dynamic> json) {
    final server = json['server'] as String;
    final lanServer = json['lanServer'] as String?;
    final tailscaleServer = json['tailscaleServer'] as String? ??
        ((lanServer != null && lanServer != server) ? server : null);

    return ServerInfo(
      server: server,
      lanServer: lanServer,
      lanServerAlias: json['lanServerAlias'] as String?,
      tailscaleServer: tailscaleServer,
      tailscaleServerAlias: json['tailscaleServerAlias'] as String?,
      port: json['port'] as int,
      publicOrigin: json['publicOrigin'] as String?,
      name: json['name'] as String,
      version: json['version'] as String,
      isContainerized: json['isContainerized'] as bool? ?? false,
      serverUpdate: ServerUpdateInfo.fromJson(json['serverUpdate']),
      authRequired: json['authRequired'] as bool? ?? false,
      legacyMode: json['legacyMode'] as bool? ?? true,
      registrationToken: json['registrationToken'] as String?,
      downloadLimits: DownloadLimits.fromJson(
        json['downloadLimits'] as Map<String, dynamic>?,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'server': server,
        'lanServer': lanServer,
        if (lanServerAlias != null) 'lanServerAlias': lanServerAlias,
        'tailscaleServer': tailscaleServer,
        if (tailscaleServerAlias != null)
          'tailscaleServerAlias': tailscaleServerAlias,
        'port': port,
        if (publicOrigin != null) 'publicOrigin': publicOrigin,
        'name': name,
        'version': version,
        if (isContainerized) 'isContainerized': isContainerized,
        if (serverUpdate != null) 'serverUpdate': serverUpdate!.toJson(),
        'authRequired': authRequired,
        'legacyMode': legacyMode,
        'registrationToken': registrationToken,
        'downloadLimits': downloadLimits.toJson(),
      };

  String get baseUrl => publicOrigin ?? 'http://$server:$port';
  String get wsUrl => websocketOriginFor(baseUrl);
  bool get isSecurePublicConnection => publicOrigin != null;
  bool get hasLanEndpoint => lanServer != null && lanServer!.isNotEmpty;
  bool get hasTailscaleEndpoint =>
      tailscaleServer != null && tailscaleServer!.isNotEmpty;
  bool get isUsingLanRoute => hasLanEndpoint && lanServer == server;
  bool get isUsingLocalNetworkRoute =>
      !isSecurePublicConnection && (isUsingLanRoute || !hasTailscaleEndpoint);
  bool get canRegister => legacyMode || registrationToken != null;

  String get routeLabel => isSecurePublicConnection
      ? 'Secure Internet'
      : (isUsingLocalNetworkRoute ? 'Local Network' : 'Tailscale');

  String? get activeAddressAlias => isUsingLanRoute
      ? lanServerAlias
      : (hasTailscaleEndpoint && tailscaleServer == server
          ? tailscaleServerAlias
          : null);

  ServerInfo withServer(String ip) => copyWith(server: ip);

  ServerInfo copyWith({
    String? server,
    String? lanServer,
    String? lanServerAlias,
    String? tailscaleServer,
    String? tailscaleServerAlias,
    int? port,
    String? publicOrigin,
    String? name,
    String? version,
    bool? isContainerized,
    ServerUpdateInfo? serverUpdate,
    bool? authRequired,
    bool? legacyMode,
    String? registrationToken,
    DownloadLimits? downloadLimits,
  }) =>
      ServerInfo(
        server: server ?? this.server,
        lanServer: lanServer ?? this.lanServer,
        lanServerAlias: lanServerAlias ?? this.lanServerAlias,
        tailscaleServer: tailscaleServer ?? this.tailscaleServer,
        tailscaleServerAlias: tailscaleServerAlias ?? this.tailscaleServerAlias,
        port: port ?? this.port,
        publicOrigin: publicOrigin ?? this.publicOrigin,
        name: name ?? this.name,
        version: version ?? this.version,
        isContainerized: isContainerized ?? this.isContainerized,
        serverUpdate: serverUpdate ?? this.serverUpdate,
        authRequired: authRequired ?? this.authRequired,
        legacyMode: legacyMode ?? this.legacyMode,
        registrationToken: registrationToken ?? this.registrationToken,
        downloadLimits: downloadLimits ?? this.downloadLimits,
      );

  @override
  String toString() =>
      'ServerInfo(server: $server, lanServer: $lanServer, lanServerAlias: $lanServerAlias, tailscaleServer: $tailscaleServer, tailscaleServerAlias: $tailscaleServerAlias, port: $port, publicOrigin: $publicOrigin, name: $name, version: $version, authRequired: $authRequired, legacyMode: $legacyMode, hasRegistrationToken: ${registrationToken != null}, downloadLimits: $downloadLimits)';
}

String? _validatePublicOrigin(String? value) {
  if (value == null) return null;
  return normalizeSecurePublicOrigin(value) ??
      (throw const FormatException('Invalid secure public origin'));
}

class DownloadLimits {
  static const DownloadLimits fallback = DownloadLimits(
    maxConcurrent: 4,
    maxQueue: 10000,
    maxConcurrentPerUser: 2,
    maxQueuePerUser: 10000,
  );

  final int maxConcurrent;
  final int maxQueue;
  final int maxConcurrentPerUser;
  final int maxQueuePerUser;

  const DownloadLimits({
    required this.maxConcurrent,
    required this.maxQueue,
    required this.maxConcurrentPerUser,
    required this.maxQueuePerUser,
  });

  factory DownloadLimits.fromJson(Map<String, dynamic>? json) => json == null
      ? fallback
      : DownloadLimits(
          maxConcurrent: json['maxConcurrent'] as int? ?? fallback.maxConcurrent,
          maxQueue: json['maxQueue'] as int? ?? fallback.maxQueue,
          maxConcurrentPerUser: json['maxConcurrentPerUser'] as int? ??
              fallback.maxConcurrentPerUser,
          maxQueuePerUser:
              json['maxQueuePerUser'] as int? ?? fallback.maxQueuePerUser,
        );

  Map<String, dynamic> toJson() => {
        'maxConcurrent': maxConcurrent,
        'maxQueue': maxQueue,
        'maxConcurrentPerUser': maxConcurrentPerUser,
        'maxQueuePerUser': maxQueuePerUser,
      };

  @override
  String toString() =>
      'DownloadLimits(maxConcurrent: $maxConcurrent, maxQueue: $maxQueue, maxConcurrentPerUser: $maxConcurrentPerUser, maxQueuePerUser: $maxQueuePerUser)';
}
