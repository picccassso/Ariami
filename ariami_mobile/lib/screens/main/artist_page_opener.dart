class ArtistPageOpener {
  ArtistPageOpener._();
  static final _instance = ArtistPageOpener._();
  factory ArtistPageOpener() => _instance;

  void Function(String artistName)? _open;

  void register(void Function(String artistName) open) => _open = open;

  void unregister(void Function(String artistName) open) {
    if (_open == open) _open = null;
  }

  void open(String artistName) => _open?.call(artistName);
}
