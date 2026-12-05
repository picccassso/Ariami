import '../../models/api_models.dart';
import '../api/connection_service.dart';

class AlbumMetadataResolver {
  AlbumMetadataResolver._internal();
  static final AlbumMetadataResolver _instance =
      AlbumMetadataResolver._internal();
  factory AlbumMetadataResolver() => _instance;

  final _connection = ConnectionService();
  final Map<String, AlbumModel> _cache = {};
  String? _cacheScope;

  Future<AlbumModel?> resolve(String? albumId) async {
    final id = albumId?.trim();
    if (id == null || id.isEmpty) return null;

    final scope =
        '${_connection.apiClient?.baseUrl ?? ''}|${_connection.userId ?? ''}';
    if (_cacheScope != scope) {
      _cacheScope = scope;
      _cache.clear();
    }

    final cached = _cache[id];
    if (cached != null) return cached;

    try {
      final album = await _connection.libraryReadFacade.getAlbumById(id);
      if (album != null) _cache[id] = album;
      return album;
    } catch (_) {
      return null;
    }
  }
}
