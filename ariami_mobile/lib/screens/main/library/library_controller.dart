import 'dart:async';
import 'dart:convert';
import 'package:ariami_core/services/playlists/created_playlist_id.dart';
import 'package:ariami_core/services/stats/credited_artist_splitter.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../models/api_models.dart';
import '../../../models/download_task.dart';
import '../../../models/song.dart';
import '../../../models/websocket_models.dart';
import '../../../services/api/connection_service.dart';
import '../../../services/artist_image_service.dart';
import '../../../services/cache/cache_manager.dart';
import '../../../services/curation/library_curation_service.dart';
import '../../../services/download/download_manager.dart';
import '../../../services/library/library_artist_index.dart';
import '../../../services/library/library_genre_index.dart';
import '../../../services/library/library_pin_storage.dart';
import '../../../services/library/library_read_facade.dart';
import '../../../services/migrations/album_metadata_repair_migration.dart';
import '../../../services/offline/offline_copy_service.dart';
import '../../../services/offline/offline_manual_reconnect.dart';
import '../../../services/offline/offline_playback_service.dart';
import '../../../services/playback_manager.dart';
import '../../../services/playlist_service.dart';
import '../../../services/stats/streaming_stats_service.dart';
import '../../../utils/artwork_url.dart';
import '../../../utils/downloaded_album_metadata.dart';
import 'library_album_remap.dart';
import 'library_state.dart';

part 'library_controller_artists.dart';
part 'library_controller_loading.dart';
part 'library_controller_local_state.dart';
part 'library_controller_preferences.dart';
part 'library_controller_selection.dart';
part 'library_controller_sync.dart';

class LibraryController extends ChangeNotifier {
  static final _instance = LibraryController._internal();
  factory LibraryController() => _instance;

  final _connectionService = ConnectionService();
  final _playbackManager = PlaybackManager();
  final _playlistService = PlaylistService();
  final _offlineService = OfflinePlaybackService();
  final _offlineCopyService = OfflineCopyService();
  final _downloadManager = DownloadManager();
  final _cacheManager = CacheManager();
  final _statsService = StreamingStatsService();

  static const _viewPreferenceKey = 'library_view_grid';
  static const _albumsSectionKey = 'library_section_albums';
  static const _songsSectionKey = 'library_section_songs';
  static const _mixedModeKey = 'library_mixed_mode';
  static const _lastPlayedKey = 'library_last_played';
  static const _maxDurationRetries = 3;
  static const _durationRetryDelay = Duration(seconds: 3);

  LibraryState _state = const LibraryState();
  LibraryState get state => _state;

  List<AlbumModel> _rawOnlineAlbums = const [];
  List<SongModel> _rawOnlineSongs = const [];
  List<ServerPlaylist> _rawOnlineServerPlaylists = const [];
  LibraryGenreIndex _rawOnlineGenreIndex = LibraryGenreIndex.empty;
  bool _rawDurationsReady = true;
  String? _rawSyncWarningMessage;
  int _rawCatalogRevision = 0;

  List<AlbumModel> get rawAlbums => _rawOnlineAlbums;
  List<SongModel> get rawSongs => _rawOnlineSongs;
  List<ServerPlaylist> get rawServerPlaylists => _rawOnlineServerPlaylists;
  int get rawCatalogRevision => _rawCatalogRevision;
  bool get isInitialized => _isInitialized;
  bool get isLoading => _isLibraryLoadInFlight || _state.isLoading;
  bool get hasRawCatalog =>
      _rawOnlineAlbums.isNotEmpty ||
      _rawOnlineSongs.isNotEmpty ||
      _rawOnlineServerPlaylists.isNotEmpty;

  List<SongModel>? _artistIndexSongsRef;
  List<AlbumModel>? _artistIndexAlbumsRef;
  int? _artistIndexPlaylistRevision;
  LibraryArtistIndex _artistIndexCache = LibraryArtistIndex.empty;

  bool _isSelectionModeActive = false;
  bool get isSelectionModeActive => _isSelectionModeActive;

  final Set<String> _selectedPlaylistIds = {};
  final Set<String> _selectedAlbumIds = {};
  final Set<String> _selectedSongIds = {};
  Set<String> get selectedPlaylistIds => _selectedPlaylistIds;
  Set<String> get selectedAlbumIds => _selectedAlbumIds;
  Set<String> get selectedSongIds => _selectedSongIds;

  Set<String>? _queuedSongIdsForTest;
  bool _durationsPending = false;
  int _durationRetryCount = 0;
  String _lastCompletedDownloadsSignature = '';
  int _lastHandledSyncToken = 0;

  Timer? _durationRetryTimer;
  Timer? _downloadStateRefreshTimer;
  Timer? _cacheRefreshTimer;

  // ignore: unused_field
  StreamSubscription<OfflineMode>? _offlineSubscription;
  // ignore: unused_field
  StreamSubscription<CacheUpdateEvent>? _cacheSubscription;
  // ignore: unused_field
  StreamSubscription<bool>? _connectionSubscription;
  // ignore: unused_field
  StreamSubscription<List<DownloadTask>>? _downloadSubscription;
  // ignore: unused_field
  StreamSubscription<WsMessage>? _webSocketSubscription;

  bool _isInitialized = false;
  bool _isLibraryLoadInFlight = false;
  bool _pendingBackgroundReload = false;
  bool _pendingScrollRestore = false;
  bool _hasLoadedOnlineLibrary = false;

  @visibleForTesting
  int libraryLoadAttemptsForTest = 0;

  LibraryController._internal();

  int get totalSelectedCount =>
      _selectedPlaylistIds.length +
      _selectedAlbumIds.length +
      _selectedSongIds.length;
  BatchDownloadSummary get batchDownloadSummary =>
      _computeBatchDownloadSummary();
  bool get hasBatchItemsToDownload => !batchDownloadSummary.allSaved;

  void enterSelectionMode() => _enterSelectionMode();
  void exitSelectionMode() => _exitSelectionMode();
  void togglePlaylistSelection(String playlistId) =>
      _toggleIn(_selectedPlaylistIds, playlistId);
  void toggleAlbumSelection(String albumId) =>
      _toggleIn(_selectedAlbumIds, albumId);
  void toggleSongSelection(String songId) =>
      _toggleIn(_selectedSongIds, songId);
  void selectAllVisible() => _selectAllVisible();
  void clearSelection() => _clearSelection();
  Future<int> downloadSelectedItems() => _downloadSelectedItems();
  List<SongModel> resolveSelectedSongs() => _resolveSelectedSongsInOrder();
  List<SongModel> albumSongsFor(String albumId) => _albumSongsFor(albumId);
  List<AlbumModel> artistAlbums(String name) => _artistAlbums(name);
  List<SongModel> artistTracks(String name) => _artistTracks(name);
  List<AlbumModel> artistAppearsOn(String name) => _artistAppearsOn(name);
  List<PlaylistModel> playlistsWithArtist(String name) =>
      _playlistsWithArtist(name);

  Future<void> toggleViewMode() => _toggleBoolPref(
        _viewPreferenceKey,
        !_state.isGridView,
        (v) => _state.copyWith(isGridView: v),
      );
  Future<void> toggleAlbumsExpanded() => _toggleBoolPref(
        _albumsSectionKey,
        !_state.albumsExpanded,
        (v) => _state.copyWith(albumsExpanded: v),
      );
  Future<void> toggleSongsExpanded() => _toggleBoolPref(
        _songsSectionKey,
        !_state.songsExpanded,
        (v) => _state.copyWith(songsExpanded: v),
      );
  Future<void> toggleMixedMode() => _toggleBoolPref(
        _mixedModeKey,
        !_state.isMixedMode,
        (v) => _state.copyWith(isMixedMode: v),
      );
  Future<void> markAlbumPlayed(String albumId) =>
      _markItemPlayed('album:$albumId');
  Future<void> markPlaylistPlayed(String playlistId) =>
      _markItemPlayed('playlist:$playlistId');
  void toggleShowDownloadedOnly() => _updateState(
        _state.copyWith(showDownloadedOnly: !_state.showDownloadedOnly),
      );
  void setGenreFilter(String? genre) {
    if (_state.genreFilter == genre) return;
    _updateState(
      _state.copyWith(genreFilter: genre, clearGenreFilter: genre == null),
    );
  }

  Future<void> togglePinAlbum(String albumId) => _togglePin('album:$albumId');
  Future<void> togglePinPlaylist(String playlistId) => _togglePin(
        'playlist:${_playlistService.getServerPlaylistId(playlistId) ?? playlistId}',
      );
  Future<LibraryRefreshOutcome> refreshLibrary() => _refreshLibrary();

  Future<void> refreshOfflineCopyState() async {
    if (_offlineService.isOfflineModeEnabled) {
      _buildLibraryFromDownloads();
      await _loadDownloadedSongs();
      return;
    }
    await _loadLibrary(background: true);
  }

  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;
    await Future.wait([
      _downloadManager.initialize(),
      _cacheManager.initialize(),
    ]);
    await _offlineCopyService.initialize();
    await LibraryCurationService().initialize();
    await _loadUiPreferences();
    await _loadPlayedHistory();
    await _playlistService.loadPlaylists();
    await _loadPinnedItems();
    await LibraryCurationService().loadFromServer();
    await _loadLibrary();
    _playlistService.addListener(_onPlaylistsChanged);
    LibraryCurationService().addListener(_onCurationServiceChanged);
    await _loadDownloadedSongs();
    await _loadCachedSongs();
    _setupStreamListeners();
    await _loadServerPlaylistEditsIfConnected();
    await ArtistImageService().loadArtistImages();
  }

  bool consumeScrollRestorePending() {
    if (!_pendingScrollRestore) return false;
    _pendingScrollRestore = false;
    return true;
  }

  void _updateState(LibraryState newState) {
    if (_state != newState) {
      _state = newState;
      notifyListeners();
    }
  }

  void _notifyListeners() => notifyListeners();

  @visibleForTesting
  bool get pendingBackgroundReloadForTest => _pendingBackgroundReload;
  @visibleForTesting
  bool get isLibraryLoadInFlightForTest => _isLibraryLoadInFlight;
  @visibleForTesting
  int get lastHandledSyncTokenForTest => _lastHandledSyncToken;
  @visibleForTesting
  void resetLoadSchedulingForTest() {
    _isLibraryLoadInFlight = false;
    _pendingBackgroundReload = false;
    libraryLoadAttemptsForTest = 0;
  }
  @visibleForTesting
  void markLibraryLoadInFlightForTest() => _isLibraryLoadInFlight = true;
  @visibleForTesting
  Future<void> loadLibraryForTest({bool background = false}) =>
      _loadLibrary(background: background);
  @visibleForTesting
  Future<void> applyLibraryBundleForTest(LibraryReadBundle library) =>
      _applyLibraryBundle(library);
  @visibleForTesting
  set hasLoadedOnlineLibraryForTest(bool value) =>
      _hasLoadedOnlineLibrary = value;
  @visibleForTesting
  Future<void> completeLibraryLoadForTest() => _completeLibraryLoad();
  @visibleForTesting
  Future<bool> refreshFromSyncTokenForTest(int latestToken) =>
      _refreshFromSyncToken(latestToken);
  @visibleForTesting
  Future<void> handleSyncTokenAdvancedForTest(int latestToken) =>
      _handleSyncTokenAdvanced(latestToken);
  @visibleForTesting
  Future<void> refreshDownloadedLibraryForTest(List<DownloadTask> tasks) =>
      _refreshDownloadedLibraryState(tasks);
  @visibleForTesting
  set queuedSongIdsForTest(Set<String>? ids) => _queuedSongIdsForTest = ids;
  @visibleForTesting
  void setStateForTest(LibraryState state) {
    _state = state;
    notifyListeners();
  }
  @visibleForTesting
  void setRawCatalogForTest({
    List<AlbumModel> albums = const [],
    List<SongModel> songs = const [],
    List<ServerPlaylist> serverPlaylists = const [],
  }) {
    _rawOnlineAlbums = albums;
    _rawOnlineSongs = songs;
    _rawOnlineServerPlaylists = serverPlaylists;
    _rawCatalogRevision++;
    notifyListeners();
  }
  @visibleForTesting
  void setSelectionForTest({
    bool selectionMode = true,
    Set<String>? songIds,
    Set<String>? albumIds,
    Set<String>? playlistIds,
  }) {
    _isSelectionModeActive = selectionMode;
    _selectedSongIds
      ..clear()
      ..addAll(songIds ?? const {});
    _selectedAlbumIds
      ..clear()
      ..addAll(albumIds ?? const {});
    _selectedPlaylistIds
      ..clear()
      ..addAll(playlistIds ?? const {});
    notifyListeners();
  }
  @visibleForTesting
  BatchDownloadSummary computeBatchDownloadSummaryForTest() =>
      batchDownloadSummary;
  @visibleForTesting
  void resetBatchDownloadTestState() {
    _queuedSongIdsForTest = null;
    exitSelectionMode();
    _state = const LibraryState();
  }

  ConnectionService get connectionService => _connectionService;
  PlaybackManager get playbackManager => _playbackManager;
  PlaylistService get playlistService => _playlistService;
  OfflinePlaybackService get offlineService => _offlineService;
  DownloadManager get downloadManager => _downloadManager;
  CacheManager get cacheManager => _cacheManager;
}
