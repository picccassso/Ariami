import 'dart:async';

import 'package:ariami_core/ariami_core.dart' show ListeningPeriodStats;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../models/api_models.dart';
import '../../../models/artist_stats.dart';
import '../../../services/api/api_client.dart';
import '../../../services/api/connection_service.dart';
import '../../../services/stats/account_stats_service.dart';
import '../../../services/stats/period_stats_cache.dart';
import '../../../services/stats/period_stats_loader.dart';
import '../../../services/stats/period_stats_overlay_apply.dart';
import '../../../services/stats/stats_artwork_resolver.dart';
import '../../../services/stats/streaming_stats_service.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/common/mini_player_aware_bottom_sheet.dart';
import 'overview_metrics.dart';
import 'playtime_format.dart';
import 'widgets/widgets.dart';
import 'wrapped/wrapped_entry_banner.dart';

class StreamingStatsScreen extends StatefulWidget {
  const StreamingStatsScreen({super.key});

  @override
  State<StreamingStatsScreen> createState() => _StreamingStatsScreenState();
}

class _StreamingStatsScreenState extends State<StreamingStatsScreen>
    with SingleTickerProviderStateMixin {
  final _statsService = StreamingStatsService();
  final _connection = ConnectionService();
  final _accountStats = AccountStatsService();
  final _periodCache = PeriodStatsCache();
  final _playtime = PlaytimeFormat.load();

  late final TabController _tabController;
  late final PeriodStatsLoader _periodLoader;
  int _currentTabIndex = 0;

  StatsRange _range = StatsRange.specificDay(DateTime.now());
  ListeningPeriodStats? _periodBase, _periodStats;
  bool _loadingPeriod = false, _periodUnavailable = false;
  int _periodRequestSeq = 0;
  Timer? _periodRefreshDebounce;

  List<ArtistStats>? _creditedArtists;
  Map<String, AlbumModel> _albumsById = const {};
  StatsArtworkResolver _artworkResolver = StatsArtworkResolver(albums: const [], songs: const []);

  bool get _isOnline => _connection.isConnected && _connection.isAuthenticated;

  String? get _cacheScope => PeriodStatsCache.scopeFor(
        userId: _connection.userId,
        serverInfo: _connection.serverInfo,
      );

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this)
      ..addListener(() => setState(() => _currentTabIndex = _tabController.index));
    _periodLoader = PeriodStatsLoader(
      fetchDay: (date, limit) => _requireClient().getListeningDay(date, limit: limit),
      fetchPeriod: (from, to, limit) =>
          _requireClient().getListeningPeriod(from: from, to: to, limit: limit),
      fetchArtists: (limit) => _requireClient().getListeningArtists(limit: limit),
      readCached: (from, to) {
        final scope = _cacheScope;
        return scope == null ? Future.value() : _periodCache.read(scope: scope, from: from, to: to);
      },
      writeCached: (from, to, stats) {
        final scope = _cacheScope;
        return scope == null
            ? Future.value()
            : _periodCache.write(scope: scope, from: from, to: to, stats: stats);
      },
    );
    _accountStats.addListener(_onPendingListeningChanged);
    _statsService.refreshTopSongs();
    _accountStats.refreshSummary();
    _refreshCreditedArtists();
    _loadAlbumMetadata();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadPeriod();
    });
  }

  @override
  void dispose() {
    _periodRefreshDebounce?.cancel();
    _accountStats.removeListener(_onPendingListeningChanged);
    _tabController.dispose();
    super.dispose();
  }

  ApiClient _requireClient() =>
      _connection.apiClient ?? (throw StateError('Not connected to a server'));

  Future<void> _loadAlbumMetadata() async {
    try {
      final lib = await _connection.libraryReadFacade.getLibraryBundle();
      if (!mounted) return;
      setState(() {
        _albumsById = {for (final a in lib.albums) a.id: a};
        _artworkResolver = StatsArtworkResolver(albums: lib.albums, songs: lib.songs);
      });
    } catch (_) {}
  }

  void _onPendingListeningChanged() {
    if (!mounted || _range.isAllTime) return;
    _applyPeriodOverlay();
    if (_isOnline) {
      _periodRefreshDebounce?.cancel();
      _periodRefreshDebounce = Timer(const Duration(seconds: 1), () {
        _periodRefreshDebounce = null;
        if (mounted && !_range.isAllTime) unawaited(_loadPeriod());
      });
    }
  }

  void _applyPeriodOverlay() {
    if (_range.isAllTime) return;
    final bounds = _range.bounds();
    if (bounds == null) {
      if (mounted) setState(() { _periodStats = null; _periodUnavailable = true; });
      return;
    }
    final displayed = buildDisplayedPeriodStats(
      base: _periodBase,
      pending: _accountStats.pendingListeningEvents,
      fromDay: bounds.from,
      toDay: bounds.to,
      ackedInFlightEventIds: _accountStats.syncedPendingEventIds,
    );
    if (!mounted) return;
    setState(() {
      _periodStats = displayed;
      _periodUnavailable = _periodBase == null && !periodStatsHasContent(displayed);
    });
  }

  Future<void> _refreshCreditedArtists() async {
    final rollups = await _periodLoader.loadAllTimeArtists();
    if (!mounted) return;
    setState(() {
      _creditedArtists =
          rollups == null ? null : artistStatsFromCredited(rollups, _statsService.getAllStats());
    });
  }

  void _selectRange(StatsRange range) {
    if (range == _range) return;
    setState(() {
      _range = range;
      _periodBase = _periodStats = null;
      _periodUnavailable = false;
    });
    if (!range.isAllTime) _loadPeriod();
  }

  void _selectGranularity(StatsRangeKind kind) {
    final now = DateTime.now();
    switch (kind) {
      case StatsRangeKind.all:
        _selectRange(StatsRange.all);
      case StatsRangeKind.today:
      case StatsRangeKind.day:
        _range.isSingleDay ? _pickSpecificDay() : _selectRange(StatsRange.specificDay(now));
      case StatsRangeKind.week:
        _selectRange(StatsRange.weekOf(now));
      case StatsRangeKind.month:
        _selectRange(StatsRange.monthOf(now));
      case StatsRangeKind.year:
        _selectRange(StatsRange.yearOf(now));
    }
  }

  void _step(int delta) {
    if (!_range.isSteppable) return;
    if (delta > 0 && !_range.canStepForward()) return;
    if (delta < 0 && !_range.canStepBack(_earliestDay())) return;
    _selectRange(_range.stepped(delta));
  }

  String? _earliestDay() {
    DateTime? earliest;
    for (final stat in _statsService.getAllStats()) {
      final first = stat.firstPlayed;
      if (first != null && (earliest == null || first.isBefore(earliest))) earliest = first;
    }
    return earliest == null ? null : StatsRange.formatLocalDay(earliest);
  }

  bool _yearCoversAllHistory() {
    if (_range.kind != StatsRangeKind.year) return false;
    final stats = _statsService.getAllStats();
    if (stats.isEmpty) return false;
    DateTime? firstPlayed, lastPlayed;
    for (final s in stats) {
      final first = s.firstPlayed, last = s.lastPlayed;
      if (first == null || last == null) return false;
      if (firstPlayed == null || first.isBefore(firstPlayed)) firstPlayed = first;
      if (lastPlayed == null || last.isAfter(lastPlayed)) lastPlayed = last;
    }
    return _range.coversHistory(firstPlayed: firstPlayed, lastPlayed: lastPlayed);
  }

  bool get _useAllTimeData => _range.isAllTime || _yearCoversAllHistory();

  Future<void> _loadPeriod() async {
    final range = _range;
    if (range.isAllTime) return;
    final seq = ++_periodRequestSeq;
    setState(() { _loadingPeriod = true; _periodUnavailable = false; });
    if (_isOnline) await _accountStats.syncPendingEventsNow();
    if (!mounted || seq != _periodRequestSeq || range != _range) return;

    final cached = await _periodLoader.loadCached(range);
    if (mounted && seq == _periodRequestSeq && range == _range && cached != null) {
      _periodBase = cached;
      _applyPeriodOverlay();
    }
    final stats = await _periodLoader.load(range);
    if (!mounted || seq != _periodRequestSeq || range != _range) return;
    _periodBase = stats ?? cached;
    _loadingPeriod = false;
    _applyPeriodOverlay();
  }

  Future<void> _pickSpecificDay() async {
    final now = DateTime.now();
    final earliest = _earliestDay();
    final firstDate = earliest != null ? DateTime.parse(earliest) : DateTime(2000);
    var initial = _range.day ?? now;
    if (initial.isBefore(firstDate)) initial = firstDate;
    if (initial.isAfter(now)) initial = now;
    final picked = await showDatePicker(
        context: context, initialDate: initial, firstDate: firstDate, lastDate: now);
    if (picked != null) _selectRange(StatsRange.specificDay(picked));
  }

  void _onPlaytimeTap() {
    var firstTap = false;
    setState(() => firstTap = _playtime.advance());
    if (firstTap) showPlaytimeHintDialog(context);
  }

  bool get _hasShareableData {
    if (_useAllTimeData) {
      return _statsService.getAllStats().isNotEmpty || (_creditedArtists?.isNotEmpty ?? false);
    }
    final s = _periodStats;
    return !_loadingPeriod &&
        !_periodUnavailable &&
        s != null &&
        (s.songs.isNotEmpty || s.artists.isNotEmpty || s.albums.isNotEmpty);
  }

  void _onShareTap() {
    final useAllTime = _useAllTimeData;
    final periodStats = _periodStats;
    if (!useAllTime && (_loadingPeriod || _periodUnavailable || periodStats == null)) return;

    final (songs, artists, albums) = useAllTime
        ? (
            _statsService.getTopSongs(limit: 10),
            (_creditedArtists ?? _statsService.getTopArtists(limit: 10)).take(10).toList(),
            _statsService.getTopAlbums(limit: 10),
          )
        : () {
            final allSongs = songStatsFromRollups(periodStats!.songs);
            return (
              allSongs.take(10).toList(),
              artistStatsFromCredited(periodStats.artists, allSongs).take(10).toList(),
              albumStatsFromRollups(periodStats.albums).take(10).toList(),
            );
          }();

    final snapshot = StatsShareSnapshot(
      range: _range,
      songs: songs,
      artists: artists,
      albums: albums,
      metricsForTab: (tab) => computeOverviewMetrics(
        tabIndex: tab,
        useAllTimeData: useAllTime,
        periodStats: periodStats,
        statsService: _statsService,
        creditedArtists: _creditedArtists,
        playtime: _playtime,
      ),
      artworkResolver: _artworkResolver,
      albumsById: _albumsById,
    );
    if (snapshot.hasData) {
      showStatsShareSheet(context: context, snapshot: snapshot, initialTabIndex: _currentTabIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : Colors.black;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Listening Stats'),
        titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: fg),
        centerTitle: false,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          ListenableBuilder(
            listenable: _statsService,
            builder: (_, __) => IconButton(
              icon: const Icon(LucideIcons.share2, size: 20),
              tooltip: 'Export stats image',
              onPressed: _hasShareableData ? _onShareTap : null,
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: fg,
          indicatorSize: TabBarIndicatorSize.label,
          labelColor: fg,
          unselectedLabelColor: Colors.grey[600],
          labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          dividerColor: Colors.transparent,
          tabs: const [Tab(text: 'Tracks'), Tab(text: 'Artists'), Tab(text: 'Albums')],
        ),
      ),
      body: ContentWidthLimiter(
        child: Stack(
          children: [
            RefreshIndicator(
              color: fg,
              backgroundColor: isDark ? const Color(0xFF111111) : Colors.white,
              onRefresh: () async {
                await _accountStats.refreshSummary();
                await _refreshCreditedArtists();
                if (!_range.isAllTime) await _loadPeriod();
                if (mounted) setState(() {});
              },
              child: Column(
                children: [
                  const WrappedEntryBanner(),
                  ListenableBuilder(
                    listenable: _statsService,
                    builder: (_, __) => StatsOverviewCard(
                      metrics: computeOverviewMetrics(
                        tabIndex: _currentTabIndex,
                        useAllTimeData: _useAllTimeData,
                        periodStats: _periodStats,
                        statsService: _statsService,
                        creditedArtists: _creditedArtists,
                        playtime: _playtime,
                      ),
                      onPlaytimeTap: _onPlaytimeTap,
                      showTapHint: _playtime.hintPending,
                    ),
                  ),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: _statsService,
                      builder: (_, __) => TabBarView(
                        controller: _tabController,
                        children: _useAllTimeData
                            ? [
                                StatsTracksTab(
                                    statsService: _statsService, artworkResolver: _artworkResolver),
                                StatsArtistsTab(
                                    statsService: _statsService,
                                    creditedArtists: _creditedArtists,
                                    artworkResolver: _artworkResolver),
                                StatsAlbumsTab(
                                    statsService: _statsService,
                                    artworkResolver: _artworkResolver,
                                    albumsById: _albumsById),
                              ]
                            : [
                                for (var tab = 0; tab < 3; tab++)
                                  StatsPeriodTab(
                                    tab: tab,
                                    loading: _loadingPeriod,
                                    unavailable: _periodUnavailable,
                                    stats: _periodStats,
                                    artworkResolver: _artworkResolver,
                                    albumsById: _albumsById,
                                  ),
                              ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: MiniPlayerAwareBuilder(
                builder: (_, bottomPadding) => Padding(
                  padding: EdgeInsets.only(bottom: bottomPadding + 8),
                  child: StatsPeriodSelector(
                    range: _range,
                    canStepBack: _range.isSteppable && _range.canStepBack(_earliestDay()),
                    canStepForward: _range.isSteppable && _range.canStepForward(),
                    onStep: _step,
                    onPickDay: _pickSpecificDay,
                    onSelectGranularity: _selectGranularity,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
