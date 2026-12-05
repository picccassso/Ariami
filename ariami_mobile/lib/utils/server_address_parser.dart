library;

import 'package:ariami_core/models/server_address.dart';

class ParsedServerAddress {
  static const int defaultPort = 8080;

  final String host;
  final int port;
  final String scheme;
  final String? publicOrigin;

  const ParsedServerAddress({
    required this.host,
    required this.port,
    required this.scheme,
    this.publicOrigin,
  });

  bool get isSecure => publicOrigin != null;

  static ParsedServerAddress? tryParse(String input) {
    final parts = parseServerAddress(input, defaultPort: defaultPort);
    return parts == null
        ? null
        : ParsedServerAddress(
            host: parts.host,
            port: parts.port,
            scheme: parts.scheme,
            publicOrigin: parts.publicOrigin,
          );
  }

  @override
  String toString() =>
      'ParsedServerAddress(host: $host, port: $port, scheme: $scheme)';
}
