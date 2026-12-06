import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../database/library_sync_database.dart';
import '../../models/api_models.dart';
import '../api/api_client.dart';
import '../library/library_repository.dart';

class LibrarySyncHealth {
  const LibrarySyncHealth({
    this.lastError,
    this.lastSuccessfulSyncAt,
    this.isPartialBootstrap = false,
    this.bootstrapMismatchReason,
  });

  final String? lastError;
  final DateTime? lastSuccessfulSyncAt;
  final bool isPartialBootstrap;
  final String? bootstrapMismatchReason;

  bool get hasSyncFailure => lastError != null && lastError!.isNotEmpty;
  bool get isPartialRead => isPartialBootstrap;
}

class LibrarySyncEngine {
  LibrarySyncEngine({
    required ApiClient Function() apiClientProvider,
    LibraryRepository? libraryRepository,
    this.onBootstrapCompleted,
    this.onLibraryChanged,
    this.bootstrapPageLimit = 500,
    this.changesPageLimit = 500,
    this.pollInterval = const Duration(minutes: 2),
  })  : _apiClientProvider = apiClientProvider,
        _libraryRepository = libraryRepository ?? LibraryRepository(),
        _ownsRepository = libraryRepository == null;

  static const _bootstrapRetryScheduleSeconds = [30, 60, 120, 240, 300];
  static const _maxPaginationGuard = 10000;

  final ApiClient Function() _apiClientProvider;
  final LibraryRepository _libraryRepository;
  final bool _ownsRepository;
  final Future<void> Function(int latestToken)? onBootstrapCompleted;
  final void Function()? onLibraryChanged;
  final int bootstrapPageLimit;
  final int changesPageLimit;
  final Duration pollInterval;

  Timer? _pollTimer;
  bool _running = false;
  bool _pollingEnabled = true;
  bool _disposed = false;
  Future<void> _syncQueue = Future<void>.value();
  DateTime? _nextBootstrapRetryAt;
  int _bootstrapRetryAttempts = 0;
  String? _lastError;
  DateTime? _lastSuccessfulSyncAt;
  String? _bootstrapCursor;
  int _bootstrapMinToken = 0;
  int _bootstrapPagesProcessed = 0;
  String? _bootstrapScope;
  bool _libraryChangedInPass = false;

  bool get isRunning => _running;

  Future<LibrarySyncState> getSyncState() => _libraryRepository.getSyncState();

  Future<LibrarySyncHealth> getSyncHealth() async {
    final complete = await _libraryRepository.hasCompletedBootstrap();
    return LibrarySyncHealth(
      lastError: _lastError,
      lastSuccessfulSyncAt: _lastSuccessfulSyncAt,
      isPartialBootstrap: !complete,
      bootstrapMismatchReason: complete
          ? null
          : await _libraryRepository.getBootstrapPendingReason(),
    );
  }

  void start() {
    if (_running || _disposed) return;
    _running = true;
    _clearBootstrapRetryBackoff();
    _syncPollTimer();
    unawaited(syncNow());
  }

  void setPollingEnabled(bool enabled) {
    if (_pollingEnabled == enabled) return;
    _pollingEnabled = enabled;
    _syncPollTimer();
    if (enabled && _running && !_disposed) unawaited(syncNow());
  }

  void _syncPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!_running || !_pollingEnabled || _disposed) return;
    _pollTimer = Timer.periodic(pollInterval, (_) => unawaited(syncNow()));
  }

  void stop() {
    _running = false;
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    stop();
    if (_ownsRepository) await _libraryRepository.close();
  }

  Future<void> syncNow() => _enqueueSync(_syncInternal);

  Future<void> syncUntil(int targetToken) =>
      _enqueueSync(() => _syncInternal(targetToken: targetToken));

  Future<void> _syncInternal({int? targetToken}) async {
    if (!await _libraryRepository.hasCompletedBootstrap()) {
      if (_nextBootstrapRetryAt != null &&
          DateTime.now().isBefore(_nextBootstrapRetryAt!)) {
        return;
      }
      if (!await _runBootstrapSync()) {
        _scheduleBootstrapRetryBackoff();
        return;
      }
    }
    _clearBootstrapRetryBackoff();
    await _applyDeltaChanges(targetToken: targetToken);
  }

  Future<bool> _runBootstrapSync() async {
    final apiClient = _apiClientProvider();
    final scope =
        '${apiClient.serverInfo.baseUrl}|${apiClient.sessionToken ?? ''}';
    if (_bootstrapScope != scope) {
      if (_bootstrapScope != null || _bootstrapCursor != null) {
        await _libraryRepository.abortBootstrap();
      }
      _clearBootstrapResume();
      _bootstrapScope = scope;
    }
    if (_bootstrapCursor == null) {
      await _libraryRepository.resetForBootstrap();
      _bootstrapMinToken = 0;
      _bootstrapPagesProcessed = 0;
    }

    try {
      var cursor = _bootstrapCursor;
      var minToken = _bootstrapMinToken;
      var pagesProcessed = _bootstrapPagesProcessed;

      while (true) {
        final page =
            await apiClient.getV2BootstrapPage(cursor, bootstrapPageLimit);
        await _libraryRepository.applyBootstrapPage(page);

        // Resume delta replay from the earliest page token so mid-pagination
        // commits are reconciled instead of skipped.
        if (minToken == 0 || page.syncToken < minToken) {
          minToken = page.syncToken;
        }
        pagesProcessed++;

        final nextCursor = page.pageInfo.nextCursor;
        if (!page.pageInfo.hasMore ||
            nextCursor == null ||
            nextCursor.isEmpty ||
            nextCursor == cursor) {
          break;
        }

        cursor = nextCursor;
        _bootstrapCursor = cursor;
        _bootstrapMinToken = minToken;
        _bootstrapPagesProcessed = pagesProcessed;

        if (pagesProcessed > _maxPaginationGuard) break;
      }

      await _libraryRepository.completeBootstrap(lastAppliedToken: minToken);
      _libraryChangedInPass = true;
      _clearBootstrapResume();
      final ready = await _libraryRepository.hasCompletedBootstrap();
      if (ready && onBootstrapCompleted != null) {
        await onBootstrapCompleted!(minToken);
      }
      return ready;
    } catch (error, stackTrace) {
      debugPrint('[LibrarySyncEngine] bootstrap failed: $error\n$stackTrace');
      if (_bootstrapCursor == null) {
        await _libraryRepository.abortBootstrap();
      }
      rethrow;
    }
  }

  void _clearBootstrapResume() {
    _bootstrapCursor = null;
    _bootstrapMinToken = 0;
    _bootstrapPagesProcessed = 0;
  }

  Future<void> _applyDeltaChanges({int? targetToken}) async {
    var pagesProcessed = 0;

    while (true) {
      final state = await _libraryRepository.getSyncState();
      final since = state.lastAppliedToken;
      if (targetToken != null && since >= targetToken) return;

      final response =
          await _apiClientProvider().getV2Changes(since, changesPageLimit);

      if (response.events
          .any((e) => e.op == V2ChangeOp.upsert && e.payload == null)) {
        if (!await _runBootstrapSync()) {
          _scheduleBootstrapRetryBackoff();
        } else {
          _clearBootstrapRetryBackoff();
        }
        return;
      }

      if (response.events.isNotEmpty) {
        await _libraryRepository.applyChangesResponse(response);
        _libraryChangedInPass = true;
      } else {
        await _libraryRepository.updateSyncState(
          lastAppliedToken: response.toToken > since ? response.toToken : since,
          bootstrapComplete: state.bootstrapComplete,
        );
      }

      final nextToken = (await _libraryRepository.getSyncState()).lastAppliedToken;
      if ((!response.hasMore &&
              (targetToken == null || nextToken >= targetToken)) ||
          nextToken <= since) {
        return;
      }
      if (++pagesProcessed > _maxPaginationGuard) return;
    }
  }

  void _scheduleBootstrapRetryBackoff() {
    _bootstrapRetryAttempts++;
    final index = (_bootstrapRetryAttempts - 1)
        .clamp(0, _bootstrapRetryScheduleSeconds.length - 1);
    _nextBootstrapRetryAt = DateTime.now().add(
      Duration(seconds: _bootstrapRetryScheduleSeconds[index]),
    );
  }

  void _clearBootstrapRetryBackoff() {
    _bootstrapRetryAttempts = 0;
    _nextBootstrapRetryAt = null;
  }

  Future<void> _enqueueSync(Future<void> Function() action) {
    final next = _syncQueue.then((_) async {
      if (_disposed) return;
      final isFirstSync = _lastSuccessfulSyncAt == null;
      _libraryChangedInPass = false;
      await action();
      _lastError = null;
      _lastSuccessfulSyncAt = DateTime.now();
      if (isFirstSync || _libraryChangedInPass) onLibraryChanged?.call();
    });
    _syncQueue = (() async {
      try {
        await next;
      } catch (error, stackTrace) {
        _lastError = error.toString();
        debugPrint('[LibrarySyncEngine] sync error: $error\n$stackTrace');
      }
    }());
    return next;
  }
}
