import '../../models/song.dart';

class QueueDisplayOrder {
  QueueDisplayOrder._();

  static List<Song> songsInDisplayOrder(List<Song> songs, int currentIndex) =>
      songs.isEmpty ? [] : songs.sublist(currentIndex.clamp(0, songs.length - 1));

  static int displayIndexToReal(int displayIndex, int length, int currentIndex) =>
      length <= 0 ? 0 : (currentIndex.clamp(0, length - 1) + displayIndex).clamp(0, length - 1);
}
