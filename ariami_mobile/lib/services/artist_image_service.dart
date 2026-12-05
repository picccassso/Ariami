import 'package:ariami_core/services/stats/credited_artist_splitter.dart';
import 'package:flutter/foundation.dart';

import 'api/api_client.dart';
import 'api/connection_service.dart';

class ArtistImageService extends ChangeNotifier {
  static final ArtistImageService _instance = ArtistImageService._internal();
  factory ArtistImageService() => _instance;
  ArtistImageService._internal();

  final Map<String, int> _artistImageVersions = {};

  int? artistImageVersion(String artistName) =>
      _artistImageVersions[normalizeArtistKey(artistName)];

  ApiClient _requireClient() =>
      ConnectionService().apiClient ??
      (throw StateError('Not connected to a server.'));

  Future<void> loadArtistImages() async {
    final connection = ConnectionService();
    final client = connection.apiClient;
    if (client == null || !connection.isConnected) return;
    try {
      final versions = await client.getArtistImages();
      _artistImageVersions
        ..clear()
        ..addAll(versions);
      notifyListeners();
    } catch (e) {
      debugPrint('[ArtistImageService] Failed to load artist images: $e');
    }
  }

  Future<void> putArtistPhoto(
    String artistName,
    Uint8List bytes,
    String contentType,
  ) async {
    final updatedAt = await _requireClient().putArtistImage(
      artistName,
      bytes: bytes,
      contentType: contentType,
    );
    _artistImageVersions[normalizeArtistKey(artistName)] =
        updatedAt ?? DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
  }

  Future<void> deleteArtistPhoto(String artistName) async {
    await _requireClient().deleteArtistImage(artistName);
    _artistImageVersions.remove(normalizeArtistKey(artistName));
    notifyListeners();
  }

  void clear() {
    _artistImageVersions.clear();
    notifyListeners();
  }

  @visibleForTesting
  void setVersionsForTesting(Map<String, int> versions) {
    _artistImageVersions
      ..clear()
      ..addAll(versions);
    notifyListeners();
  }
}
