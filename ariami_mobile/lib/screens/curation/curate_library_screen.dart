import 'dart:async';

import 'package:ariami_core/models/library_curation.dart';
import 'package:ariami_core/models/library_curation_picker.dart';
import 'package:ariami_core/services/playlists/created_playlist_id.dart';
import 'package:ariami_core/services/search/search.dart';
import 'package:ariami_core/services/stats/credited_artist_splitter.dart';
import 'package:flutter/material.dart';

import '../../models/api_models.dart';
import '../../services/api/connection_service.dart';
import '../../services/artist_image_service.dart';
import '../../services/curation/library_curation_service.dart';
import '../../services/playlist_service.dart';
import '../../utils/constants.dart';
import '../../widgets/common/song_artwork.dart';
import '../main/library/library_controller.dart';
import 'widgets/alphabet_scrubber.dart';
import 'widgets/artist_detail_sheet.dart';
import 'widgets/curation_mode_sheet.dart';
import 'widgets/curation_rows.dart';

Future<void> showMobileCurationOnboardingSheet(BuildContext context) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) {
      final colors = sheetContext.colors;
      Widget choiceCard(IconData icon, String title, String subtitle, String value) => Material(
            color: colors.surfaceHigh,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.panelRadius),
              side: BorderSide(color: colors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              leading: Icon(icon, color: colors.textPrimary, size: 22),
              trailing: Icon(Icons.chevron_right_rounded, color: colors.textSecondary),
              title: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: colors.textPrimary)),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(subtitle, style: TextStyle(fontSize: 12.5, color: colors.textSecondary, height: 1.35)),
              ),
              onTap: () => Navigator.of(sheetContext).pop(value),
            ),
          );

      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.library_music_rounded, color: colors.textPrimary, size: 26),
                const SizedBox(width: 12),
                Expanded(child: Text('Set Up Your Library', style: AppTheme.heading(22, color: colors.textPrimary))),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Choose how your personal library starts on this server. You can '
              'change this anytime from Library Options or Settings.',
              style: TextStyle(fontSize: 13.5, color: colors.textSecondary, height: 1.35),
            ),
            const SizedBox(height: 18),
            choiceCard(
              Icons.all_inclusive_rounded,
              'Include Everything',
              'Show the full server catalog and new music automatically. You can still exclude individual artists or albums.',
              'full',
            ),
            const SizedBox(height: 12),
            choiceCard(
              Icons.tune_rounded,
              'Pick My Artists & Albums',
              'Start clean and choose the specific artists, albums, server playlists, and songs you want in your library.',
              'curate',
            ),
          ],
        ),
      );
    },
  );

  if (!context.mounted) return;
  if (choice == 'full') {
    try {
      await LibraryCurationService().completeOnboardingFull();
    } catch (_) {}
  } else if (choice == 'curate') {
    await CurateLibraryScreen.open(context, initialModeOverride: LibraryCurationMode.curated);
  }
}

enum _CurateTab { artists, albums, playlists, songs }

enum _CurationStatusFilter { all, included, excluded }

enum _OverflowMenuAction { includeAll, clearAll }

extension on AlbumModel {
  String? get trimmedCoverArt {
    final s = coverArt?.trim();
    return (s != null && s.isNotEmpty) ? s : null;
  }

  CurationCatalogAlbum toCatalogAlbum() =>
      CurationCatalogAlbum(id: id, title: title, artist: artist, songCount: songCount);
}

class CurateLibraryScreen extends StatefulWidget {
  const CurateLibraryScreen({super.key, this.initialModeOverride});

  final LibraryCurationMode? initialModeOverride;

  static Future<bool?> open(BuildContext context, {LibraryCurationMode? initialModeOverride}) =>
      Navigator.of(context, rootNavigator: true).push<bool>(
        MaterialPageRoute(builder: (_) => CurateLibraryScreen(initialModeOverride: initialModeOverride)),
      );

  @override
  State<CurateLibraryScreen> createState() => _CurateLibraryScreenState();
}

class _CurateLibraryScreenState extends State<CurateLibraryScreen> with SingleTickerProviderStateMixin {
  final _library = LibraryController();
  final _curationService = LibraryCurationService();
  final _searchController = TextEditingController();
  late final TabController _tabController;

  late CurationDraft _draft;
  String _initialSnapshot = '';

  List<CurationArtistGroup> _artistGroups = const [];
  List<AlbumModel> _albumsSorted = const [];
  List<CurationCatalogPlaylist> _playlistsSorted = const [];
  List<SongModel> _allSongsSorted = const [];

  Map<String, AlbumModel> _albumsById = const {};
  Map<String, List<CurationCatalogSong>> _songsByAlbum = const {};
  Map<String, List<String>> _playlistAlbumIdsById = const {};
  Map<String, ({String? albumId, String? songId})> _artistFallbackByKey = const {};

  _CurateTab _tab = _CurateTab.artists;
  _CurationStatusFilter _statusFilter = _CurationStatusFilter.all;
  String? _selectedArtistKey;
  bool _isLoading = true;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _CurateTab.values.length, vsync: this)..addListener(_onTabChanged);
    _searchController.addListener(() {
      if (mounted) setState(() {});
    });
    unawaited(_loadData());
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_onTabChanged)
      ..dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    final next = _CurateTab.values[_tabController.index];
    if (next != _tab) setState(() => _tab = next);
  }

  static int _cmpLower(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await _curationService.loadFromServer();
      if (!_library.hasRawCatalog) await _library.refreshLibrary();
      if (ConnectionService().isConnected) {
        unawaited(ArtistImageService().loadArtistImages());
        unawaited(PlaylistService().loadServerPlaylistEdits());
      }

      final albumsById = {for (final a in _library.rawAlbums) a.id: a};
      final albumsSorted = [..._library.rawAlbums]..sort((a, b) => _cmpLower(a.title, b.title));
      final songAlbumIdById = <String, String>{};
      final groupedSongs = <String, List<CurationCatalogSong>>{};
      final standalone = <CurationCatalogSong>[];
      for (final song in _library.rawSongs) {
        final albumId = song.albumId?.trim();
        final mapped = _toCatalogSong(song, albumsById: albumsById);
        if (albumId == null || albumId.isEmpty) {
          standalone.add(mapped);
        } else {
          songAlbumIdById[song.id] = song.albumId!;
          groupedSongs.putIfAbsent(song.albumId!, () => []).add(mapped);
        }
      }
      for (final tracks in groupedSongs.values) {
        tracks.sort((a, b) => (a.trackNumber ?? 0).compareTo(b.trackNumber ?? 0));
      }

      final edits = PlaylistService().serverPlaylistEdits;
      final playlistAlbumIdsById = <String, List<String>>{};
      final playlistsSorted = _library.rawServerPlaylists
          .where((p) => !isAccountOwnedPlaylistId(p.id))
          .map((p) {
        final edit = edits[p.id];
        final songIds = edit?.songIds ?? p.songIds;
        final artworkIds = <String>[];
        final seen = <String>{};
        for (final songId in songIds) {
          final albumId = songAlbumIdById[songId];
          final hasArt = albumId != null && albumsById[albumId]?.trimmedCoverArt != null;
          final primary = hasArt ? 'a:$albumId' : 's:$songId';
          if (seen.add(primary)) {
            artworkIds.add(hasArt ? '$primary|s:$songId' : primary);
            if (artworkIds.length == 4) break;
          }
        }
        playlistAlbumIdsById[p.id] = artworkIds;
        final customName = edit?.name?.trim();
        return CurationCatalogPlaylist(
          id: p.id,
          name: (customName != null && customName.isNotEmpty) ? customName : p.name,
          songCount: songIds.length,
        );
      }).toList()
        ..sort((a, b) => _cmpLower(a.name, b.name));

      final allSongsSorted = [..._library.rawSongs]..sort((a, b) => _cmpLower(a.title, b.title));
      final curation = widget.initialModeOverride == null
          ? _curationService.curation
          : _curationService.curation.copyWith(mode: widget.initialModeOverride);
      final draft = CurationDraft.fromCuration(curation);
      final groups = CurationDraft.buildArtistGroups(
        albums: [for (final a in _library.rawAlbums) a.toCatalogAlbum()],
        standaloneSongs: standalone,
      );
      final fallbackByKey = _buildArtistFallbacks(
        groups: groups,
        allSongs: allSongsSorted,
        groupedSongs: groupedSongs,
        albumsById: albumsById,
      );

      if (!mounted) return;
      setState(() {
        _draft = draft;
        _initialSnapshot = _snapshotFor(draft);
        _artistGroups = groups;
        _albumsSorted = albumsSorted;
        _playlistsSorted = playlistsSorted;
        _allSongsSorted = allSongsSorted;
        _albumsById = albumsById;
        _songsByAlbum = groupedSongs;
        _playlistAlbumIdsById = playlistAlbumIdsById;
        _artistFallbackByKey = fallbackByKey;
        _selectedArtistKey = groups.firstOrNull?.key;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Failed to load server catalog: $e';
      });
    }
  }

  Map<String, ({String? albumId, String? songId})> _buildArtistFallbacks({
    required List<CurationArtistGroup> groups,
    required List<SongModel> allSongs,
    required Map<String, List<CurationCatalogSong>> groupedSongs,
    required Map<String, AlbumModel> albumsById,
  }) {
    final splitter = CreditedArtistSplitter();
    final songByKey = <String, String>{};
    final albumByKey = <String, String>{};
    final artAlbumByKey = <String, String>{};
    void index(String key, SongModel song) {
      if (key.isEmpty) return;
      songByKey.putIfAbsent(key, () => song.id);
      final albumId = song.albumId?.trim();
      if (albumId != null && albumId.isNotEmpty) {
        albumByKey.putIfAbsent(key, () => albumId);
        if (albumsById[albumId]?.trimmedCoverArt != null) artAlbumByKey.putIfAbsent(key, () => albumId);
      }
    }

    for (final song in allSongs) {
      index(normalizeArtistKey(song.artist), song);
      for (final credit in splitter.split(song.artist)) {
        index(credit.key, song);
      }
    }
    return {
      for (final g in groups)
        g.key: (
          albumId: g.albums.where((a) => albumsById[a.id]?.trimmedCoverArt != null).firstOrNull?.id ??
              artAlbumByKey[g.key] ??
              g.albums.firstOrNull?.id ??
              albumByKey[g.key],
          songId: g.standaloneSongs.firstOrNull?.id ??
              g.albums
                  .expand((a) => groupedSongs[a.id] ?? const <CurationCatalogSong>[])
                  .map((s) => s.id)
                  .where((id) => id.isNotEmpty)
                  .firstOrNull ??
              songByKey[g.key],
        ),
    };
  }

  CurationCatalogSong _toCatalogSong(SongModel s, {Map<String, AlbumModel>? albumsById}) => CurationCatalogSong(
        id: s.id,
        title: s.title,
        artist: s.artist,
        albumId: s.albumId,
        albumTitle: s.albumId == null ? null : (albumsById ?? _albumsById)[s.albumId!]?.title,
        durationSeconds: s.duration,
        trackNumber: s.trackNumber,
      );

  String _snapshotFor(CurationDraft d) => [
        d.mode.wireName,
        for (final set in [
          d.includedArtists, d.excludedArtists, d.includedAlbums, d.excludedAlbums,
          d.includedSongs, d.excludedSongs, d.includedPlaylists, d.excludedPlaylists,
        ])
          (set.toList()..sort()).join('\u0000'),
      ].join('|');

  bool get _hasUnsavedChanges => !_isLoading && _error == null && _snapshotFor(_draft) != _initialSnapshot;

  Future<void> _handleBackPressed() async {
    if (_hasUnsavedChanges) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard changes?'),
          content: const Text('You have unsaved library curation changes. Leave without saving?'),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep editing')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Discard')),
          ],
        ),
      );
      if (discard != true) return;
    }
    if (mounted) Navigator.of(context).pop(false);
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await _curationService.saveCuration(mode: _draft.mode, rules: _draft.toRules(), onboardingCompleted: true);
      if (!mounted) return;
      _initialSnapshot = _snapshotFor(_draft);
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save library: $e')));
    }
  }

  Future<void> _openModeSheet() async {
    final next = await showCurationModeSheet(context, currentMode: _draft.mode);
    if (mounted && next != null && next != _draft.mode) setState(() => _draft.mode = next);
  }

  String get _query => _searchController.text.trim().toLowerCase();

  bool _matchesStatus(bool included) => switch (_statusFilter) {
        _CurationStatusFilter.all => true,
        _CurationStatusFilter.included => included,
        _CurationStatusFilter.excluded => !included,
      };

  String? _albumArtist(String? albumId) => albumId == null ? null : _albumsById[albumId]?.artist;

  bool _isAlbumIncluded(AlbumModel a) => _draft.filter.isAlbumIncluded(albumId: a.id, artist: a.artist);

  bool _isSongIncluded(SongModel s) => _draft.filter.isSongIncluded(
        songId: s.id,
        artist: s.artist,
        albumId: s.albumId,
        albumArtist: _albumArtist(s.albumId),
      );

  void _toggleSongModel(SongModel s) =>
      _draft.toggleSong(_toCatalogSong(s), albumArtist: _albumArtist(s.albumId));

  CurationArtistSelectionState _albumState(AlbumModel album, int includedTracks, int totalTracks) {
    final included = _isAlbumIncluded(album);
    if (totalTracks == 0) return curationBoolState(included);
    if (includedTracks == 0) return CurationArtistSelectionState.none;
    return (includedTracks == totalTracks && included)
        ? CurationArtistSelectionState.all
        : CurationArtistSelectionState.partial;
  }

  int _includedTracksCount(AlbumModel album) {
    final tracks = _songsByAlbum[album.id];
    if (tracks == null || tracks.isEmpty) return 0;
    final filter = _draft.filter;
    return tracks
        .where((s) => filter.isSongIncluded(songId: s.id, artist: s.artist, albumId: album.id, albumArtist: album.artist))
        .length;
  }

  List<CurationArtistGroup> get _filteredArtists {
    final q = _query;
    return _artistGroups
        .where((g) =>
            _matchesStatus(_draft.artistCheckboxState(g) != CurationArtistSelectionState.none) &&
            (q.isEmpty ||
                g.displayName.toLowerCase().contains(q) ||
                g.albums.any((a) => a.title.toLowerCase().contains(q)) ||
                g.standaloneSongs.any((s) => s.title.toLowerCase().contains(q))))
        .toList(growable: false);
  }

  List<AlbumModel> get _filteredAlbums {
    final q = _query;
    return _albumsSorted
        .where((a) => _matchesStatus(_isAlbumIncluded(a)) && (q.isEmpty || a.title.toLowerCase().contains(q) || a.artist.toLowerCase().contains(q)))
        .toList(growable: false);
  }

  List<CurationCatalogPlaylist> get _filteredPlaylists {
    final q = _query;
    final filter = _draft.filter;
    return _playlistsSorted
        .where((p) => _matchesStatus(filter.isServerPlaylistIncluded(p.id)) && (q.isEmpty || p.name.toLowerCase().contains(q)))
        .toList(growable: false);
  }

  List<SongModel> get _filteredSongs {
    final raw = _searchController.text.trim();
    final parsed = raw.isEmpty ? null : SearchQuery.parse(raw);
    final base = (parsed == null || parsed.isEmpty)
        ? _allSongsSorted
        : LibrarySearchEngine.rank<SongModel>(
            parsed,
            _allSongsSorted,
            (s) => [
              SearchField(s.title, isPrimary: true),
              SearchField(s.artist),
              if (s.albumId != null && _albumsById[s.albumId!] != null) SearchField(_albumsById[s.albumId!]!.title),
            ],
            limit: 500,
          );
    return _statusFilter == _CurationStatusFilter.all
        ? base
        : base.where((s) => _matchesStatus(_isSongIncluded(s))).toList(growable: false);
  }

  ({int count, bool allSelected}) _batchOf<T>(List<T> items, bool Function(T) isAll) =>
      (count: items.length, allSelected: items.isNotEmpty && items.every(isAll));

  ({int count, bool allSelected}) _visibleBatchInfo() => switch (_tab) {
        _CurateTab.artists =>
          _batchOf(_filteredArtists, (g) => _draft.artistCheckboxState(g) == CurationArtistSelectionState.all),
        _CurateTab.albums => _batchOf(_filteredAlbums, _isAlbumIncluded),
        _CurateTab.playlists => _batchOf(_filteredPlaylists, (p) => _draft.filter.isServerPlaylistIncluded(p.id)),
        _CurateTab.songs => _batchOf(_filteredSongs, _isSongIncluded),
      };

  void _applyBatchToggle(bool select) => setState(() {
        void sync<T>(Iterable<T> items, bool Function(T) isOn, void Function(T) toggle) {
          for (final item in items) {
            if (isOn(item) != select) toggle(item);
          }
        }

        switch (_tab) {
          case _CurateTab.artists:
            for (final g in _filteredArtists) {
              final s = _draft.artistCheckboxState(g);
              if (select && s != CurationArtistSelectionState.all) {
                _draft.toggleArtistWhole(g);
              } else if (!select && s != CurationArtistSelectionState.none) {
                if (s == CurationArtistSelectionState.partial) _draft.toggleArtistWhole(g);
                _draft.toggleArtistWhole(g);
              }
            }
          case _CurateTab.albums:
            sync(_filteredAlbums, _isAlbumIncluded, (a) => _draft.toggleAlbum(a.toCatalogAlbum()));
          case _CurateTab.playlists:
            final filter = _draft.filter;
            sync(_filteredPlaylists, (p) => filter.isServerPlaylistIncluded(p.id), (p) => _draft.togglePlaylist(p.id));
          case _CurateTab.songs:
            sync(_filteredSongs, _isSongIncluded, _toggleSongModel);
        }
      });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleBackPressed());
      },
      child: Scaffold(
        appBar: AppBar(
          centerTitle: false,
          leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18), onPressed: _handleBackPressed),
          titleSpacing: 0,
          title: Text('Curate My Library', style: AppTheme.heading(20, color: colors.textPrimary)),
          actions: _isLoading || _error != null ? null : _buildAppBarActions(colors),
        ),
        body: DecoratedBox(
          decoration: BoxDecoration(gradient: colors.groundGradient),
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? _buildCenteredMessage(_error!, action: FilledButton(onPressed: _loadData, child: const Text('Retry')))
                  : Column(
                      children: [
                        _buildTabStrip(colors),
                        _buildSearchAndFilterBar(colors),
                        Expanded(
                          child: switch (_tab) {
                            _CurateTab.artists => _buildArtistsTab(),
                            _CurateTab.albums => _buildAlbumsTab(),
                            _CurateTab.playlists => _buildPlaylistsTab(),
                            _CurateTab.songs => _buildSongsTab(),
                          },
                        ),
                        _buildFooter(colors),
                      ],
                    ),
        ),
      ),
    );
  }

  List<Widget> _buildAppBarActions(PlayerColors colors) {
    final isFull = _draft.mode == LibraryCurationMode.full;
    return [
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: _CurationPill(
          onTap: _openModeSheet,
          backgroundColor: colors.surfaceHigh,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(isFull ? Icons.all_inclusive_rounded : Icons.tune_rounded, size: 14, color: colors.textPrimary),
              const SizedBox(width: 6),
              Text(isFull ? 'Include All' : 'Curated', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: colors.textPrimary)),
              const SizedBox(width: 2),
              Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: colors.textSecondary),
            ],
          ),
        ),
      ),
      PopupMenuButton<_OverflowMenuAction>(
        icon: Icon(Icons.more_horiz_rounded, color: colors.textPrimary),
        tooltip: 'Catalog actions',
        onSelected: (action) => setState(() => switch (action) {
              _OverflowMenuAction.includeAll => _draft.selectAll(),
              _OverflowMenuAction.clearAll => _draft.clearAll(),
            }),
        itemBuilder: (_) => const [
          PopupMenuItem(value: _OverflowMenuAction.includeAll, child: Text('Include entire catalog')),
          PopupMenuItem(value: _OverflowMenuAction.clearAll, child: Text('Clear all selections')),
        ],
      ),
    ];
  }

  Widget _buildTabStrip(PlayerColors colors) {
    const baseStyle = TextStyle(fontFamily: AppTheme.bodyFamily, fontSize: 13.5, fontFeatures: AppTheme.tabular);
    return Container(
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: colors.border))),
      child: TabBar(
        controller: _tabController,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        dividerColor: Colors.transparent,
        indicatorColor: colors.textPrimary,
        indicatorWeight: 2,
        labelColor: colors.textPrimary,
        unselectedLabelColor: colors.textSecondary,
        labelPadding: const EdgeInsets.symmetric(horizontal: 14),
        labelStyle: baseStyle.copyWith(fontWeight: FontWeight.w600),
        unselectedLabelStyle: baseStyle.copyWith(fontWeight: FontWeight.w500),
        tabs: [
          Tab(height: 40, text: 'Artists ${_artistGroups.length}'),
          Tab(height: 40, text: 'Albums ${_albumsSorted.length}'),
          Tab(height: 40, text: 'Playlists ${_playlistsSorted.length}'),
          Tab(height: 40, text: 'Songs ${_allSongsSorted.length}'),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilterBar(PlayerColors colors) {
    final isCurated = _draft.mode == LibraryCurationMode.curated;
    final batch = _visibleBatchInfo();
    final filters = [
      (_CurationStatusFilter.all, 'All'),
      (_CurationStatusFilter.included, isCurated ? 'Selected' : 'Included'),
      (_CurationStatusFilter.excluded, isCurated ? 'Not selected' : 'Excluded'),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: Column(
        children: [
          SizedBox(
            height: 40,
            child: TextField(
              controller: _searchController,
              style: TextStyle(fontSize: 14, color: colors.textPrimary),
              decoration: InputDecoration(
                hintText: switch (_tab) {
                  _CurateTab.artists => 'Search artists, albums, or singles...',
                  _CurateTab.albums => 'Search albums or artists...',
                  _CurateTab.playlists => 'Search server playlists...',
                  _CurateTab.songs => 'Search all server songs...',
                },
                hintStyle: TextStyle(fontSize: 13.5, color: colors.textSecondary),
                prefixIcon: Icon(Icons.search_rounded, size: 18, color: colors.textSecondary),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(icon: const Icon(Icons.clear_rounded, size: 18), onPressed: _searchController.clear)
                    : null,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 30,
            child: Row(
              children: [
                Expanded(
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: filters.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final (filter, label) = filters[i];
                      final selected = _statusFilter == filter;
                      return _CurationPill(
                        onTap: () => setState(() => _statusFilter = filter),
                        backgroundColor: selected ? colors.textPrimary : colors.surfaceHigh,
                        borderColor: selected ? colors.textPrimary : colors.border,
                        child: Text(
                          label,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: selected ? colors.base : colors.textPrimary),
                        ),
                      );
                    },
                  ),
                ),
                if (batch.count > 0) ...[
                  const SizedBox(width: 8),
                  _CurationPill(
                    onTap: () => _applyBatchToggle(!batch.allSelected),
                    child: Text(
                      batch.allSelected
                          ? (isCurated ? 'Deselect ${batch.count}' : 'Exclude ${batch.count}')
                          : 'Select ${batch.count}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: colors.textPrimary, fontFeatures: AppTheme.tabular),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(PlayerColors colors) => Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(color: colors.band, border: Border(top: BorderSide(color: colors.border))),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _buildSummaryLine(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: colors.textSecondary, fontFeatures: AppTheme.tabular),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: colors.base))
                    : const Text('Save Library'),
              ),
            ],
          ),
        ),
      );

  String _buildSummaryLine() {
    if (_draft.mode == LibraryCurationMode.full) {
      final excluded = _draft.toRules().where((r) => r.action == CurationRuleAction.exclude).length;
      return excluded == 0 ? 'Include Everything · Full server catalog' : 'Include Everything · $excluded excluded';
    }
    final filter = _draft.filter;
    final artists = _artistGroups.where((g) => _draft.artistCheckboxState(g) == CurationArtistSelectionState.all).length;
    final albums = _albumsById.values.where(_isAlbumIncluded).length;
    final playlists = _playlistsSorted.where((p) => filter.isServerPlaylistIncluded(p.id)).length;
    return '$artists artists · $albums albums · $playlists playlists';
  }

  Widget _buildCenteredMessage(String message, {Widget? action}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center, style: TextStyle(color: context.colors.textSecondary)),
              if (action != null) ...[const SizedBox(height: 12), action],
            ],
          ),
        ),
      );

  Widget _buildEmpty(String emptyMessage) {
    final hasFilters = _query.isNotEmpty || _statusFilter != _CurationStatusFilter.all;
    return _buildCenteredMessage(
      hasFilters ? 'No items match your current filters.' : emptyMessage,
      action: hasFilters
          ? OutlinedButton(
              onPressed: () {
                _searchController.clear();
                setState(() => _statusFilter = _CurationStatusFilter.all);
              },
              child: const Text('Reset filters'),
            )
          : null,
    );
  }

  Widget _buildScrubberTab<T>({
    required List<T> items,
    required String emptyMessage,
    required String Function(T) labelOf,
    required Widget Function(BuildContext, T, int) itemBuilder,
    bool showSectionHeaders = true,
  }) =>
      items.isEmpty
          ? _buildEmpty(emptyMessage)
          : AlphabetScrubberList<T>(
              items: items,
              labelOf: labelOf,
              itemExtent: kCurationRowHeight,
              showScrubber: _query.isEmpty && items.length >= 12,
              showSectionHeaders: showSectionHeaders && _query.isEmpty,
              itemBuilder: itemBuilder,
            );

  Widget _buildArtistsTab() {
    final artists = _filteredArtists;
    if (artists.isEmpty) return _buildEmpty('No artists found on server.');
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 600;
        final selectedGroup =
            wide ? (artists.where((g) => g.key == _selectedArtistKey).firstOrNull ?? artists.first) : null;
        final list = _buildScrubberTab<CurationArtistGroup>(
          items: artists,
          emptyMessage: 'No artists found on server.',
          labelOf: (g) => g.displayName,
          itemBuilder: (_, g, __) => _buildArtistRow(g, isWide: wide, selected: wide && g.key == selectedGroup!.key),
        );
        if (!wide) return list;
        return Row(
          children: [
            SizedBox(width: 300, child: list),
            VerticalDivider(width: 1, color: context.colors.border),
            Expanded(
              child: ArtistCurationDetailPane(
                group: selectedGroup!,
                draft: _draft,
                songsByAlbum: _songsByAlbum,
                albumsById: _albumsById,
                onChanged: () => setState(() {}),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildArtistRow(CurationArtistGroup group, {required bool isWide, bool selected = false}) {
    final fallback = _artistFallbackByKey[group.key];
    final fallbackAlbumId = fallback?.albumId;
    final includedCount = _draft.includedItemCountForArtist(group);
    final parts = [
      if (group.albums.isNotEmpty) curationCountLabel(group.albums.length, 'album'),
      if (group.standaloneSongs.isNotEmpty) curationCountLabel(group.standaloneSongs.length, 'single'),
      if (group.totalItems > 0) '$includedCount/${group.totalItems} included',
    ];
    return CurationRowTile(
      highlighted: selected,
      leading: CurationArtistArtwork(
        artistName: group.displayName,
        fallbackAlbumId: fallbackAlbumId,
        fallbackAlbumCoverArt: fallbackAlbumId == null ? null : _albumsById[fallbackAlbumId]?.trimmedCoverArt,
        fallbackSongId: fallback?.songId,
      ),
      title: group.displayName,
      subtitle: parts.join(' · '),
      selectionState: _draft.artistCheckboxState(group),
      onToggle: () => setState(() => _draft.toggleArtistWhole(group)),
      onTap: isWide
          ? () => setState(() => _selectedArtistKey = group.key)
          : () => showArtistCurationSheet(
                context,
                group: group,
                draft: _draft,
                songsByAlbum: _songsByAlbum,
                albumsById: _albumsById,
                fallbackAlbumId: fallback?.albumId,
                fallbackSongId: fallback?.songId,
                onChanged: () {
                  if (mounted) setState(() {});
                },
              ),
      extraTrailing: isWide
          ? null
          : Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Icon(Icons.chevron_right_rounded, size: 20, color: context.colors.textSecondary),
            ),
    );
  }

  Widget _buildAlbumsTab() => _buildScrubberTab<AlbumModel>(
        items: _filteredAlbums,
        emptyMessage: 'No albums found on server.',
        labelOf: (a) => a.title,
        itemBuilder: (context, album, _) {
          final tracks = _songsByAlbum[album.id] ?? const [];
          final includedTracks = _includedTracksCount(album);
          final state = _albumState(album, includedTracks, tracks.length);
          final trackLabel = tracks.isNotEmpty && state == CurationArtistSelectionState.partial
              ? '$includedTracks/${tracks.length} tracks'
              : curationCountLabel(album.songCount, 'song');
          void toggle() => setState(() => _draft.toggleAlbum(album.toCatalogAlbum()));
          return CurationRowTile(
            leading: CurationAlbumArtwork(albumId: album.id, coverArt: album.coverArt),
            title: album.title,
            subtitle: '${album.artist} · $trackLabel',
            selectionState: state,
            onTap: toggle,
            onToggle: toggle,
            extraTrailing: tracks.isEmpty
                ? null
                : IconButton(
                    icon: Icon(Icons.format_list_bulleted_rounded, size: 18, color: context.colors.textSecondary),
                    tooltip: 'Pick individual tracks',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => showAlbumTracksCurationSheet(
                      context,
                      album: album,
                      tracks: tracks,
                      draft: _draft,
                      onChanged: () {
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
          );
        },
      );

  Widget _buildPlaylistsTab() => _buildScrubberTab<CurationCatalogPlaylist>(
        items: _filteredPlaylists,
        emptyMessage: 'No server playlists found.',
        labelOf: (p) => p.name,
        showSectionHeaders: false,
        itemBuilder: (_, playlist, __) {
          void toggle() => setState(() => _draft.togglePlaylist(playlist.id));
          return CurationRowTile(
            leading: CurationPlaylistArtwork(playlist: playlist, albumIds: _playlistAlbumIdsById[playlist.id] ?? const []),
            title: playlist.name,
            subtitle: curationCountLabel(playlist.songCount, 'song'),
            selectionState: curationBoolState(_draft.filter.isServerPlaylistIncluded(playlist.id)),
            onTap: toggle,
            onToggle: toggle,
          );
        },
      );

  Widget _buildSongsTab() => _buildScrubberTab<SongModel>(
        items: _filteredSongs,
        emptyMessage: 'No songs found on server.',
        labelOf: (s) => s.title,
        itemBuilder: (_, song, __) {
          final albumTitle = song.albumId == null ? null : _albumsById[song.albumId!]?.title;
          void toggle() => setState(() => _toggleSongModel(song));
          return CurationRowTile(
            leading: SongArtwork(song: song, size: 44, borderRadius: BorderRadius.circular(AppTheme.coverRadius)),
            title: song.title,
            subtitle: albumTitle != null && albumTitle.isNotEmpty ? '${song.artist} · $albumTitle' : song.artist,
            selectionState: curationBoolState(_isSongIncluded(song)),
            onTap: toggle,
            onToggle: toggle,
          );
        },
      );
}

class _CurationPill extends StatelessWidget {
  const _CurationPill({
    required this.onTap,
    required this.child,
    this.backgroundColor = Colors.transparent,
    this.borderColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 10),
  });

  final VoidCallback onTap;
  final Widget child;
  final Color backgroundColor;
  final Color? borderColor;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(AppTheme.tileRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.tileRadius),
          onTap: onTap,
          child: Container(
            padding: padding,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.tileRadius),
              border: Border.all(color: borderColor ?? context.colors.border),
            ),
            child: child,
          ),
        ),
      );
}
