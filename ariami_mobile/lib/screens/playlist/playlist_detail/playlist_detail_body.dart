import 'dart:async';
import 'package:flutter/material.dart';
import '../../../models/api_models.dart';
import '../../../services/api/connection_service.dart';
import '../../../services/playback_manager.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../main/library/library_controller.dart';
import '../add_to_playlist_screen.dart';
import '../utils/playlist_helpers.dart';
import '../widgets/widgets.dart';

Future<void> playPlaylistSongs({
  required String playlistId,
  required String sourceId,
  required List<SongModel> songs,
  required AlbumInfoMap albumInfoMap,
  bool shuffle = false,
  int? tappedIndex,
}) async {
  if (songs.isEmpty) return;
  final queue = [for (final s in songs) songModelToSong(s, albumInfoMap)];
  final playback = PlaybackManager();
  unawaited(LibraryController().markPlaylistPlayed(playlistId));
  if (shuffle) {
    await playback.playShuffled(queue, sourceId: sourceId);
  } else if (tappedIndex != null) {
    await playback.playTappedSong(queue, index: tappedIndex, sourceId: sourceId);
  } else {
    await playback.playSongs(queue, startIndex: 0, sourceId: sourceId);
  }
}

Future<void> openAddSongsScreen({
  required BuildContext context,
  required String playlistId,
  required String playlistName,
  required Set<String> existingSongIds,
  required Future<List<SongModel>> Function() loadSongs,
  Future<void> Function(SongModel song)? onAddSong,
  Future<void> Function(SongModel song)? onRemoveSong,
}) async {
  var available = <SongModel>[];
  try {
    available = (await loadSongs()).where((s) => !existingSongIds.contains(s.id)).toList()
      ..sort((a, b) => a.title.compareTo(b.title));
  } catch (_) {}
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => AddToPlaylistScreen(
        playlistId: playlistId,
        playlistName: playlistName,
        availableSongs: available,
        onAddSong: onAddSong,
        onRemoveSong: onRemoveSong,
      ),
    ),
  );
}

Widget sheetActionTile(BuildContext ctx, IconData icon, String label, VoidCallback onTap, {Color? color}) =>
    ListTile(
      leading: Icon(icon, color: color),
      title: Text(label, style: color != null ? TextStyle(color: color) : null),
      onTap: () {
        Navigator.pop(ctx);
        onTap();
      },
    );

void showPlaylistMoreActionsSheet({
  required BuildContext context,
  required PlaylistModel playlist,
  required int songCount,
  List<String>? artworkIds,
  required List<Widget> items,
}) =>
    showAriamiSheet<void>(
      context: context,
      header: AriamiSheetHeader(
        title: playlist.name,
        subtitle: songCountLabel(songCount),
        leading: PlaylistCoverArt(
          playlist: playlist,
          artworkIds: artworkIds,
          size: 44,
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      items: items,
    );

Future<void> loadLibraryAlbumInfo(ConnectionService conn, AlbumInfoMap map, {bool clearFirst = false}) async {
  try {
    final albums = await conn.libraryReadFacade.getAlbums();
    if (clearFirst) map.clear();
    for (final a in albums) {
      map[a.id] = (name: a.title, artist: a.artist);
    }
  } catch (_) {}
}

class PlaylistDetailBody extends StatelessWidget {
  final bool isLoading, isReorderMode, isSongsLoading;
  final String? errorMessage;
  final VoidCallback onRetry;
  final PlaylistModel? playlist;
  final List<SongModel> songs;
  final Widget actionButtons;
  final Widget? banner;
  final Set<String> downloadedSongIds;
  final bool Function(SongModel song) isSongAvailable;
  final AlbumInfoMap albumInfoMap;
  final ConnectionService connectionService;
  final void Function(int oldIndex, int newIndex) onReorderItem;
  final void Function(SongModel song, int index) onPlayTrack;
  final void Function(SongModel song) onRemoveSong;
  final double? bottomPadding;

  const PlaylistDetailBody({
    super.key,
    required this.isLoading,
    required this.errorMessage,
    required this.onRetry,
    required this.playlist,
    required this.songs,
    required this.actionButtons,
    required this.isReorderMode,
    this.isSongsLoading = false,
    this.banner,
    this.downloadedSongIds = const {},
    required this.isSongAvailable,
    required this.albumInfoMap,
    required this.connectionService,
    required this.onReorderItem,
    required this.onPlayTrack,
    required this.onRemoveSong,
    this.bottomPadding,
  });

  Widget _spinner(double pad, double size) => SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: pad),
          child: Center(child: SizedBox(width: size, height: size, child: const CircularProgressIndicator(strokeWidth: 2))),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final active = playlist;
    return Scaffold(
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : errorMessage != null
              ? ErrorState(message: errorMessage!, onRetry: onRetry)
              : active == null
                  ? const Center(child: Text('No playlist data'))
                  : CustomScrollView(
                      slivers: [
                        SliverAppBar(
                          expandedHeight: detailHeaderHeight(context),
                          pinned: true,
                          flexibleSpace: PlaylistHeader(
                            playlist: active,
                            songs: songs,
                            baseUrl: connectionService.apiClient?.baseUrl,
                          ),
                        ),
                        SliverToBoxAdapter(child: PlaylistInfoSection(playlist: active, songs: songs)),
                        if (banner != null) SliverToBoxAdapter(child: banner!),
                        SliverToBoxAdapter(child: actionButtons),
                        if (isSongsLoading && songs.isEmpty)
                          _spinner(32, 24)
                        else if (songs.isEmpty)
                          const SliverToBoxAdapter(child: EmptyPlaylistState())
                        else if (isReorderMode)
                          SliverReorderableList(
                            itemCount: songs.length,
                            onReorderItem: onReorderItem,
                            itemBuilder: (_, i) => ReorderListItem(
                              key: ValueKey(songs[i].id),
                              song: songs[i],
                              index: i,
                              onRemove: () => onRemoveSong(songs[i]),
                            ),
                          )
                        else
                          SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (_, i) {
                                final s = songs[i];
                                final album = s.albumId != null ? albumInfoMap[s.albumId!] : null;
                                return SongListItem(
                                  song: s,
                                  index: i,
                                  isAvailable: isSongAvailable(s),
                                  isDownloaded: downloadedSongIds.contains(s.id),
                                  connectionService: connectionService,
                                  albumName: album?.name,
                                  albumArtist: album?.artist,
                                  onTap: () => onPlayTrack(s, i),
                                  onRemove: () => onRemoveSong(s),
                                );
                              },
                              childCount: songs.length,
                            ),
                          ),
                        if (isSongsLoading && songs.isNotEmpty) _spinner(24, 20),
                        SliverPadding(
                          padding: EdgeInsets.only(bottom: bottomPadding ?? getMiniPlayerScrollBottomPadding(context)),
                        ),
                      ],
                    ),
    );
  }
}
