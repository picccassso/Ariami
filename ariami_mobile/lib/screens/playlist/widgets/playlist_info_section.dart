import 'package:flutter/material.dart';
import '../../../models/api_models.dart';
import '../../../widgets/common/sleeve_header.dart';
import '../utils/playlist_helpers.dart';

class PlaylistInfoSection extends StatelessWidget {
  final PlaylistModel playlist;
  final List<SongModel> songs;

  const PlaylistInfoSection({super.key, required this.playlist, required this.songs});

  @override
  Widget build(BuildContext context) {
    final count = songs.isNotEmpty ? songs.length : playlist.songIds.length;
    final seconds = songs.isNotEmpty
        ? songs.fold<int>(0, (sum, s) => sum + s.duration)
        : playlist.songIds.fold<int>(0, (sum, id) => sum + (playlist.songDurations[id] ?? 0));
    final desc = playlist.description;

    return SleeveTitle(
      title: playlist.name,
      subtitle: desc != null && desc.isNotEmpty
          ? Text(desc, style: SleeveTitle.subtitleStyle(context))
          : null,
      meta: 'Playlist, ${songCountLabel(count)}, ${formatPlaylistTotalDuration(seconds)}, '
          'created ${_formatDate(playlist.createdAt)}',
    );
  }

  String _formatDate(DateTime date) {
    final days = DateTime.now().difference(date).inDays;
    if (days == 0) return 'today';
    if (days == 1) return 'yesterday';
    if (days < 7) return '$days days ago';
    if (days < 30) return '${days ~/ 7} weeks ago';
    if (days < 365) return '${days ~/ 30} months ago';
    return '${days ~/ 365} years ago';
  }
}
