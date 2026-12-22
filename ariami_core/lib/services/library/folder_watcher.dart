import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:watcher/watcher.dart';
import 'package:ariami_core/models/file_change.dart';
import 'package:ariami_core/services/library/file_scanner.dart';

class FolderWatcher {
  FolderWatcher({
    Stream<WatchEvent> Function(String path)? watchStreamFactory,
    List<Duration> reconnectDelays = _defaultReconnectDelays,
    Duration stableResetDuration = const Duration(seconds: 30),
    Duration debounceDelay = _defaultDebounceDelay,
  })  : _watchStreamFactory = watchStreamFactory ?? _defaultWatchStream,
        _reconnectDelays = reconnectDelays.isEmpty
            ? _defaultReconnectDelays
            : List.unmodifiable(reconnectDelays),
        _stableResetDuration = stableResetDuration,
        _debounceDelay = debounceDelay;

  static const Duration _defaultDebounceDelay = Duration(seconds: 2);
  static const List<Duration> _defaultReconnectDelays = [
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  static Stream<WatchEvent> _defaultWatchStream(String path) =>
      DirectoryWatcher(path).events;

  final Stream<WatchEvent> Function(String path) _watchStreamFactory;
  final List<Duration> _reconnectDelays;
  final Duration _stableResetDuration;
  final Duration _debounceDelay;

  StreamSubscription<WatchEvent>? _subscription;
  final StreamController<List<FileChange>> _changeController =
      StreamController<List<FileChange>>.broadcast();

  String? _activePath;
  Timer? _reconnectTimer;
  Timer? _stableTimer;
  int _reconnectAttempts = 0;
  bool _disposed = false;

  Timer? _debounceTimer;
  final List<FileChange> _pendingChanges = [];

  Stream<List<FileChange>> get changes => _changeController.stream;

  bool get isWatching => _activePath != null;

  bool get hasPendingReconnect => _reconnectTimer != null;

  /// Starts watching the specified directory for changes
  ///
  /// Only monitors audio files with supported extensions
  /// Debounces changes by 2 seconds to batch related updates
  void startWatching(String path) {
    if (_disposed) return;
    stopWatching();
    _activePath = path;
    _attachWatcher(path);
  }

  void _attachWatcher(String path) {
    if (_disposed || _activePath != path) return;
    _subscription?.cancel();
    _subscription = null;
    _stableTimer?.cancel();
    _stableTimer = null;

    try {
      final stream = _watchStreamFactory(path);
      _subscription = stream.listen(
        _handleFileSystemEvent,
        onError: (Object error) {
          print('Error watching directory: $error');
          _scheduleReconnect(path);
        },
        onDone: () {
          if (_activePath == path) {
            print('Directory watcher closed unexpectedly: $path');
            _scheduleReconnect(path);
          }
        },
        cancelOnError: true,
      );
      _stableTimer = Timer(_stableResetDuration, () {
        if (_activePath == path && _subscription != null) {
          _reconnectAttempts = 0;
        }
      });
      print('Started watching: $path');
    } catch (e) {
      print('Failed to start watching: $e');
      _scheduleReconnect(path);
    }
  }

  void _scheduleReconnect(String path) {
    if (_disposed || _activePath != path || _reconnectTimer != null) return;
    _subscription?.cancel();
    _subscription = null;
    _stableTimer?.cancel();
    _stableTimer = null;

    final delayIndex = _reconnectAttempts < _reconnectDelays.length
        ? _reconnectAttempts
        : _reconnectDelays.length - 1;
    final delay = _reconnectDelays[delayIndex];
    _reconnectAttempts++;

    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (!_disposed && _activePath == path) {
        _attachWatcher(path);
      }
    });
  }

  void stopWatching() {
    _activePath = null;
    _reconnectAttempts = 0;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _stableTimer?.cancel();
    _stableTimer = null;
    _subscription?.cancel();
    _subscription = null;
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _pendingChanges.clear();
  }

  void _handleFileSystemEvent(WatchEvent event) {
    final path = event.path;

    final isAudio = _isAudioFile(path);
    final isLyrics = _isLyricsFile(path);

    if (!isAudio && !isLyrics) {
      return;
    }

    if (_isTemporaryFile(path)) {
      return;
    }

    if (isLyrics) {
      // Find sibling audio file and notify modified change so metadata & lyrics refresh
      final sibling = _findSiblingAudioFile(path);
      if (sibling != null) {
        _addPendingChange(FileChange(
          path: sibling,
          type: FileChangeType.modified,
          timestamp: DateTime.now(),
        ));
      }
      return;
    }

    FileChangeType? changeType;
    switch (event.type) {
      case ChangeType.ADD:
        changeType = FileChangeType.added;
        break;
      case ChangeType.REMOVE:
        changeType = FileChangeType.removed;
        break;
      case ChangeType.MODIFY:
        changeType = FileChangeType.modified;
        break;
    }

    if (changeType != null) {
      final fileChange = FileChange(
        path: path,
        type: changeType,
        timestamp: DateTime.now(),
      );

      _addPendingChange(fileChange);
    }
  }

  void _addPendingChange(FileChange change) {
    _pendingChanges.add(change);

    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounceDelay, () {
      _flushPendingChanges();
    });
  }

  void _flushPendingChanges() {
    if (_disposed || _changeController.isClosed || _pendingChanges.isEmpty) {
      return;
    }

    final changes = List<FileChange>.from(_pendingChanges);
    _pendingChanges.clear();

    _changeController.add(changes);
  }

  bool _isAudioFile(String path) {
    final dotIndex = path.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex == path.length - 1) {
      return false;
    }
    final extension = path.toLowerCase().substring(dotIndex);
    return FileScanner.supportedExtensions.contains(extension);
  }

  bool _isTemporaryFile(String path) {
    final fileName = path.split(Platform.pathSeparator).last.toLowerCase();
    return fileName.startsWith('.') ||
        fileName.endsWith('.tmp') ||
        fileName.endsWith('.partial') ||
        fileName.endsWith('.download');
  }

  bool _isLyricsFile(String path) {
    final extension = p.extension(path).toLowerCase();
    return extension == '.lrc' || extension == '.txt';
  }

  /// The audio file a sidecar belongs to: same base name (as
  /// [LyricsExtractor.findSidecarFile] requires), any audio extension.
  String? _findSiblingAudioFile(String lyricsPath) {
    try {
      final base = p.basenameWithoutExtension(lyricsPath);
      for (final entity
          in Directory(p.dirname(lyricsPath)).listSync(followLinks: false)) {
        if (entity is File &&
            p.basenameWithoutExtension(entity.path) == base &&
            _isAudioFile(entity.path)) {
          return entity.path;
        }
      }
    } catch (_) {}
    return null;
  }

  void dispose() {
    _disposed = true;
    stopWatching();
    _changeController.close();
  }
}
