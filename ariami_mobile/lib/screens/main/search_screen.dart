import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'library/library_controller.dart';
import '../../models/api_models.dart';
import '../../models/download_task.dart';
import '../../models/websocket_models.dart';
import '../../services/api/connection_service.dart';
import '../../services/curation/library_curation_service.dart';
import '../../services/download/download_manager.dart';
import '../../services/library/library_read_facade.dart';
import '../../services/offline/offline_playback_service.dart';
import '../../services/playback_manager.dart';
import '../../services/playlist_service.dart';
import '../../services/search_service.dart';
import '../../services/settings/search_settings_service.dart';
import '../../utils/constants.dart';
import '../../utils/download_state_watcher.dart';
import '../../utils/downloaded_album_metadata.dart';
import '../../utils/responsive.dart';
import '../../utils/song_from_model.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/common/queue_action_confirmation.dart';
import '../../widgets/search/search_result_album_item.dart';
import '../../widgets/search/search_result_playlist_item.dart';
import '../../widgets/search/search_result_song_item.dart';
import '../playlist/widgets/error_state.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    this.focusOnOpen,
    this.reselectionRequests,
    @visibleForTesting this.libraryBundleLoaderForTest,
  });

  final bool? focusOnOpen;
  final ValueListenable<int>? reselectionRequests;
  final Future<LibraryReadBundle> Function()? libraryBundleLoaderForTest;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _connection = ConnectionService();
  final _library = LibraryController();
  final _search = SearchService();
  final _offline = OfflinePlaybackService();
  final _downloads = DownloadManager();
  final _playlists = PlaylistService();
  final _curation = LibraryCurationService();
  final _settings = SearchSettingsService();
  final _debouncer = DebouncedSearch(delay: const Duration(milliseconds: 120));
  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  List<SongModel> _rawSongs = [];
  List<AlbumModel> _rawAlbums = [];
  List<SongModel> _allSongs = [];
  List<AlbumModel> _allAlbums = [];
  Map<String, AlbumModel> _albumsById = {};
  SearchResults? _results;
  List<SongModel> _recentSongs = [];
  Set<String> _recentSongIds = {};
  Set<String> _downloadedIds = {};

  bool _searchFullCatalog = false;
  bool _isLoading = false;
  bool _isOffline = false;
  String? _errorMessage;
  int _searchGen = 0;
  int _syncedLibraryRevision = -1;
  int _offlineLoadGen = 0;
  Timer? _offlineLyricsTimer;
  bool _isSyncingCatalog = false;
  Future<void>? _catalogSyncInFlight;
  StreamSubscription<OfflineMode>? _offlineSub;
  StreamSubscription<WsMessage>? _wsSub;
  late final DownloadStateWatcher _downloadWatcher;

  @override
  void initState() {
    super.initState();
    _isOffline = _offline.isOfflineModeEnabled;
    _downloadedIds = DownloadStateWatcher.completedSongIds(_downloads.queue);
    _downloadWatcher = DownloadStateWatcher(onChanged: _onDownloadsChanged)
      ..start(emitInitial: false);
    _settings
      ..initialize()
      ..addListener(_onSettingsChanged);

    if (widget.libraryBundleLoaderForTest == null) {
      _library.addListener(_onLibraryControllerChanged);
    }
    _playlists.addListener(_onPlaylistsChanged);
    _curation.addListener(_onCurationChanged);
    _controller.addListener(_onSearchChanged);
    _focusNode.addListener(_onFocusChanged);
    widget.reselectionRequests?.addListener(_onTabReselected);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.focusOnOpen ?? _settings.isSpotifyMode) {
        _focusNode.requestFocus();
      }
      _startCatalogLoad();
      unawaited(_loadRecentSongs());
      unawaited(_playlists.loadPlaylists());
    });

    _offlineSub = _offline.offlineModeStream.listen((_) {
      final wasOffline = _isOffline;
      setState(() => _isOffline = _offline.isOfflineModeEnabled);
      if (wasOffline != _isOffline) {
        _offlineLyricsTimer?.cancel();
        _offlineLoadGen++;
        _startCatalogLoad();
        _refreshDownloadedIds();
      }
    });
    _wsSub = _connection.webSocketMessages.listen((msg) {
      final shouldReload = msg.type == WsMessageType.libraryUpdated ||
          (msg.type == WsMessageType.syncTokenAdvanced &&
              (widget.libraryBundleLoaderForTest != null ||
                  !_library.isInitialized));
      if (shouldReload &&
          mounted &&
          !_isLoading &&
          !_offline.isOfflineModeEnabled) {
        unawaited(_loadLibrary());
      }
    });
  }

  @override
  void didUpdateWidget(covariant SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reselectionRequests != widget.reselectionRequests) {
      oldWidget.reselectionRequests?.removeListener(_onTabReselected);
      widget.reselectionRequests?.addListener(_onTabReselected);
    }
  }

  @override
  void dispose() {
    _settings.removeListener(_onSettingsChanged);
    if (widget.libraryBundleLoaderForTest == null) {
      _library.removeListener(_onLibraryControllerChanged);
    }
    _offlineLyricsTimer?.cancel();
    _offlineLoadGen++;
    _downloadWatcher.dispose();
    _playlists.removeListener(_onPlaylistsChanged);
    _curation.removeListener(_onCurationChanged);
    _controller
      ..removeListener(_onSearchChanged)
      ..dispose();
    _focusNode
      ..removeListener(_onFocusChanged)
      ..dispose();
    widget.reselectionRequests?.removeListener(_onTabReselected);
    _debouncer.cancel();
    _offlineSub?.cancel();
    _wsSub?.cancel();
    unawaited(_search.dispose());
    super.dispose();
  }

  void _onSettingsChanged() {
    if (mounted) unawaited(_loadRecentSongs());
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  void _onTabReselected() {
    if (_controller.text.isNotEmpty) {
      _cancelSearch();
    } else {
      _focusNode.requestFocus();
    }
  }

  void _onDownloadsChanged(Set<String> _) {
    if (!mounted) return;
    _refreshDownloadedIds();
    if (_isOffline || _offline.isOfflineModeEnabled) _loadDownloadedSongs();
  }

  void _startCatalogLoad() {
    if (_isOffline) {
      _loadDownloadedSongs();
      return;
    }
    if (widget.libraryBundleLoaderForTest != null) {
      unawaited(_loadLibrary());
      return;
    }
    if (_seedFromController()) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = null;
        });
      }
      _syncAndRefresh();
      return;
    }
    if (_library.isInitialized) {
      if (!_library.isLoading && _library.state.errorMessage != null) {
        setState(() {
          _isLoading = false;
          _errorMessage = _library.state.errorMessage;
        });
      }
      return;
    }
    unawaited(_loadLibrary());
  }

  void _onLibraryControllerChanged() {
    if (!mounted || _isOffline || widget.libraryBundleLoaderForTest != null) {
      return;
    }
    if (_library.hasRawCatalog &&
        _library.rawCatalogRevision != _syncedLibraryRevision) {
      _seedFromController();
      setState(() {
        _isLoading = false;
        _errorMessage = null;
      });
      _syncAndRefresh();
    } else if (!_library.hasRawCatalog && !_library.isLoading) {
      if (_library.state.errorMessage != null &&
          _errorMessage != _library.state.errorMessage) {
        setState(() {
          _isLoading = false;
          _errorMessage = _library.state.errorMessage;
        });
      } else if (_controller.text.trim().isNotEmpty && _results == null) {
        unawaited(_performSearch(_controller.text));
      }
    }
  }

  bool _seedFromController() {
    if (!_library.hasRawCatalog ||
        (_library.rawSongs.isEmpty && _library.rawAlbums.isEmpty)) {
      return false;
    }
    _setRawCatalog(
      List<SongModel>.from(_library.rawSongs),
      List<AlbumModel>.from(_library.rawAlbums),
    );
    _syncedLibraryRevision = _library.rawCatalogRevision;
    return true;
  }

  void _setRawCatalog(List<SongModel> songs, List<AlbumModel> albums) {
    _rawSongs = _search.deduplicateSongs(songs);
    _rawAlbums = _search.deduplicateAlbums(albums);
    if (_curation.filter.isPassThrough) _searchFullCatalog = false;
    _applyCurationFilter();
  }

  Future<void> _syncCatalog() {
    _isSyncingCatalog = true;
    late final Future<void> future;
    future = _search.setCatalog(
      songs: _allSongs,
      albums: _allAlbums,
      playlists: _playlists.playlists,
      deduplicated: true,
    ).whenComplete(() {
      if (identical(_catalogSyncInFlight, future)) {
        _isSyncingCatalog = false;
        if (mounted && _controller.text.trim().isNotEmpty && _results == null) {
          setState(() {});
        }
      }
    });
    return _catalogSyncInFlight = future;
  }

  void _syncAndRefresh() {
    unawaited(_syncCatalog());
    final q = _controller.text.trim();
    if (q.isNotEmpty) unawaited(_performSearch(q));
  }

  Future<void> _loadLibrary() async {
    if (_offline.isOfflineModeEnabled) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
        _isOffline = true;
      });
      _loadDownloadedSongs();
      return;
    }

    try {
      if (_rawSongs.isEmpty && _rawAlbums.isEmpty) {
        setState(() {
          _isLoading = true;
          _errorMessage = null;
        });
      }
      final (songs, albums) = widget.libraryBundleLoaderForTest != null
          ? await widget.libraryBundleLoaderForTest!().then(
              (b) => (List<SongModel>.from(b.songs), List<AlbumModel>.from(b.albums)),
            )
          : await _connection.libraryReadFacade.getSearchCatalog().then(
              (c) => (List<SongModel>.from(c.songs), List<AlbumModel>.from(c.albums)),
            );
      if (!mounted) return;

      final dedupSongs = _search.deduplicateSongs(songs);
      final dedupAlbums = _search.deduplicateAlbums(albums);
      if (dedupAlbums.isEmpty && dedupSongs.isEmpty && _connection.apiClient == null) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Not connected to server';
        });
        return;
      }
      setState(() {
        _rawSongs = dedupSongs;
        _rawAlbums = dedupAlbums;
        if (_curation.filter.isPassThrough) _searchFullCatalog = false;
        _applyCurationFilter();
        _isLoading = false;
      });
      _syncAndRefresh();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load library: $e';
      });
    }
  }

  void _loadDownloadedSongs() {
    final gen = ++_offlineLoadGen;
    _offlineLyricsTimer?.cancel();
    final completed = _downloads.queue
        .where((t) => t.status == DownloadStatus.completed)
        .toList();
    final songs = [
      for (final t in completed)
        SongModel(
          id: t.songId,
          title: t.title,
          artist: t.artist,
          albumId: t.albumId,
          duration: t.duration,
          trackNumber: t.trackNumber,
          hasLyrics: _downloads.hasDownloadedLyrics(t.songId),
        ),
    ];

    final albumMap = <String, List<DownloadTask>>{};
    for (final t in completed) {
      if (t.albumId != null && t.albumName != null) {
        albumMap.putIfAbsent(t.albumId!, () => []).add(t);
      }
    }
    final albums = [
      for (final e in albumMap.entries)
        AlbumModel(
          id: e.key,
          title: e.value.first.albumName!,
          artist: resolveDownloadedAlbumArtist(e.value),
          coverArt: e.value.first.albumArt,
          songCount: e.value.length,
          duration: e.value.fold<int>(0, (s, t) => s + t.duration),
        ),
    ];

    setState(() {
      _allSongs = _search.deduplicateSongs(songs);
      _allAlbums = _search.deduplicateAlbums(albums);
      _albumsById = {for (final a in _allAlbums) a.id: a};
      _isLoading = false;
      _errorMessage = null;
    });
    _syncAndRefresh();

    final lyricTasks = [
      for (final t in completed)
        if (_downloads.hasDownloadedLyrics(t.songId)) t,
    ];
    if (lyricTasks.isNotEmpty) {
      _offlineLyricsTimer = Timer(
        const Duration(milliseconds: 350),
        () => unawaited(_hydrateDownloadedLyrics(gen, lyricTasks)),
      );
    }
  }

  Future<void> _hydrateDownloadedLyrics(
    int gen,
    List<DownloadTask> tasks,
  ) async {
    const batchSize = 16;
    final lyricsBySongId = <String, String>{};
    for (var i = 0; i < tasks.length; i += batchSize) {
      if (!mounted || !_isOffline || gen != _offlineLoadGen) return;
      final end = (i + batchSize < tasks.length) ? i + batchSize : tasks.length;
      final batch = tasks.sublist(i, end);
      await Future.wait(batch.map((t) async {
        final lyrics = await _downloads.getDownloadedLyrics(t.songId);
        final text = lyrics?.searchableText;
        if (text != null && text.isNotEmpty) {
          lyricsBySongId[t.songId] = text;
        }
      }));
      if (end < tasks.length) await Future<void>.delayed(Duration.zero);
    }
    if (!mounted ||
        !_isOffline ||
        gen != _offlineLoadGen ||
        lyricsBySongId.isEmpty) {
      return;
    }

    _allSongs = [
      for (final s in _allSongs)
        if (lyricsBySongId[s.id] case final text?)
          SongModel(
            id: s.id,
            title: s.title,
            artist: s.artist,
            genre: s.genre,
            albumId: s.albumId,
            duration: s.duration,
            trackNumber: s.trackNumber,
            hasLyrics: true,
            isInstrumental: s.isInstrumental,
            lyrics: text,
          )
        else
          s,
    ];
    _syncAndRefresh();
  }

  Future<void> _loadRecentSongs() async {
    final recent = await _search.getRecentSongs();
    if (!mounted) return;
    setState(() {
      _recentSongs = recent;
      _recentSongIds = {for (final s in recent) s.id};
    });
  }

  void _refreshDownloadedIds() => setState(() {
        _downloadedIds = {
          for (final t in _downloads.queue)
            if (t.status == DownloadStatus.completed) t.songId,
        };
      });

  void _onSearchChanged() {
    final query = _controller.text;
    if (query.isEmpty) {
      _debouncer.cancel();
      _searchGen++;
      setState(() => _results = null);
      return;
    }
    _debouncer.run(() => unawaited(_performSearch(query)));
  }

  Future<void> _performSearch(String query) async {
    final trimmed = query.trim();
    if (!mounted || trimmed != _controller.text.trim()) return;
    final gen = ++_searchGen;
    await _catalogSyncInFlight;
    if (!mounted || gen != _searchGen) return;

    final results = await _search.searchAsync(query);
    if (!mounted || gen != _searchGen || trimmed != _controller.text.trim()) return;
    setState(() => _results = results);
  }

  void _onPlaylistsChanged() {
    if (mounted) _syncAndRefresh();
  }

  void _onCurationChanged() {
    if (!mounted || _isOffline) return;
    setState(() {
      if (_curation.filter.isPassThrough) _searchFullCatalog = false;
      _applyCurationFilter();
    });
    _syncAndRefresh();
  }

  void _applyCurationFilter() {
    if (_searchFullCatalog || _isOffline || _curation.filter.isPassThrough) {
      _allSongs = _rawSongs;
      _allAlbums = _rawAlbums;
    } else {
      final filter = _curation.filter;
      final rawAlbumArtists = {for (final a in _rawAlbums) a.id: a.artist};
      _allAlbums = filter.filterAlbums(_rawAlbums, idOf: (a) => a.id, artistOf: (a) => a.artist);
      _allSongs = filter.filterSongs(
        _rawSongs,
        idOf: (s) => s.id,
        artistOf: (s) => s.artist,
        albumIdOf: (s) => s.albumId,
        albumArtistOf: (s) => s.albumId != null ? rawAlbumArtists[s.albumId!] : null,
      );
    }
    _albumsById = {for (final a in _allAlbums) a.id: a};
  }

  void _clearSearch() {
    _debouncer.cancel();
    _searchGen++;
    _controller.clear();
    setState(() => _results = null);
  }

  void _cancelSearch() {
    _clearSearch();
    _focusNode.unfocus();
  }

  Future<void> _clearRecentSongs() async {
    final cleared = _recentSongs;
    await _search.clearRecentSongs();
    await _loadRecentSongs();
    if (!mounted || cleared.isEmpty) return;
    showUndoToast(
      context,
      'Recently played cleared',
      onUndo: () async {
        await _search.restoreRecentSongs(cleared);
        await _loadRecentSongs();
      },
    );
  }

  Future<void> _removeRecentSong(SongModel song, int index) async {
    await _search.removeRecentSong(song.id);
    await _loadRecentSongs();
    if (!mounted) return;
    showUndoToast(
      context,
      '"${song.title}" removed',
      onUndo: () async {
        await _search.insertRecentSongAt(song, index);
        await _loadRecentSongs();
      },
    );
  }

  Future<void> _retryConnection() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    if (await _connection.tryRestoreConnection()) {
      await _loadLibrary();
    } else if (mounted) {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Cannot connect to the server. You are offline.';
      });
    }
  }

  bool get _showFullCatalogToggle =>
      !_isOffline &&
      _errorMessage == null &&
      _controller.text.trim().isNotEmpty &&
      !_curation.filter.isPassThrough;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: ContentWidthLimiter(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              if (_focusNode.hasFocus) _focusNode.unfocus();
            },
            child: Column(
              children: [
                _buildSearchBar(scheme),
                if (_showFullCatalogToggle) _buildFullCatalogToggle(),
                Expanded(child: _buildBody(scheme)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(ColorScheme scheme) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 50,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                  border: Border.all(color: scheme.outline.withValues(alpha: 0.1)),
                ),
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _focusNode.unfocus(),
                  onTapOutside: (_) => _focusNode.unfocus(),
                  style: const TextStyle(fontSize: 16),
                  decoration: InputDecoration(
                    hintText: _isOffline ? 'Search downloaded music...' : 'Search songs, albums & playlists',
                    hintStyle: TextStyle(color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
                    prefixIcon: Icon(Icons.search_rounded, color: scheme.onSurfaceVariant),
                    suffixIcon: _controller.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded),
                            onPressed: _clearSearch,
                            color: scheme.onSurfaceVariant,
                          )
                        : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  ),
                ),
              ),
            ),
            if (_isOffline) ...[
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.onSurface.withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.onSurface.withValues(alpha: 0.16)),
                ),
                child: Icon(Icons.wifi_off_rounded, color: scheme.onSurface, size: 20),
              ),
            ],
            if (_focusNode.hasFocus || _controller.text.isNotEmpty) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: _cancelSearch,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Cancel'),
              ),
            ],
          ],
        ),
      );

  Widget _buildFullCatalogToggle() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FilterChip(
            selected: _searchFullCatalog,
            avatar: Icon(
              _searchFullCatalog ? Icons.public_rounded : Icons.library_music_rounded,
              size: 16,
            ),
            label: const Text('Search full server catalog'),
            onSelected: (selected) {
              setState(() {
                _searchFullCatalog = selected;
                _applyCurationFilter();
              });
              _syncAndRefresh();
            },
          ),
        ),
      );

  Widget _buildBody(ColorScheme scheme) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (_isOffline && _allSongs.isEmpty) {
      return _buildStatusState(
        Icons.cloud_off_rounded,
        scheme.secondary,
        'No Downloads',
        'You haven\'t downloaded any music yet.\nConnect to the internet to download songs for offline playback.',
      );
    }
    if (_errorMessage != null) {
      return ErrorState(message: _errorMessage!, onRetry: _retryConnection, roomy: true);
    }
    return _controller.text.isNotEmpty ? _buildSearchResults(scheme) : _buildRecentSearches(scheme);
  }

  Widget _buildSearchResults(ColorScheme scheme) {
    final results = _results;
    if (results == null) {
      final waitingForCatalog = _isSyncingCatalog ||
          (!_isOffline &&
              widget.libraryBundleLoaderForTest == null &&
              _library.isInitialized &&
              _library.isLoading &&
              !_library.hasRawCatalog);
      return waitingForCatalog
          ? const Center(child: CircularProgressIndicator())
          : const SizedBox.shrink();
    }
    if (results.isEmpty) {
      return _buildStatusState(
        Icons.search_off_rounded,
        scheme.error,
        'No Results Found',
        'We couldn\'t find any matches for "${_controller.text}".\nTry checking the spelling or use different keywords.',
      );
    }

    final items = <Object?>[
      if (results.songs.isNotEmpty) ...['Songs', ...results.songs, null],
      if (results.albums.isNotEmpty) ...[
        'Albums',
        ...results.albums,
        if (results.playlists.isNotEmpty) null,
      ],
      if (results.playlists.isNotEmpty) ...['Playlists', ...results.playlists],
    ];

    return MiniPlayerScrollPaddingBuilder(
      builder: (_, bottomPadding) => ListView.builder(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(bottom: bottomPadding),
        itemCount: items.length,
        itemBuilder: (_, i) => _buildSearchItem(items[i]),
      ),
    );
  }

  Widget _buildSearchItem(Object? item) => switch (item) {
        final String title => Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.9),
              ),
            ),
          ),
        final SongModel song => _buildSearchSongItem(song),
        final AlbumModel album => _maybeWrapAddChip(
            SearchResultAlbumItem(
              album: album,
              searchQuery: _controller.text,
              onTap: () => Navigator.of(context).pushNamed('/album', arguments: album),
            ),
            _searchFullCatalog &&
                !_isOffline &&
                !_curation.filter.isAlbumIncluded(albumId: album.id, artist: album.artist),
            () => _curation.addTargetsToLibrary(albumIds: [album.id]),
          ),
        final PlaylistModel playlist => SearchResultPlaylistItem(
            key: ValueKey('search_playlist_${playlist.id}'),
            playlist: playlist,
            onTap: () => Navigator.of(context).pushNamed('/playlist', arguments: playlist.id),
          ),
        _ => const SizedBox(height: 16),
      };

  Widget _maybeWrapAddChip(Widget child, bool show, VoidCallback onAdd) => show
      ? Row(
          children: [
            Expanded(child: child),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: ActionChip(
                avatar: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add'),
                onPressed: onAdd,
              ),
            ),
          ],
        )
      : child;

  Widget _buildSongRow(
    SongModel song, {
    required Key key,
    required String query,
    required VoidCallback onTap,
    bool isRecentSearch = false,
    String? lyricSnippet,
    VoidCallback? onRemove,
  }) {
    final album = song.albumId == null ? null : _albumsById[song.albumId];
    final isDownloaded = _downloadedIds.contains(song.id);
    return SearchResultSongItem(
      key: key,
      song: song,
      searchQuery: query,
      onTap: onTap,
      albumName: album?.title,
      albumArtist: album?.artist,
      isDownloaded: isDownloaded,
      isCached: false,
      isAvailable: !_isOffline || isDownloaded,
      isInRecentSearch: isRecentSearch,
      lyricSnippet: lyricSnippet,
      onRemove: onRemove,
      showRemoveFromRecent: onRemove != null,
    );
  }

  Widget _buildSearchSongItem(SongModel song) => _maybeWrapAddChip(
        _buildSongRow(
          song,
          key: ValueKey('search_song_${song.id}'),
          query: _controller.text,
          onTap: () {
            unawaited(_search.addRecentSong(song).then((_) => _loadRecentSongs()));
            PlaybackManager().playSong(songFromModel(song));
          },
          isRecentSearch: _recentSongIds.contains(song.id),
          lyricSnippet: _results?.lyricSnippets[song.id],
        ),
        _searchFullCatalog &&
            !_isOffline &&
            !_curation.filter.isSongIncluded(
              songId: song.id,
              artist: song.artist,
              albumId: song.albumId,
              albumArtist: song.albumId == null ? null : _albumsById[song.albumId]?.artist,
            ),
        () => _curation.addTargetsToLibrary(songIds: [song.id]),
      );

  Widget _buildRecentSearches(ColorScheme scheme) {
    if (_recentSongs.isEmpty) {
      return _buildStatusState(
        Icons.search_rounded,
        scheme.primary,
        'Discover Music',
        'Search for your favorite songs, albums, and artists to start listening.',
      );
    }

    return MiniPlayerScrollPaddingBuilder(
      builder: (_, bottomPadding) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Recently Played',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: scheme.onSurface.withValues(alpha: 0.9),
                  ),
                ),
                TextButton(onPressed: _clearRecentSongs, child: const Text('Clear All')),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.only(bottom: bottomPadding),
              itemCount: _recentSongs.length,
              itemBuilder: (_, i) {
                final song = _recentSongs[i];
                return _buildSongRow(
                  song,
                  key: ValueKey('recent_song_${song.id}'),
                  query: '',
                  onTap: () => PlaybackManager().playSong(songFromModel(song)),
                  onRemove: () => _removeRecentSong(song, i),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusState(IconData icon, Color color, String title, String message) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
            child: Icon(icon, size: 64, color: color),
          ),
          const SizedBox(height: 24),
          Text(
            title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              message,
              style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
