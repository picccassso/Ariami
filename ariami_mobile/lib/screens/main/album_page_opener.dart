import '../../models/api_models.dart';

class AlbumPageOpener {
  AlbumPageOpener._();
  static final _instance = AlbumPageOpener._();
  factory AlbumPageOpener() => _instance;

  void Function(AlbumModel album)? _open;

  void register(void Function(AlbumModel album) open) => _open = open;

  void unregister(void Function(AlbumModel album) open) {
    if (_open == open) _open = null;
  }

  void open(AlbumModel album) => _open?.call(album);
}
