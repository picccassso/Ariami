import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../models/song.dart';
import '../../models/song_stats.dart';
import '../../services/api/connection_service.dart';
import '../../services/playback_manager.dart';
import '../../services/stats/account_stats_service.dart';
import '../../services/stats/stats_artwork_resolver.dart';
import '../../services/stats/streaming_stats_service.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../utils/song_from_model.dart';
import '../../widgets/common/cached_artwork.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/common/queue_action_confirmation.dart';
import '../../widgets/common/song_artwork.dart';
import '../../widgets/common/song_overflow_menu.dart';
import '../album_detail_screen.dart';
import '../playlist/add_to_playlist_screen.dart';

class RecentlyPlayedScreen extends StatefulWidget {
  const RecentlyPlayedScreen({super.key});

  @override
  State<RecentlyPlayedScreen> createState() => _RecentlyPlayedScreenState();
}

class _RecentlyPlayedScreenState extends State<RecentlyPlayedScreen> {
  final _stats = StreamingStatsService();
  final _playback = PlaybackManager();
  final _connection = ConnectionService();
  final Map<String, bool> _collapsedByDay = {};

  Map<String, AlbumModel> _albumsById = const {};
  List<SongModel> _librarySongs = const [];
  StatsArtworkResolver _artworkResolver = StatsArtworkResolver(albums: const [], songs: const []);
  List<_DayGroup> _groups = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _stats.addListener(_onStatsChanged);
    _initialize();
  }

  @override
  void dispose() {
    _stats.removeListener(_onStatsChanged);
    super.dispose();
  }

  void _onStatsChanged() {
    if (mounted) setState(_rebuildGroups);
  }

  Future<void> _initialize() async {
    await _stats.initialize();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _rebuildGroups();
    });
    unawaited(AccountStatsService().refreshSummary());
    unawaited(_loadLibrary());
  }

  Future<void> _loadLibrary() async {
    try {
      final library = await _connection.libraryReadFacade.getLibraryBundle();
      if (!mounted) return;
      setState(() {
        _albumsById = {for (final album in library.albums) album.id: album};
        _librarySongs = library.songs;
        _artworkResolver = StatsArtworkResolver(albums: library.albums, songs: library.songs);
        _rebuildGroups();
      });
    } catch (_) {}
  }

  void _rebuildGroups() {
    final stats = _stats.getAllStats().where((s) => s.lastPlayed != null).toList()
      ..sort((a, b) => b.lastPlayed!.compareTo(a.lastPlayed!));
    final library = _LibraryIndex(_librarySongs, _albumsById);
    final deduped = <String, _RecentEntry>{};
    for (final stat in stats) {
      final entry = _RecentEntry(stat: stat, song: library.resolve(stat));
      deduped.putIfAbsent(_identityFor(entry), () => entry);
    }

    final grouped = <String, _DayGroup>{};
    for (final entry in deduped.values) {
      final at = entry.stat.lastPlayed!;
      final day = DateTime(at.year, at.month, at.day);
      final key = '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
      final group = grouped.putIfAbsent(key, () => _DayGroup(key: key, day: day));
      group.entries.add(entry);
      if (entry.song != null) group.hasPlayableSongs = true;
    }
    _groups = grouped.values.toList();
  }

  Future<void> _playSong(_RecentEntry entry) async {
    final song = entry.song;
    if (song == null) return;
    try {
      await _playback.playSong(song);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not play “${entry.title}”.')),
        );
      }
    }
  }

  void _queueSong(_RecentEntry entry, {bool next = false}) {
    final song = entry.song;
    if (song == null || !mounted) return;
    final index = next ? _playback.playNext(song) : _playback.addToQueue(song);
    showQueueAdditionToast(
      context,
      message: next ? 'Playing next' : 'Added to end of queue',
      firstIndex: index,
    );
  }

  void _addDayToQueue(_DayGroup group) {
    final songs = group.entries.map((e) => e.song).whereType<Song>().toList(growable: false);
    if (songs.isEmpty) return;
    final firstIndex = _playback.addAllToQueue(songs);
    showQueueAdditionToast(
      context,
      message: 'Added ${songs.length} ${songs.length == 1 ? 'track' : 'tracks'} to end of queue',
      firstIndex: firstIndex,
      count: songs.length,
    );
  }

  static String _identityFor(_RecentEntry entry) {
    if (entry.song != null) return 'song:${entry.song!.id}';
    final title = _normalize(entry.stat.songTitle);
    final artist = _normalize(entry.stat.songArtist);
    if (title.isNotEmpty || artist.isNotEmpty) {
      return 'metadata:$title|$artist|${_normalize(entry.stat.album)}';
    }
    return 'stats:${entry.stat.songId}';
  }

  static String _normalize(String? value) =>
      (value ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static bool _opensExpanded(DateTime day) {
    final now = DateTime.now();
    return !day.isBefore(DateTime(now.year, now.month, now.day - 6));
  }

  static String _dayLabel(BuildContext context, DateTime value) {
    final now = DateTime.now();
    if (_sameDay(now, value)) return 'Today';
    if (_sameDay(now.subtract(const Duration(days: 1)), value)) return 'Yesterday';
    final l10n = MaterialLocalizations.of(context);
    final label = l10n.formatMediumDate(value);
    return value.year == now.year ? label : '$label, ${l10n.formatYear(value)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recently Played'),
        centerTitle: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: ContentWidthLimiter(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _groups.isEmpty
                ? const _EmptyHistory()
                : MiniPlayerScrollPaddingBuilder(
                    builder: (context, bottomPadding) => ListView.builder(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPadding + 24),
                      itemCount: _groups.length + 1,
                      itemBuilder: (context, index) => index == 0
                          ? Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Text(
                                'Tap a track for options. Use + to add it to the end.',
                                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                            )
                          : _buildDaySection(_groups[index - 1], index - 1),
                    ),
                  ),
      ),
    );
  }

  Widget _buildDaySection(_DayGroup group, int index) {
    final collapsed = _collapsedByDay[group.key] ?? !_opensExpanded(group.day);
    return Padding(
      padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
      child: Column(
        children: [
          _DayHeader(
            label: _dayLabel(context, group.day),
            count: group.entries.length,
            collapsed: collapsed,
            onAddToQueue: group.hasPlayableSongs ? () => _addDayToQueue(group) : null,
            onTap: () => setState(() => _collapsedByDay[group.key] = !collapsed),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: collapsed
                ? const SizedBox.shrink(key: ValueKey('closed'))
                : Column(
                    key: ValueKey('open-${group.key}'),
                    children: [
                      for (final entry in group.entries)
                        _RecentStatsTile(
                          entry: entry,
                          album: entry.albumId == null ? null : _albumsById[entry.albumId],
                          artwork: _artworkResolver.forSong(entry.stat),
                          onPlay: entry.song == null ? null : () => _playSong(entry),
                          onAddToQueue: entry.song == null ? null : () => _queueSong(entry),
                          onPlayNext: entry.song == null ? null : () => _queueSong(entry, next: true),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _RecentEntry {
  const _RecentEntry({required this.stat, required this.song});

  final SongStats stat;
  final Song? song;

  static String? _firstNonEmpty(String? a, String? b) {
    final ta = a?.trim();
    if (ta != null && ta.isNotEmpty) return ta;
    final tb = b?.trim();
    return (tb != null && tb.isNotEmpty) ? tb : null;
  }

  String get title => _firstNonEmpty(stat.songTitle, song?.title) ?? 'Unknown track';
  String get artist => _firstNonEmpty(stat.songArtist, song?.artist) ?? 'Unknown artist';
  String? get albumId => _firstNonEmpty(stat.albumId, song?.albumId);
  String? get album => _firstNonEmpty(stat.album, song?.album);
}

class _DayGroup {
  _DayGroup({required this.key, required this.day});

  final String key;
  final DateTime day;
  final List<_RecentEntry> entries = [];
  bool hasPlayableSongs = false;
}

class _LibraryIndex {
  _LibraryIndex(List<SongModel> songs, this._albumsById) {
    for (final song in songs) {
      _byId[song.id] = song;
      _byTitleArtist.putIfAbsent(_key(song.title, song.artist), () => []).add(song);
    }
  }

  final Map<String, AlbumModel> _albumsById;
  final Map<String, SongModel> _byId = {};
  final Map<String, List<SongModel>> _byTitleArtist = {};

  Song? resolve(SongStats stat) {
    final match = _byId[stat.songId] ?? _byMetadata(stat);
    if (match == null) return null;
    final album = match.albumId == null ? null : _albumsById[match.albumId];
    return songFromModel(
      match,
      album: album?.title ?? stat.album,
      albumId: match.albumId ?? stat.albumId,
      albumArtist: album?.artist ?? stat.albumArtist,
    );
  }

  SongModel? _byMetadata(SongStats stat) {
    if (stat.songTitle == null || stat.songArtist == null) return null;
    final candidates = _byTitleArtist[_key(stat.songTitle!, stat.songArtist!)];
    if (candidates == null) return null;
    if (candidates.length == 1) return candidates.single;

    final albumTitle = _RecentlyPlayedScreenState._normalize(stat.album);
    final albumArtist = _RecentlyPlayedScreenState._normalize(stat.albumArtist);
    final matches = candidates.where((c) {
      final album = c.albumId == null ? null : _albumsById[c.albumId];
      return (albumTitle.isEmpty ||
              _RecentlyPlayedScreenState._normalize(album?.title) == albumTitle) &&
          (albumArtist.isEmpty ||
              _RecentlyPlayedScreenState._normalize(album?.artist) == albumArtist);
    }).toList();
    return matches.length == 1 ? matches.single : null;
  }

  static String _key(String title, String artist) =>
      '${title.trim().toLowerCase()}\u0000${artist.trim().toLowerCase()}';
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.label,
    required this.count,
    required this.collapsed,
    required this.onAddToQueue,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool collapsed;
  final VoidCallback? onAddToQueue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      expanded: !collapsed,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.tileRadius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(label, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11, fontWeight: FontWeight.w600)),
                      Text(
                        '$count ${count == 1 ? 'track' : 'tracks'}',
                        style: TextStyle(color: cs.onSurfaceVariant.withValues(alpha: 0.65), fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Tooltip(
                  message: 'Add this day to end of queue',
                  child: TextButton.icon(
                    onPressed: onAddToQueue,
                    icon: const Icon(Icons.add_to_queue_rounded, size: 17),
                    label: const Text('Add to end of queue'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                Icon(
                  collapsed ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_up_rounded,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecentStatsTile extends StatelessWidget {
  const _RecentStatsTile({
    required this.entry,
    required this.album,
    required this.artwork,
    required this.onPlay,
    required this.onAddToQueue,
    required this.onPlayNext,
  });

  final _RecentEntry entry;
  final AlbumModel? album;
  final StatsArtworkIdentity artwork;
  final VoidCallback? onPlay;
  final VoidCallback? onAddToQueue;
  final VoidCallback? onPlayNext;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(entry.stat.lastPlayed!),
    );
    final albumLabel = entry.album ?? album?.title;
    final subtitle = (albumLabel != null && albumLabel.trim().isNotEmpty)
        ? '${entry.artist} • $albumLabel'
        : entry.artist;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: entry.song != null ? () => _showSongActions(context) : null,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              CachedArtwork(
                albumId: artwork.cacheId,
                artworkUrl: artwork.artworkUrl,
                width: 54,
                height: 54,
                borderRadius: BorderRadius.circular(AppTheme.coverRadius),
                sizeHint: ArtworkSizeHint.thumbnail,
                fallbackIconSize: 24,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(time, style: TextStyle(color: cs.onSurfaceVariant.withValues(alpha: 0.7), fontSize: 11, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: onAddToQueue == null ? 'Unavailable in your library' : 'Add to end of queue',
                onPressed: onAddToQueue,
                icon: Icon(onAddToQueue == null ? Icons.music_off_rounded : Icons.playlist_add_rounded),
                color: cs.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSongActions(BuildContext context) {
    final song = entry.song;
    if (song == null) return;

    final resolvedAlbumId = entry.albumId;
    final songModel = SongModel(
      id: song.id,
      title: entry.title,
      artist: entry.artist,
      genre: song.genre,
      albumId: resolvedAlbumId,
      duration: song.duration.inSeconds,
      trackNumber: song.trackNumber,
    );

    ListTile actionTile(IconData icon, String title, VoidCallback action) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          onTap: () {
            Navigator.pop(context);
            action();
          },
        );

    showAriamiSheet<void>(
      context: context,
      header: AriamiSheetHeader(
        title: entry.title,
        subtitle: entry.artist,
        leading: SongArtwork(song: songModel),
      ),
      items: [
        actionTile(Icons.play_arrow, 'Play', () => onPlay?.call()),
        SongLikeMenuItem(song: songModel),
        actionTile(Icons.skip_next, 'Play Next', () => onPlayNext?.call()),
        actionTile(Icons.queue_music, 'Add to End of Queue', () => onAddToQueue?.call()),
        actionTile(Icons.playlist_add, 'Add to Playlist', () {
          if (!context.mounted) return;
          AddToPlaylistScreen.showForSong(
            context,
            song.id,
            albumId: resolvedAlbumId,
            title: entry.title,
            artist: entry.artist,
            duration: song.duration.inSeconds,
          );
        }),
        if (resolvedAlbumId != null && resolvedAlbumId.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.album_outlined),
            title: const Text('Show in album'),
            onTap: () {
              final nav = Navigator.of(context);
              nav.pop();
              if (!context.mounted) return;
              final albumModel = album ??
                  AlbumModel(
                    id: resolvedAlbumId,
                    title: entry.album ?? 'Unknown Album',
                    artist: _RecentEntry._firstNonEmpty(song.albumArtist, entry.artist) ?? entry.artist,
                    songCount: 0,
                    duration: 0,
                  );
              nav.push(MaterialPageRoute(builder: (_) => AlbumDetailScreen(album: albumModel)));
            },
          ),
      ],
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.08), shape: BoxShape.circle),
              child: Icon(Icons.history_toggle_off_rounded, size: 48, color: cs.primary),
            ),
            const SizedBox(height: 20),
            const Text('Nothing played yet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              'Songs appear here after they count as a play in Listening Stats.',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
