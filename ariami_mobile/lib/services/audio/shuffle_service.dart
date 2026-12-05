import 'dart:math';

class ShuffleService<T> {
  final Random _random = Random();

  List<T> _originalQueue = [];
  List<T> _shuffledQueue = [];
  bool _isShuffled = false;

  bool get isShuffled => _isShuffled;
  List<T> get originalQueue => List.unmodifiable(_originalQueue);
  List<T> get shuffledQueue => List.unmodifiable(_shuffledQueue);
  List<T> get currentQueue => _isShuffled ? _shuffledQueue : _originalQueue;

  List<int> backingOrderFor(List<T> activeQueue) {
    if (!_isShuffled || _originalQueue.length != activeQueue.length) {
      return List<int>.generate(activeQueue.length, (i) => i);
    }
    final unmatched = {for (var i = 0; i < activeQueue.length; i++) i};
    final order = <int>[];
    for (final original in _originalQueue) {
      final index = _findUnmatchedIndex(activeQueue, unmatched, original);
      if (index == null) return List<int>.generate(activeQueue.length, (i) => i);
      unmatched.remove(index);
      order.add(index);
    }
    return order;
  }

  void restoreShuffled({
    required List<T> originalQueue,
    required List<T> shuffledQueue,
  }) {
    _originalQueue = List<T>.from(originalQueue);
    _shuffledQueue = List<T>.from(shuffledQueue);
    _isShuffled = true;
  }

  int indexOfOccurrence(List<T> queue, T item) {
    final identicalIdx = queue.indexWhere((c) => identical(c, item));
    return identicalIdx == -1 ? queue.indexOf(item) : identicalIdx;
  }

  List<T> enableShuffle(List<T> queue, T? currentItem) {
    if (queue.isEmpty) return [];
    _originalQueue = List<T>.from(queue);
    _isShuffled = true;

    final rest = List<T>.from(queue);
    if (currentItem != null) {
      final idx = indexOfOccurrence(rest, currentItem);
      if (idx != -1) rest.removeAt(idx);
    }
    for (var i = rest.length - 1; i > 0; i--) {
      final j = _random.nextInt(i + 1);
      final tmp = rest[i];
      rest[i] = rest[j];
      rest[j] = tmp;
    }
    _shuffledQueue = currentItem != null ? [currentItem, ...rest] : rest;
    return _shuffledQueue;
  }

  List<T> disableShuffle(T? currentItem) {
    _isShuffled = false;
    return _originalQueue;
  }

  void synchronizeQueue(List<T> activeQueue) {
    if (!_isShuffled) return;
    final unmatched = {for (var i = 0; i < activeQueue.length; i++) i};
    final matched = <int, T>{};

    void pass(bool Function(T a, T b) eq) {
      for (var i = 0; i < _originalQueue.length; i++) {
        if (matched.containsKey(i)) continue;
        final target = _originalQueue[i];
        int? matchIdx;
        for (final idx in unmatched) {
          if (eq(activeQueue[idx], target)) {
            matchIdx = idx;
            break;
          }
        }
        if (matchIdx == null) continue;
        matched[i] = activeQueue[matchIdx];
        unmatched.remove(matchIdx);
      }
    }

    pass(identical);
    pass((a, b) => a == b);

    _originalQueue = [
      for (var i = 0; i < _originalQueue.length; i++)
        if (matched.containsKey(i)) matched[i] as T,
      for (final idx in unmatched) activeQueue[idx],
    ];
    _shuffledQueue = List<T>.from(activeQueue);
  }

  List<T> toggleShuffle(List<T> queue, T? currentItem) =>
      _isShuffled ? disableShuffle(currentItem) : enableShuffle(queue, currentItem);

  void reset() {
    _originalQueue = [];
    _shuffledQueue = [];
    _isShuffled = false;
  }

  int? _findUnmatchedIndex(List<T> queue, Set<int> unmatched, T target) {
    for (final i in unmatched) {
      if (identical(queue[i], target)) return i;
    }
    for (final i in unmatched) {
      if (queue[i] == target) return i;
    }
    return null;
  }
}
