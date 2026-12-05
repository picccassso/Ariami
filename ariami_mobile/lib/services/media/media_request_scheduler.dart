import 'dart:async';

enum MediaRequestPriority { visibleNow, nearby, background }

class MediaRequestCancellationToken {
  bool _isCancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _isCancelled;

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      listener();
    }
  }

  void onCancel(void Function() listener) {
    if (_isCancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }
}

class MediaRequestScheduler {
  static final MediaRequestScheduler _instance =
      MediaRequestScheduler._internal();
  factory MediaRequestScheduler() => _instance;
  MediaRequestScheduler._internal();

  static const _maxForeground = 3;
  static const _maxBackground = 1;
  static const _maxQueueLength = 200;
  static const _staleLowPriorityAge = Duration(seconds: 20);

  final List<_QueuedArtworkRequest<dynamic>> _queue = [];
  int _activeForeground = 0;
  int _activeBackground = 0;

  Future<T?> enqueueArtwork<T>({
    required MediaRequestPriority priority,
    required Future<T?> Function() task,
    MediaRequestCancellationToken? cancellationToken,
  }) {
    final token = cancellationToken ?? MediaRequestCancellationToken();
    if (token.isCancelled) return Future<T?>.value(null);

    final completer = Completer<T?>();
    _queue.add(_QueuedArtworkRequest<T>(
      priority: priority,
      token: token,
      enqueuedAt: DateTime.now(),
      task: task,
      completer: completer,
    ));

    _enforceQueueLimit();
    _pump();
    return completer.future;
  }

  void _enforceQueueLimit() {
    _dropCancelledOrStale();
    while (_queue.length > _maxQueueLength) {
      final drop = _removeFirstByPriority(MediaRequestPriority.background) ??
          _removeFirstByPriority(MediaRequestPriority.nearby) ??
          _queue.removeAt(0);
      drop.complete(null);
    }
  }

  void _dropCancelledOrStale() {
    final now = DateTime.now();
    for (var i = _queue.length - 1; i >= 0; i--) {
      final req = _queue[i];
      if (req.priority == MediaRequestPriority.visibleNow) continue;
      if (!req.token.isCancelled &&
          now.difference(req.enqueuedAt) <= _staleLowPriorityAge) {
        continue;
      }
      _queue.removeAt(i).complete(null);
    }
  }

  _QueuedArtworkRequest<dynamic>? _removeFirstByPriority(
    MediaRequestPriority priority,
  ) {
    final index = _queue.indexWhere((r) => r.priority == priority);
    return index == -1 ? null : _queue.removeAt(index);
  }

  void _pump() {
    _dropCancelledOrStale();

    while (_activeForeground < _maxForeground) {
      final req = _removeFirstByPriority(MediaRequestPriority.visibleNow) ??
          _removeFirstByPriority(MediaRequestPriority.nearby);
      if (req == null) break;
      _run(req, isBackground: false);
    }

    while (_activeBackground < _maxBackground) {
      final req = _removeFirstByPriority(MediaRequestPriority.background);
      if (req == null) break;
      _run(req, isBackground: true);
    }
  }

  void _run(
    _QueuedArtworkRequest<dynamic> request, {
    required bool isBackground,
  }) {
    if (request.token.isCancelled) {
      request.complete(null);
      return;
    }

    if (isBackground) {
      _activeBackground++;
    } else {
      _activeForeground++;
    }

    unawaited(Future<void>(() async {
      if (request.token.isCancelled) {
        request.complete(null);
        return;
      }
      try {
        request.complete(await request.task());
      } catch (e, st) {
        request.completeError(e, st);
      }
    }).whenComplete(() {
      if (isBackground) {
        _activeBackground--;
      } else {
        _activeForeground--;
      }
      _pump();
    }));
  }
}

class _QueuedArtworkRequest<T> {
  _QueuedArtworkRequest({
    required this.priority,
    required this.token,
    required this.enqueuedAt,
    required this.task,
    required this.completer,
  });

  final MediaRequestPriority priority;
  final MediaRequestCancellationToken token;
  final DateTime enqueuedAt;
  final Future<T?> Function() task;
  final Completer<T?> completer;

  void complete(T? value) {
    if (!completer.isCompleted) completer.complete(value);
  }

  void completeError(Object error, StackTrace stackTrace) {
    if (!completer.isCompleted) completer.completeError(error, stackTrace);
  }
}
