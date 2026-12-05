import 'dart:async';
import 'package:ariami_core/services/search/search.dart';
import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../../services/api/connection_service.dart';
import '../../services/playlist_service.dart';
import '../../widgets/common/cached_artwork.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/common/song_artwork.dart';
import 'create_playlist_screen.dart';
import 'utils/playlist_helpers.dart';
import 'widgets/album_art_with_badge.dart';
import 'widgets/playlist_cover_art.dart';

typedef _SongEntry = ({String id, String? albumId, String? title, String? artist, int? duration});

class AddToPlaylistScreen extends StatefulWidget {
  final String? songId, playlistId, playlistName;
  final List<SongModel>? availableSongs;
  final Future<void> Function(SongModel song)? onAddSong, onRemoveSong;

  const AddToPlaylistScreen({
    super.key,
    this.songId,
    this.playlistId,
    this.playlistName,
    this.availableSongs,
    this.onAddSong,
    this.onRemoveSong,
  });

  static Future<void> showForSong(
    BuildContext context,
    String songId, {
    String? albumId,
    String? title,
    String? artist,
    int? duration,
  }) {
    final parts = [
      if (title != null && title.isNotEmpty) '"$title"',
      if (artist != null && artist.isNotEmpty) artist,
    ];
    return showAriamiSheet<void>(
      context: context,
      header: AriamiSheetHeader(
        title: 'Add to Playlist',
        subtitle: parts.isEmpty ? null : parts.join(' • '),
        leading: SongArtwork(
          song: SongModel(
            id: songId,
            title: title ?? '',
            artist: artist ?? '',
            albumId: albumId,
            duration: duration ?? 0,
          ),
        ),
      ),
      child: _AddSongsToPlaylistsSheet(songs: [
        (id: songId, albumId: albumId, title: title, artist: artist, duration: duration),
      ]),
    );
  }

  static Future<void> showForSongs(BuildContext context, List<SongModel> songs) =>
      showAriamiSheet<void>(
        context: context,
        header: AriamiSheetHeader(title: 'Add to Playlist', subtitle: songCountLabel(songs.length)),
        child: _AddSongsToPlaylistsSheet(songs: [
          for (final s in songs)
            (id: s.id, albumId: s.albumId, title: s.title, artist: s.artist, duration: s.duration),
        ]),
      );

  @override
  State<AddToPlaylistScreen> createState() => _AddToPlaylistScreenState();
}

enum _TogglePhase { transitioning, added }

abstract class _PlaylistToggleState<T extends StatefulWidget> extends State<T> {
  final playlistService = PlaylistService();
  final _phases = <String, _TogglePhase>{};
  final _timers = <String, Timer>{};

  @override
  void initState() {
    super.initState();
    playlistService
      ..loadPlaylists()
      ..addListener(_refresh);
  }

  @override
  void dispose() {
    playlistService.removeListener(_refresh);
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void markAdded(String id) {
    _phases[id] = _TogglePhase.transitioning;
    _timers[id]?.cancel();
    _timers[id] = Timer(const Duration(seconds: 1), () {
      _phases[id] = _TogglePhase.added;
      _refresh();
    });
    _refresh();
  }

  void clearToggle(String id) {
    _timers.remove(id)?.cancel();
    _phases.remove(id);
    _refresh();
  }

  ({Widget trailing, VoidCallback? onTap}) toggleControls({
    required String id,
    required bool isAdded,
    required VoidCallback onAdd,
    required VoidCallback onRemove,
    bool addAsButton = false,
  }) =>
      switch (_phases[id]) {
        _TogglePhase.transitioning => (trailing: const Icon(Icons.check, color: Colors.green), onTap: null),
        _TogglePhase.added || null when isAdded => (
            trailing: IconButton(icon: const Icon(Icons.remove, color: Colors.red), onPressed: onRemove),
            onTap: onRemove,
          ),
        _ => (
            trailing: addAsButton ? IconButton(icon: const Icon(Icons.add), onPressed: onAdd) : const Icon(Icons.add),
            onTap: onAdd,
          ),
      };
}

Widget _emptyNotice(IconData icon, String title, {double size = 48, String? subtitle, EdgeInsetsGeometry? padding}) {
  final child = Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(icon, size: size, color: Colors.grey[400]),
      SizedBox(height: subtitle == null ? 8 : 16),
      Text(title, style: TextStyle(color: Colors.grey[600])),
      if (subtitle != null) ...[
        const SizedBox(height: 8),
        Text(subtitle, style: TextStyle(color: Colors.grey[500], fontSize: 12)),
      ],
    ],
  );
  return padding != null ? Padding(padding: padding, child: child) : Center(child: child);
}

class _AddToPlaylistScreenState extends _PlaylistToggleState<AddToPlaylistScreen> {
  final _addedSongIds = <String>{};
  final _searchCtrl = TextEditingController();
  late List<SongModel> _filtered = widget.availableSongs ?? [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchCtrl
      ..removeListener(_onSearchChanged)
      ..dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final q = _searchCtrl.text.trim().toLowerCase();
    final songs = widget.availableSongs ?? const <SongModel>[];
    setState(() {
      _query = q;
      _filtered = q.isEmpty
          ? songs
          : LibrarySearchEngine.rank(
              SearchQuery.parse(q),
              songs,
              (s) => [SearchField(s.title, isPrimary: true), SearchField(s.artist)],
            );
    });
  }

  Future<void> _toggleSong(SongModel s, {required bool add}) async {
    if (!add) clearToggle(s.id);
    final override = add ? widget.onAddSong : widget.onRemoveSong;
    if (override != null) {
      await override(s);
    } else if (widget.playlistId != null) {
      await (add
          ? playlistService.addSongToPlaylist(
              playlistId: widget.playlistId!,
              songId: s.id,
              albumId: s.albumId,
              title: s.title,
              artist: s.artist,
              duration: s.duration,
            )
          : playlistService.removeSongFromPlaylist(playlistId: widget.playlistId!, songId: s.id));
    } else {
      return;
    }
    if (!mounted) return;
    if (add) {
      _addedSongIds.add(s.id);
      markAdded(s.id);
    } else {
      setState(() => _addedSongIds.remove(s.id));
    }
  }

  Widget _buildSearchBar(ColorScheme cs) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: cs.outline.withValues(alpha: 0.1)),
          ),
          child: Center(
            child: TextField(
              controller: _searchCtrl,
              textAlignVertical: TextAlignVertical.center,
              style: TextStyle(color: cs.onSurface),
              decoration: InputDecoration(
                hintText: 'Search songs...',
                hintStyle: TextStyle(color: cs.onSurfaceVariant.withValues(alpha: 0.7)),
                prefixIcon: Icon(Icons.search_rounded, color: cs.onSurfaceVariant),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: _searchCtrl.clear,
                        color: cs.onSurfaceVariant,
                      )
                    : null,
                border: InputBorder.none,
                isCollapsed: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final baseUrl = ConnectionService().apiClient?.baseUrl;
    return Scaffold(
      appBar: AppBar(title: Text('Add to ${widget.playlistName ?? 'Playlist'}')),
      body: (widget.availableSongs?.isEmpty ?? true)
          ? _emptyNotice(
              Icons.music_off,
              'No songs available to add',
              size: 64,
              subtitle: 'Connect to server to browse songs',
            )
          : Column(
              children: [
                _buildSearchBar(Theme.of(context).colorScheme),
                Expanded(
                  child: _filtered.isEmpty && _query.isNotEmpty
                      ? _emptyNotice(Icons.search_off, 'No songs match "$_query"')
                      : ListView.builder(
                          padding: EdgeInsets.only(bottom: getMiniPlayerScrollBottomPadding(context)),
                          itemCount: _filtered.length,
                          itemBuilder: (_, i) {
                            final s = _filtered[i];
                            final ctrl = toggleControls(
                              id: s.id,
                              isAdded: _addedSongIds.contains(s.id),
                              onAdd: () => _toggleSong(s, add: true),
                              onRemove: () => _toggleSong(s, add: false),
                              addAsButton: true,
                            );
                            return ListTile(
                              leading: buildSongThumbnail(s, baseUrl, sizeHint: ArtworkSizeHint.thumbnail),
                              title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                              trailing: ctrl.trailing,
                              onTap: ctrl.onTap,
                            );
                          },
                        ),
                ),
              ],
            ),
    );
  }
}

class _AddSongsToPlaylistsSheet extends StatefulWidget {
  final List<_SongEntry> songs;
  const _AddSongsToPlaylistsSheet({required this.songs});

  @override
  State<_AddSongsToPlaylistsSheet> createState() => _AddSongsToPlaylistsSheetState();
}

class _AddSongsToPlaylistsSheetState extends _PlaylistToggleState<_AddSongsToPlaylistsSheet> {
  Future<int> _addMissing(PlaylistModel p) async {
    var added = 0;
    for (final s in widget.songs) {
      if (p.songIds.contains(s.id)) continue;
      await playlistService.addSongToPlaylist(
        playlistId: p.id,
        songId: s.id,
        albumId: s.albumId,
        title: s.title,
        artist: s.artist,
        duration: s.duration,
      );
      added++;
    }
    return added;
  }

  Future<void> _createNew() async {
    final p = await CreatePlaylistScreen.show(context);
    if (p == null || !mounted) return;
    await _addMissing(p);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _removeFrom(PlaylistModel p) async {
    clearToggle(p.id);
    for (final s in widget.songs) {
      await playlistService.removeSongFromPlaylist(playlistId: p.id, songId: s.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final playlists = playlistService.playlists;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          leading: Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: Colors.grey[200], borderRadius: BorderRadius.circular(4)),
            child: const Icon(Icons.add, color: Colors.grey),
          ),
          title: const Text('Create New Playlist'),
          onTap: _createNew,
        ),
        const Divider(height: 1),
        if (playlists.isEmpty)
          _emptyNotice(Icons.queue_music, 'No playlists yet', padding: const EdgeInsets.symmetric(vertical: 32))
        else
          for (final p in playlists)
            () {
              final ctrl = toggleControls(
                id: p.id,
                isAdded: widget.songs.every((s) => p.songIds.contains(s.id)),
                onAdd: () async {
                  if (await _addMissing(p) > 0 && mounted) markAdded(p.id);
                },
                onRemove: () => _removeFrom(p),
              );
              return ListTile(
                leading: PlaylistCoverArt(playlist: p),
                title: Text(p.name),
                subtitle: Text(songCountLabel(p.songCount)),
                trailing: ctrl.trailing,
                onTap: ctrl.onTap,
              );
            }(),
      ],
    );
  }
}
