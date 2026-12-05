import 'song.dart';

class QueueItemRemoval {
  final Song song;
  final int index;
  final bool wasCurrent;
  final bool wasPlaying;
  final bool wasOneShot;
  final bool wasRemote;

  const QueueItemRemoval({
    required this.song,
    required this.index,
    required this.wasCurrent,
    required this.wasPlaying,
    required this.wasOneShot,
    this.wasRemote = false,
  });
}

class PlaybackQueue {
  final List<Song> _songs = <Song>[];
  int _currentIndex = 0;
  int _revision = 0;

  PlaybackQueue({List<Song>? songs, int currentIndex = 0}) {
    if (songs != null) _songs.addAll(songs);
    _currentIndex =
        _songs.isEmpty ? 0 : currentIndex.clamp(0, _songs.length - 1);
  }

  List<Song> get songs => List.unmodifiable(_songs);
  int get currentIndex => _currentIndex;

  /// Increments only on queue/order mutations (not index moves) so Connect
  /// can reuse its cached serialized queue between progress ticks.
  int get revision => _revision;

  Song? get currentSong =>
      (_currentIndex >= 0 && _currentIndex < _songs.length)
          ? _songs[_currentIndex]
          : null;

  Song? get nextSong => hasNext ? _songs[_currentIndex + 1] : null;
  Song? get previousSong => hasPrevious ? _songs[_currentIndex - 1] : null;
  bool get hasNext => _currentIndex < _songs.length - 1;
  bool get hasPrevious => _currentIndex > 0;
  int get length => _songs.length;
  bool get isEmpty => _songs.isEmpty;
  bool get isNotEmpty => _songs.isNotEmpty;

  void addSong(Song song) {
    _songs.add(song);
    _revision++;
  }

  void insertSong(int index, Song song) {
    if (index < 0 || index > _songs.length) return;
    _songs.insert(index, song);
    _revision++;
    if (index <= _currentIndex) _currentIndex++;
  }

  void removeSong(int index) {
    if (index < 0 || index >= _songs.length) return;
    _songs.removeAt(index);
    _revision++;
    if (index < _currentIndex) {
      _currentIndex--;
    } else if (index == _currentIndex && _currentIndex >= _songs.length) {
      _currentIndex = _songs.length - 1;
    }
  }

  void clear() {
    if (_songs.isEmpty) return;
    _songs.clear();
    _currentIndex = 0;
    _revision++;
  }

  void setQueue(List<Song> songs, {int currentIndex = 0}) {
    final replacement = List<Song>.of(songs);
    _songs
      ..clear()
      ..addAll(replacement);
    _currentIndex =
        replacement.isEmpty ? 0 : currentIndex.clamp(0, replacement.length - 1);
    _revision++;
  }

  bool jumpToIndex(int index) {
    if (index < 0 || index >= _songs.length) return false;
    _currentIndex = index;
    return true;
  }

  Map<String, dynamic> toJson() => {
        'songs': _songs.map((s) => s.toJson()).toList(),
        'currentIndex': _currentIndex,
      };

  factory PlaybackQueue.fromJson(Map<String, dynamic> json) => PlaybackQueue(
        songs: (json['songs'] as List<dynamic>)
            .map((s) => Song.fromJson(s as Map<String, dynamic>))
            .toList(),
        currentIndex: json['currentIndex'] as int? ?? 0,
      );
}
