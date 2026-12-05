import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ariami_core/ariami_core.dart'
    show
        ListeningEvent,
        ListeningEventOutbox,
        ListeningStatsSummary,
        ListeningStatsSyncer,
        WsMessageType;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/song_stats.dart';
import '../api/connection_service.dart';
import '../music_discovery_cache.dart';
import 'period_stats_cache.dart';
import 'streaming_stats_service.dart';

class AccountStatsService extends ChangeNotifier {
  static final AccountStatsService _instance = AccountStatsService._internal();
  factory AccountStatsService() => _instance;
  AccountStatsService._internal();

  static const _summaryFileName = 'account_listening_summary.json';
  static const _outboxFileName = 'listening_events_outbox.json';
  static const _baselineDoneKeyPrefix = 'stats_baseline_done_';
  static const _pendingResetKey = 'stats_pending_account_reset';
  static const _lastUserKey = 'stats_last_account_user';
  static const _baselineBatchSize = 300;

  final _connection = ConnectionService();
  final _stats = StreamingStatsService();

  ListeningEventOutbox? _outbox;
  ListeningStatsSyncer? _syncer;
  SharedPreferences? _prefs;
  ListeningStatsSummary _summary = ListeningStatsSummary.empty;
  bool _hasFetchedSummary = false;
  bool _initialized = false;
  Future<void>? _initialization;
  bool _baselineRunning = false;
  bool _fetchingSummary = false;
  Timer? _overlayDebounce;
  StreamSubscription<bool>? _connectionSub;
  StreamSubscription<dynamic>? _wsSub;
  final Set<String> _ackedInFlightEventIds = <String>{};

  Future<String> _fileDir() async =>
      (await getApplicationSupportDirectory()).path;

  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    return _initialization ??= _initialize().whenComplete(() {
      if (!_initialized) _initialization = null;
    });
  }

  Future<void> _initialize() async {
    _prefs = await SharedPreferences.getInstance();
    final outboxPath = '${await _fileDir()}/$_outboxFileName';
    final outbox = ListeningEventOutbox(
      read: () async {
        final file = File(outboxPath);
        return file.existsSync() ? file.readAsString() : null;
      },
      write: (contents) => File(outboxPath).writeAsString(contents),
    );
    await outbox.load();
    _outbox = outbox..addListener(_onOutboxChanged);

    await _loadCachedSummary();

    _syncer = ListeningStatsSyncer(
      outbox: outbox,
      upload: _uploadBatch,
      canSync: () async => _canSync,
      onBatchAccepted: _onBatchAccepted,
      onSynced: () => unawaited(refreshSummary()),
    );
    _stats.onListeningEvent = _onLocalEvent;

    _connectionSub = _connection.connectionStateStream.listen((connected) {
      if (connected) unawaited(_onBecameConnected());
    });
    _wsSub = _connection.webSocketMessages.listen((message) {
      if (message.type == WsMessageType.listeningStatsUpdated) {
        unawaited(refreshSummary());
      }
    });

    _syncer!.start();
    if (_canSync) unawaited(_onBecameConnected());
    _recomputeOverlay();
    _initialized = true;
    notifyListeners();
  }

  bool get _canSync => _connection.isConnected && _connection.isAuthenticated;

  List<ListeningEvent> get pendingListeningEvents {
    final outbox = _outbox;
    return outbox == null ? const [] : outbox.peek(outbox.length);
  }

  Set<String> get syncedPendingEventIds =>
      Set<String>.unmodifiable(_ackedInFlightEventIds);

  Future<void> syncPendingEventsNow() async => _syncer?.syncNow();

  void _onLocalEvent(ListeningEvent event) {
    final outbox = _outbox;
    if (outbox == null) return;
    outbox.add(event);
    _syncer?.nudge();
  }

  void _onOutboxChanged() {
    _pruneAckedInFlight();
    notifyListeners();
    _overlayDebounce ??= Timer(const Duration(seconds: 2), () {
      _overlayDebounce = null;
      _recomputeOverlay();
    });
  }

  void _onBatchAccepted(List<String> eventIds) {
    if (eventIds.isEmpty) return;
    _ackedInFlightEventIds.addAll(eventIds);
    notifyListeners();
  }

  void _pruneAckedInFlight() {
    if (_ackedInFlightEventIds.isEmpty) return;
    final outbox = _outbox;
    if (outbox == null || outbox.isEmpty) {
      _ackedInFlightEventIds.clear();
      return;
    }
    final pendingIds = {for (final e in outbox.peek(outbox.length)) e.eventId};
    _ackedInFlightEventIds.removeWhere((id) => !pendingIds.contains(id));
  }

  Future<bool> _uploadBatch(List<ListeningEvent> events) async {
    if (!_canSync || !await _completePendingResetIfAny()) return false;
    final client = _connection.apiClient;
    if (client == null) return false;
    try {
      await client.postListeningEvents([for (final e in events) e.toJson()]);
      return true;
    } catch (e) {
      debugPrint('[AccountStatsService] Upload failed (will retry): $e');
      return false;
    }
  }

  Future<void> _onBecameConnected() async {
    if (!_canSync) return;
    await _handleAccountChangeIfAny();
    await _completePendingResetIfAny();
    await _maybeRunBaselineImport();
    await _syncer?.syncNow();
    await refreshSummary();
  }

  Future<void> refreshSummary() async {
    final client = _connection.apiClient;
    if (!_canSync || _fetchingSummary || client == null) return;
    _fetchingSummary = true;
    try {
      final json = await client.getListeningSummary();
      _summary = ListeningStatsSummary.fromJson(json);
      _hasFetchedSummary = true;
      await _persistSummary(json);
      _recomputeOverlay();
    } catch (e) {
      debugPrint('[AccountStatsService] Summary fetch failed: $e');
    } finally {
      _fetchingSummary = false;
    }
  }

  Future<void> _loadCachedSummary() async {
    try {
      final file = File('${await _fileDir()}/$_summaryFileName');
      if (!file.existsSync()) return;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map<String, dynamic>) return;
      _summary = ListeningStatsSummary.fromJson(json);
      _hasFetchedSummary = _summary.generatedAtMs > 0;
    } catch (_) {}
  }

  Future<void> _persistSummary(Map<String, dynamic> json) async {
    try {
      await File('${await _fileDir()}/$_summaryFileName')
          .writeAsString(jsonEncode(json));
    } catch (_) {}
  }

  Future<void> _clearCachedSummary() async {
    _summary = ListeningStatsSummary.empty;
    _hasFetchedSummary = false;
    try {
      final file = File('${await _fileDir()}/$_summaryFileName');
      if (file.existsSync()) await file.delete();
    } catch (_) {}
    _stats.setAccountStatsOverlay(null);
  }

  void _recomputeOverlay() {
    if (!_hasFetchedSummary) {
      _stats.setAccountStatsOverlay(null);
      return;
    }

    final merged = <String, SongStats>{
      for (final r in _summary.songs)
        r.songId: SongStats(
          songId: r.songId,
          playCount: r.playCount,
          totalTime: Duration(milliseconds: r.listenedMs),
          firstPlayed: r.firstPlayedMs != null
              ? DateTime.fromMillisecondsSinceEpoch(r.firstPlayedMs!)
              : null,
          lastPlayed: r.lastPlayedMs != null
              ? DateTime.fromMillisecondsSinceEpoch(r.lastPlayedMs!)
              : null,
          songTitle: r.songTitle,
          songArtist: r.songArtist,
          albumId: r.albumId,
          album: r.album,
          albumArtist: r.albumArtist,
        ),
    };

    for (final event in pendingListeningEvents) {
      final existing = merged[event.songId];
      final occurred = DateTime.fromMillisecondsSinceEpoch(event.occurredAtMs);
      merged[event.songId] = existing == null
          ? SongStats(
              songId: event.songId,
              playCount: event.plays,
              totalTime: Duration(milliseconds: event.listenedMs),
              firstPlayed: occurred,
              lastPlayed: occurred,
              songTitle: event.songTitle,
              songArtist: event.songArtist,
              albumId: event.albumId,
              album: event.album,
              albumArtist: event.albumArtist,
            )
          : existing.copyWith(
              playCount: existing.playCount + event.plays,
              totalTime: existing.totalTime +
                  Duration(milliseconds: event.listenedMs),
              lastPlayed: existing.lastPlayed == null ||
                      occurred.isAfter(existing.lastPlayed!)
                  ? occurred
                  : existing.lastPlayed,
            );
    }

    _stats.setAccountStatsOverlay(
      merged.values.toList(),
      activeDays: _summary.activeDays,
    );
  }

  Future<void> _maybeRunBaselineImport() async {
    final client = _connection.apiClient;
    final userId = _connection.userId;
    final deviceId = client?.deviceId;
    if (_baselineRunning ||
        !_canSync ||
        client == null ||
        userId == null ||
        deviceId == null) {
      return;
    }

    final doneKey = '$_baselineDoneKeyPrefix${userId}_$deviceId';
    if (_prefs?.getBool(doneKey) ?? false) return;

    _baselineRunning = true;
    try {
      final tzOffset = DateTime.now().timeZoneOffset.inMinutes;
      final events = <Map<String, dynamic>>[
        for (final stat in _stats.getLocalDeviceStats())
          if (stat.playCount > 0 || stat.totalTime > Duration.zero)
            ListeningEvent(
              eventId: 'baseline:$deviceId:${stat.songId}',
              songId: stat.songId,
              listenedMs: stat.totalTime.inMilliseconds,
              plays: stat.playCount,
              occurredAtMs:
                  (stat.lastPlayed ?? stat.firstPlayed ?? DateTime.now())
                      .toUtc()
                      .millisecondsSinceEpoch,
              tzOffsetMinutes: tzOffset,
              songTitle: stat.songTitle,
              songArtist: stat.songArtist,
              albumId: stat.albumId,
              album: stat.album,
              albumArtist: stat.albumArtist,
            ).toJson(),
      ];

      for (var i = 0; i < events.length; i += _baselineBatchSize) {
        final end = i + _baselineBatchSize;
        await client.postListeningEvents(
          events.sublist(i, end > events.length ? events.length : end),
        );
      }
      await _prefs?.setBool(doneKey, true);
    } catch (e) {
      debugPrint('[AccountStatsService] Baseline import failed (will retry): $e');
    } finally {
      _baselineRunning = false;
    }
  }

  Future<void> resyncBaselineAfterImport() async {
    try {
      if (!_initialized) await initialize();
      await _clearCachedSummary();
      final prefs = _prefs;
      if (prefs != null) {
        for (final key in prefs.getKeys().toList()) {
          if (key.startsWith(_baselineDoneKeyPrefix)) await prefs.remove(key);
        }
      }
      if (_canSync) {
        await _maybeRunBaselineImport();
        await _syncer?.syncNow();
        await refreshSummary();
      }
    } catch (e) {
      debugPrint('[AccountStatsService] Baseline resync failed: $e');
    }
  }

  Future<bool> _completePendingResetIfAny() async {
    if (!(_prefs?.getBool(_pendingResetKey) ?? false)) return true;
    final client = _connection.apiClient;
    if (!_canSync || client == null) return false;
    try {
      await client.postListeningReset();
      await _prefs?.setBool(_pendingResetKey, false);
      return true;
    } catch (e) {
      debugPrint('[AccountStatsService] Server reset failed (will retry): $e');
      return false;
    }
  }

  Future<void> _resetLocalAccountCache() async {
    await _outbox?.clear();
    _ackedInFlightEventIds.clear();
    await _clearCachedSummary();
    notifyListeners();
    await _prefs?.setBool(_pendingResetKey, false);
  }

  Future<void> clearLocalOnly() async {
    await PeriodStatsCache().clearAll();
    await _resetLocalAccountCache();
    await _prefs?.remove(_lastUserKey);
  }

  Future<void> _handleAccountChangeIfAny() async {
    final userId = _connection.userId;
    if (userId == null) return;
    final last = _prefs?.getString(_lastUserKey);
    if (last == userId) return;
    if (last != null) {
      await _resetLocalAccountCache();
      await MusicDiscoveryCache.clearAll(_prefs);
    }
    await _prefs?.setString(_lastUserKey, userId);
  }

  Future<void> flush() async => _outbox?.persistNow();

  /// Test-only teardown; skips `super.dispose()` so the singleton stays usable.
  @override
  // ignore: must_call_super
  void dispose() {
    _overlayDebounce?.cancel();
    _overlayDebounce = null;
    _connectionSub?.cancel();
    _connectionSub = null;
    _wsSub?.cancel();
    _wsSub = null;
    _syncer?.dispose();
    _syncer = null;
    _outbox
      ?..removeListener(_onOutboxChanged)
      ..dispose();
    _outbox = null;
    _ackedInFlightEventIds.clear();
  }
}
