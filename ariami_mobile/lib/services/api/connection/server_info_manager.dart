import '../../../models/server_info.dart';
import '../api_client.dart';
import '../endpoint_resolver.dart';

class EndpointRefreshResult {
  final ServerInfo serverInfo;
  final bool endpointConfigChanged;

  const EndpointRefreshResult({
    required this.serverInfo,
    required this.endpointConfigChanged,
  });
}

class ServerInfoManager {
  final EndpointResolver _endpointResolver;
  ServerInfo? _serverInfo;

  ServerInfoManager({EndpointResolver? endpointResolver})
      : _endpointResolver = endpointResolver ?? EndpointResolver();

  ServerInfo? get serverInfo => _serverInfo;
  bool get hasServerInfo => _serverInfo != null;
  EndpointResolver get endpointResolver => _endpointResolver;

  void setServerInfo(ServerInfo? serverInfo) => _serverInfo = serverInfo;

  void updateServerIp(String newIp) {
    final current = _serverInfo;
    if (current != null && current.server != newIp) {
      _serverInfo = current.withServer(newIp);
    }
  }

  Future<ServerInfo> resolvePreferredServerInfo(ServerInfo serverInfo) async {
    if (serverInfo.isSecurePublicConnection) return serverInfo;
    _endpointResolver.configure(
      primaryIp: serverInfo.tailscaleServer ?? serverInfo.server,
      lanIp: serverInfo.lanServer,
      port: serverInfo.port,
      activeIp: serverInfo.server,
    );
    final resolvedIp = await _endpointResolver.resolve();
    return resolvedIp == serverInfo.server
        ? serverInfo
        : serverInfo.withServer(resolvedIp);
  }

  Future<ServerInfo> hydrateServerInfoMetadata(
    ApiClient apiClient,
    ServerInfo serverInfo,
  ) async {
    try {
      return applyEndpointRefresh(serverInfo, await apiClient.getServerInfo())
          .serverInfo;
    } catch (_) {
      return serverInfo;
    }
  }

  EndpointRefreshResult applyEndpointRefresh(
    ServerInfo current,
    ServerInfo fetched,
  ) {
    final merged = current.copyWith(
      server: current.server,
      lanServer: fetched.lanServer ?? current.lanServer,
      lanServerAlias: fetched.lanServerAlias,
      tailscaleServer: fetched.tailscaleServer ?? current.tailscaleServer,
      tailscaleServerAlias: fetched.tailscaleServerAlias,
      port: current.isSecurePublicConnection ? current.port : fetched.port,
      publicOrigin: current.publicOrigin ?? fetched.publicOrigin,
      name: fetched.name,
      version: fetched.version,
      isContainerized: fetched.isContainerized,
      serverUpdate: fetched.version == current.version
          ? (fetched.serverUpdate ?? current.serverUpdate)
          : fetched.serverUpdate,
      authRequired: fetched.authRequired,
      legacyMode: fetched.legacyMode,
      downloadLimits: fetched.downloadLimits,
    );

    final endpointConfigChanged = current.lanServer != merged.lanServer ||
        current.tailscaleServer != merged.tailscaleServer ||
        current.publicOrigin != merged.publicOrigin ||
        current.lanServerAlias != merged.lanServerAlias ||
        current.tailscaleServerAlias != merged.tailscaleServerAlias;

    if (hasServerInfoChanged(merged, current)) _serverInfo = merged;

    return EndpointRefreshResult(
      serverInfo: merged,
      endpointConfigChanged: endpointConfigChanged,
    );
  }

  bool hasServerInfoChanged(ServerInfo a, ServerInfo b) =>
      a.server != b.server ||
      a.lanServer != b.lanServer ||
      a.lanServerAlias != b.lanServerAlias ||
      a.tailscaleServer != b.tailscaleServer ||
      a.tailscaleServerAlias != b.tailscaleServerAlias ||
      a.port != b.port ||
      a.publicOrigin != b.publicOrigin ||
      a.name != b.name ||
      a.version != b.version ||
      a.isContainerized != b.isContainerized ||
      a.serverUpdate != b.serverUpdate ||
      a.authRequired != b.authRequired ||
      a.legacyMode != b.legacyMode;
}
