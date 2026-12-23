/// Wire models for Ariami Connect.
///
/// Connect messages contain catalog metadata, never stream URLs or session
/// tokens. Every playback device requests its own short-lived stream ticket.
library;

import 'dart:collection';
import 'dart:typed_data';

/// Protocol versions this client can speak, in preference order.
///
class AriamiConnectProtocol {
  static const int v2 = 2;
  static const int v3 = 3;
  static const List<int> supportedVersions = <int>[v3, v2];
}

/// Repeat-one belongs to the currently selected track. An explicit track
/// change keeps repeating enabled, but widens it back to the whole queue.
String repeatModeAfterExplicitTrackChange(String repeatMode) =>
    repeatMode == 'one' ? 'all' : repeatMode;

class AriamiConnectMessageType {
  static const hello = 'connect_hello';
  static const welcome = 'connect_welcome';
  static const devices = 'connect_devices';
  static const queue = 'connect_queue';
  static const state = 'connect_state';
  static const command = 'connect_command';
  static const commandResult = 'connect_command_result';
  static const transfer = 'connect_transfer';
  static const transferResult = 'connect_transfer_result';
  static const rename = 'connect_rename';
  static const error = 'connect_error';
}

/// Optional playback behaviours negotiated independently of the wire version.
///
/// Feature negotiation lets upgraded peers add fields without sending them to
/// older strict snapshot decoders that still speak the same Connect version.
class AriamiConnectFeature {
  static const preserveCastHandoff = 'preserve_cast_handoff';
  static const fastQueueSync = 'fast_queue_sync';

  static const supported = <String>{preserveCastHandoff, fastQueueSync};
}

/// Float comparison epsilon for volume changes (absorbs Cast float32 jitter).
const double kConnectVolumeEpsilon = 0.005;

/// Sized to fit the largest supported 5,000-track state and `play_context`
/// messages (about 7.63 MB measured). Eight MiB keeps that maximum valid while
/// putting a hard ceiling in front of JSON decoding.
const int kMaxConnectRawMessageBytes = 8 * 1024 * 1024;

/// A session may have only this many controller commands awaiting a result.
const int kMaxPendingConnectCommands = 64;

/// Completed command results are retained for bounded replay/idempotence.
const int kMaxCompletedConnectCommands = 256;

const int kMaxConnectCommandIdLength = 128;
const int kMaxConnectSourceIdLength = 512;
const int kMaxConnectTrackFields = 20;
const int kMaxConnectTrackFieldNameLength = 40;
const int kMaxConnectTrackStringLength = 1024;

/// Longest string accepted anywhere in a Connect payload. It stays above every
/// per-field track maximum so generic shape validation can never reject
/// metadata that the track rules accept.
const int kMaxConnectStringLength = 2048;

/// Checks the encoded UTF-8 byte ceiling without allocating a buffer.
bool isConnectRawMessageWithinLimit(Object? raw) {
  if (raw is! String) return false;
  final length = raw.length;
  if (length > kMaxConnectRawMessageBytes) return false;
  if (length * 3 <= kMaxConnectRawMessageBytes) return true;
  return _utf8ByteLengthWithinLimit(raw, kMaxConnectRawMessageBytes);
}

bool _utf8ByteLengthWithinLimit(String value, int limit) {
  var bytes = 0;
  final length = value.length;
  for (var i = 0; i < length; i++) {
    final cu = value.codeUnitAt(i);
    if (cu <= 0x7F) {
      bytes += 1;
    } else if (cu <= 0x7FF) {
      bytes += 2;
    } else if (cu >= 0xD800 && cu <= 0xDBFF && i + 1 < length) {
      final next = value.codeUnitAt(i + 1);
      if (next >= 0xDC00 && next <= 0xDFFF) {
        bytes += 4;
        i++;
      } else {
        bytes += 3;
      }
    } else {
      bytes += 3;
    }
    if (bytes > limit) return false;
  }
  return true;
}

/// Longest device display name accepted by the server and rename UIs.
const int kMaxDeviceDisplayNameLength = 40;

/// Normalizes a user-chosen device display name for storage and broadcast:
/// control characters become spaces, runs of whitespace collapse, and the
/// result is trimmed and capped at [kMaxDeviceDisplayNameLength]. Returns
/// null when nothing visible remains, so callers can reject the input.
String? normalizeDeviceDisplayName(String? raw) {
  if (raw == null) return null;
  var name = raw
      .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (name.length > kMaxDeviceDisplayNameLength) {
    name = name.substring(0, kMaxDeviceDisplayNameLength).trim();
  }
  return name.isEmpty ? null : name;
}

class AriamiConnectCommand {
  static const play = 'play';
  static const pause = 'pause';
  static const toggle = 'toggle';
  static const next = 'next';
  static const previous = 'previous';
  static const seek = 'seek';
  static const setVolume = 'set_volume';
  static const toggleShuffle = 'toggle_shuffle';
  static const cycleRepeat = 'cycle_repeat';

  /// Jumps the active device to an absolute index within the queue it last
  /// published, so a controller can start any track from the mirrored queue.
  static const playQueueIndex = 'play_queue_index';

  /// Replaces the active device's queue with the snapshot in the arguments
  /// and starts it, so browsing on a controller plays on the remote device
  /// (Spotify-style) instead of yanking playback to the controller.
  static const playContext = 'play_context';

  /// Removes the track at an absolute index within the queue the active
  /// device last published, so a controller can edit the mirrored queue.
  /// Arguments: `index` (int) and `id` (String) — the track id the
  /// controller saw at that index, guarding against stale snapshots.
  static const removeQueueIndex = 'remove_queue_index';

  /// Re-inserts a track at an absolute index within the active device's
  /// published queue — a controller's undo of [removeQueueIndex].
  /// Arguments: `index` (int) and `track` (catalog-metadata map).
  static const insertQueueTrack = 'insert_queue_track';

  /// Removes every queue entry except the currently playing track atomically.
  /// This avoids index races from sending several remove commands at once.
  static const clearQueue = 'clear_queue';

  static const supported = <String>{
    play,
    pause,
    toggle,
    next,
    previous,
    seek,
    setVolume,
    toggleShuffle,
    cycleRepeat,
    playQueueIndex,
    playContext,
    removeQueueIndex,
    insertQueueTrack,
    clearQueue,
  };

  /// Playback engines that do not expose programmatic volume control still
  /// support every other Connect command. Controllers may send [setVolume]
  /// to another capable device; this set describes only commands executable
  /// by the device advertising it.
  static const supportedWithoutVolume = <String>{
    play,
    pause,
    toggle,
    next,
    previous,
    seek,
    toggleShuffle,
    cycleRepeat,
    playQueueIndex,
    playContext,
    removeQueueIndex,
    insertQueueTrack,
    clearQueue,
  };
}

/// Rejects hostile or accidentally recursive Connect data before a handler
/// walks it. Command-specific validation below applies tighter shapes.
void validateConnectJsonShape(
  Object? value, {
  int depth = 0,
  int maxDepth = 7,
}) {
  if (depth > maxDepth) {
    throw const FormatException('Connect payload is nested too deeply');
  }
  if (value == null || value is bool || value is num) return;
  if (value is String) {
    if (value.length > kMaxConnectStringLength) {
      throw const FormatException(
          'Connect payload contains an oversized string');
    }
    return;
  }
  if (value is List) {
    if (value.length > AriamiPlaybackSnapshot.maxQueueLength) {
      throw const FormatException('Connect payload contains an oversized list');
    }
    for (final item in value) {
      validateConnectJsonShape(item, depth: depth + 1, maxDepth: maxDepth);
    }
    return;
  }
  if (value is Map) {
    if (value.length > 32) {
      throw const FormatException('Connect payload contains too many fields');
    }
    for (final entry in value.entries) {
      if (entry.key is! String || (entry.key as String).length > 64) {
        throw const FormatException(
            'Connect payload contains an invalid field');
      }
      validateConnectJsonShape(
        entry.value,
        depth: depth + 1,
        maxDepth: maxDepth,
      );
    }
    return;
  }
  throw const FormatException('Connect payload contains an invalid value');
}

/// Validates one catalog track.
///
/// The P0 corpus sized a synthetic worst case, not real tags, and its
/// per-field lengths are far too tight to enforce: a single over-long title
/// anywhere in a queue rejects the whole publication, and the scanner never
/// truncates what it reads from a file. Real libraries carry 200-character
/// medley titles today. These maxima therefore keep several times the measured
/// headroom; [kMaxConnectRawMessageBytes] and [kMaxConnectTrackFields] remain
/// the bounds that actually cap memory.
Map<String, dynamic> validateConnectTrackPayload(Object? raw) {
  if (raw is! Map || raw.length > kMaxConnectTrackFields) {
    throw const FormatException('Invalid Connect track');
  }
  final copy = <String, dynamic>{};
  String? id;
  for (final entry in raw.entries) {
    final key = entry.key;
    if (key is! String || key.length > kMaxConnectTrackFieldNameLength) {
      throw const FormatException('Invalid Connect track field');
    }
    final value = entry.value;
    if (value is String) {
      final maximum = switch (key) {
        'id' || 'albumId' || 'modifiedTime' => 64,
        'genre' => 256,
        'title' || 'album' || 'artist' || 'albumArtist' => 512,
        _ => kMaxConnectTrackStringLength,
      };
      if (value.length > maximum) {
        throw FormatException('Connect track $key is too long');
      }
      if (key == 'id') id = value;
    } else if (value != null && value is! num && value is! bool) {
      throw const FormatException('Invalid nested Connect track metadata');
    }
    copy[key] = value;
  }
  if (id == null || id.isEmpty) {
    throw const FormatException('Invalid Connect track');
  }
  return UnmodifiableMapView<String, dynamic>(copy);
}

bool _isBoundedConnectInt(Object? value, int min, int max) =>
    value is num &&
    value.isFinite &&
    value == value.toInt() &&
    value >= min &&
    value <= max;

const Set<String> _kConnectSplitStateScalarKeys = <String>{
  'currentIndex',
  'positionMs',
  'durationMs',
  'isPlaying',
  'shuffle',
  'repeatMode',
  'volume',
  'castDeviceName',
  'updatedAt',
};

const Set<String> _kConnectSplitStateEnvelopeKeys = <String>{
  ..._kConnectSplitStateScalarKeys,
  'queueCounter',
  'ownerEpoch',
  'semanticGeneration',
  'stateRevision',
};

/// Validates scalar playback fields for v3 `connect_state` and `fast_queue_sync`
/// inline state without touching or copying the queue.
void validateConnectSplitStatePayload(
  Map<String, dynamic> data, {
  bool allowEnvelopeKeys = true,
}) {
  final allowed = allowEnvelopeKeys
      ? _kConnectSplitStateEnvelopeKeys
      : _kConnectSplitStateScalarKeys;
  if (!allowed.containsAll(data.keys)) {
    throw const FormatException('Invalid Connect state fields');
  }
  final castDeviceName = data['castDeviceName'];
  if (castDeviceName != null &&
      (castDeviceName is! String || castDeviceName.length > 256)) {
    throw const FormatException('Invalid Connect cast device name');
  }
  if ((data.containsKey('currentIndex') &&
          !_isBoundedConnectInt(
            data['currentIndex'],
            -1,
            AriamiPlaybackSnapshot.maxQueueLength - 1,
          )) ||
      (data.containsKey('positionMs') &&
          !_isBoundedConnectInt(data['positionMs'], 0, 86400000)) ||
      (data.containsKey('durationMs') &&
          !_isBoundedConnectInt(data['durationMs'], 0, 86400000)) ||
      (data.containsKey('isPlaying') && data['isPlaying'] is! bool) ||
      (data.containsKey('shuffle') && data['shuffle'] is! bool)) {
    throw const FormatException('Invalid Connect snapshot state');
  }
  final repeatMode = data['repeatMode'];
  if (repeatMode != null && !const {'off', 'all', 'one'}.contains(repeatMode)) {
    throw const FormatException('Invalid Connect repeat mode');
  }
  final volume = data['volume'];
  if (volume != null &&
      (volume is! num || !volume.isFinite || volume < 0 || volume > 1)) {
    throw const FormatException('Invalid Connect volume');
  }
  final updatedAt = data['updatedAt'];
  if (updatedAt != null &&
      (updatedAt is! String ||
          updatedAt.length > 64 ||
          DateTime.tryParse(updatedAt) == null)) {
    throw const FormatException('Invalid Connect timestamp');
  }
}

/// Validates and parses a complete v2 snapshot in a single pass.
AriamiPlaybackSnapshot parseValidatedConnectSnapshot(
  Object? raw, {
  DateTime? updatedAt,
}) {
  if (raw is! Map) throw const FormatException('Missing snapshot');
  final snapshot = Map<String, dynamic>.from(raw);
  const allowed = <String>{
    'queue',
    'backingOrder',
    'sourceId',
    ..._kConnectSplitStateScalarKeys,
  };
  if (!allowed.containsAll(snapshot.keys)) {
    throw const FormatException('Invalid Connect snapshot fields');
  }
  final rawQueue = snapshot['queue'];
  if (rawQueue is! List ||
      rawQueue.length > AriamiPlaybackSnapshot.maxQueueLength) {
    throw const FormatException('Connect queue is too large');
  }
  final queue =
      rawQueue.map(validateConnectTrackPayload).toList(growable: false);
  final backingOrder = validateConnectBackingOrder(
    snapshot['backingOrder'],
    queue.length,
  );
  final sourceId = snapshot['sourceId'];
  if (sourceId != null &&
      (sourceId is! String || sourceId.length > kMaxConnectSourceIdLength)) {
    throw const FormatException('Invalid Connect source');
  }
  validateConnectSplitStatePayload(
    <String, dynamic>{
      for (final key in _kConnectSplitStateScalarKeys)
        if (snapshot.containsKey(key)) key: snapshot[key],
    },
    allowEnvelopeKeys: false,
  );
  return AriamiPlaybackSnapshot.fromSplitState(
    snapshot,
    queue: List<Map<String, dynamic>>.unmodifiable(queue),
    backingOrder: backingOrder,
    sourceId: sourceId as String?,
    updatedAt: updatedAt,
  );
}

/// Validates the complete snapshot shape used only by v2 state, handoff and
/// `play_context`. The latter deliberately fails as one bounded message; it is
/// not chunked or uploaded out of band.
Map<String, dynamic> validateConnectSnapshotPayload(Object? raw) {
  final parsed = parseValidatedConnectSnapshot(raw);
  final hasBackingOrder = raw is Map && raw.containsKey('backingOrder');
  return Map<String, dynamic>.unmodifiable(
    parsed.toJson(includeBackingOrder: hasBackingOrder),
  );
}

/// Returns an immutable, normalized argument map for a supported command.
/// Every command has an explicit shape so arbitrary nesting cannot hide below
/// an otherwise small envelope.
Map<String, dynamic> validateConnectCommandArguments(
  String command,
  Object? raw,
) {
  if (raw is! Map) throw const FormatException('Invalid command arguments');
  final arguments = Map<String, dynamic>.from(raw);

  void requireKeys(Set<String> keys) {
    if (arguments.length != keys.length || !keys.containsAll(arguments.keys)) {
      throw const FormatException('Invalid command arguments');
    }
  }

  int requireInt(String key, {required int min, required int max}) {
    final value = arguments[key];
    if (value is! num || !value.isFinite || value != value.toInt()) {
      throw const FormatException('Invalid command arguments');
    }
    final integer = value.toInt();
    if (integer < min || integer > max) {
      throw const FormatException('Invalid command arguments');
    }
    return integer;
  }

  switch (command) {
    case AriamiConnectCommand.play:
    case AriamiConnectCommand.pause:
    case AriamiConnectCommand.toggle:
    case AriamiConnectCommand.next:
    case AriamiConnectCommand.previous:
    case AriamiConnectCommand.toggleShuffle:
    case AriamiConnectCommand.cycleRepeat:
    case AriamiConnectCommand.clearQueue:
      requireKeys(const <String>{});
      return const <String, dynamic>{};
    case AriamiConnectCommand.seek:
      requireKeys(const <String>{'positionMs'});
      return Map<String, dynamic>.unmodifiable(<String, dynamic>{
        'positionMs': requireInt('positionMs', min: 0, max: 86400000),
      });
    case AriamiConnectCommand.setVolume:
      requireKeys(const <String>{'volume'});
      final volume = arguments['volume'];
      if (volume is! num || !volume.isFinite || volume < 0 || volume > 1) {
        throw const FormatException('Invalid command arguments');
      }
      return Map<String, dynamic>.unmodifiable(<String, dynamic>{
        'volume': volume.toDouble(),
      });
    case AriamiConnectCommand.playQueueIndex:
      requireKeys(const <String>{'index'});
      return Map<String, dynamic>.unmodifiable(<String, dynamic>{
        'index': requireInt(
          'index',
          min: 0,
          max: AriamiPlaybackSnapshot.maxQueueLength - 1,
        ),
      });
    case AriamiConnectCommand.removeQueueIndex:
      requireKeys(const <String>{'index', 'id'});
      final id = arguments['id'];
      if (id is! String || id.isEmpty || id.length > 64) {
        throw const FormatException('Invalid command arguments');
      }
      return Map<String, dynamic>.unmodifiable(<String, dynamic>{
        'index': requireInt(
          'index',
          min: 0,
          max: AriamiPlaybackSnapshot.maxQueueLength - 1,
        ),
        'id': id,
      });
    case AriamiConnectCommand.insertQueueTrack:
      requireKeys(const <String>{'index', 'track'});
      return Map<String, dynamic>.unmodifiable(<String, dynamic>{
        'index': requireInt(
          'index',
          min: 0,
          max: AriamiPlaybackSnapshot.maxQueueLength,
        ),
        'track': validateConnectTrackPayload(arguments['track']),
      });
    case AriamiConnectCommand.playContext:
      requireKeys(const <String>{'snapshot'});
      return Map<String, dynamic>.unmodifiable(<String, dynamic>{
        'snapshot': validateConnectSnapshotPayload(arguments['snapshot']),
      });
    default:
      throw const FormatException('Unsupported Connect command');
  }
}

/// Recursively freezes a JSON payload before the hub retains it for later
/// delivery. This prevents a caller-owned map from mutating in-flight work.
Object? immutableConnectJson(Object? value) {
  if (value is Map) {
    return Map<String, dynamic>.unmodifiable(<String, dynamic>{
      for (final entry in value.entries)
        entry.key as String: immutableConnectJson(entry.value),
    });
  }
  if (value is List) {
    return List<Object?>.unmodifiable(value.map(immutableConnectJson));
  }
  return value;
}

class AriamiConnectDevice {
  const AriamiConnectDevice({
    required this.id,
    required this.name,
    required this.type,
    required this.canPlay,
    required this.connectedAt,
    this.isActive = false,
    this.supportedCommands = AriamiConnectCommand.supported,
  });

  final String id;
  final String name;
  final String type;
  final bool canPlay;
  final DateTime connectedAt;
  final bool isActive;
  final Set<String> supportedCommands;

  factory AriamiConnectDevice.fromJson(Map<String, dynamic> json) =>
      AriamiConnectDevice(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Unknown device',
        type: json['type'] as String? ?? 'unknown',
        canPlay: json['canPlay'] as bool? ?? false,
        connectedAt: DateTime.tryParse(json['connectedAt'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        isActive: json['isActive'] as bool? ?? false,
        supportedCommands: _readSupportedConnectCommands(json),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'type': type,
        'canPlay': canPlay,
        'connectedAt': connectedAt.toUtc().toIso8601String(),
        'isActive': isActive,
        'supportedCommands': supportedCommands.toList(growable: false)..sort(),
      };
}

Set<String> _readSupportedConnectCommands(Map<String, dynamic> json) {
  if (!json.containsKey('supportedCommands')) {
    return AriamiConnectCommand.supported;
  }
  final raw = json['supportedCommands'];
  if (raw is! List) return const <String>{};
  return Set<String>.unmodifiable(
    raw.whereType<String>().where(AriamiConnectCommand.supported.contains),
  );
}

class AriamiPlaybackSnapshot {
  factory AriamiPlaybackSnapshot({
    required List<Map<String, dynamic>> queue,
    List<int>? backingOrder,
    required int currentIndex,
    required int positionMs,
    required int durationMs,
    required bool isPlaying,
    required bool shuffle,
    required String repeatMode,
    required double volume,
    String? sourceId,
    String? castDeviceName,
    DateTime? updatedAt,
  }) {
    return AriamiPlaybackSnapshot._validated(
      queue: queue,
      backingOrder: validateConnectBackingOrder(backingOrder, queue.length),
      currentIndex: currentIndex,
      positionMs: positionMs,
      durationMs: durationMs,
      isPlaying: isPlaying,
      shuffle: shuffle,
      repeatMode: repeatMode,
      volume: volume,
      sourceId: sourceId,
      castDeviceName: castDeviceName,
      updatedAt: updatedAt,
    );
  }

  AriamiPlaybackSnapshot._validated({
    required this.queue,
    required this.backingOrder,
    required this.currentIndex,
    required this.positionMs,
    required this.durationMs,
    required this.isPlaying,
    required this.shuffle,
    required this.repeatMode,
    required this.volume,
    required this.sourceId,
    this.castDeviceName,
    required this.updatedAt,
  });

  /// Builds from queue data already owned and validated by a playback engine.
  /// The list identities are retained so Connect can cache queue fingerprints
  /// across position-only snapshots.
  factory AriamiPlaybackSnapshot.fromValidatedQueue({
    required List<Map<String, dynamic>> queue,
    required List<int> backingOrder,
    required int currentIndex,
    required int positionMs,
    required int durationMs,
    required bool isPlaying,
    required bool shuffle,
    required String repeatMode,
    required double volume,
    String? sourceId,
    String? castDeviceName,
    DateTime? updatedAt,
  }) {
    if (queue.length > maxQueueLength || backingOrder.length != queue.length) {
      throw const FormatException('Invalid Connect queue state');
    }
    return AriamiPlaybackSnapshot._validated(
      queue: queue,
      backingOrder: backingOrder,
      currentIndex: currentIndex,
      positionMs: positionMs,
      durationMs: durationMs,
      isPlaying: isPlaying,
      shuffle: shuffle,
      repeatMode: repeatMode,
      volume: volume,
      sourceId: sourceId,
      castDeviceName: castDeviceName,
      updatedAt: updatedAt,
    );
  }

  static const maxQueueLength = 5000;

  final List<Map<String, dynamic>> queue;

  /// Positional permutation into [queue] that reconstructs the pre-shuffle
  /// order. Positions, rather than track IDs, keep duplicate occurrences
  /// distinct across handoffs.
  final List<int> backingOrder;
  final int currentIndex;
  final int positionMs;
  final int durationMs;
  final bool isPlaying;
  final bool shuffle;
  final String repeatMode;
  final double volume;
  final String? sourceId;
  final String? castDeviceName;
  final DateTime? updatedAt;

  String? get currentTrackId {
    if (currentIndex < 0 || currentIndex >= queue.length) return null;
    return queue[currentIndex]['id'] as String?;
  }

  factory AriamiPlaybackSnapshot.fromJson(Map<String, dynamic> json) {
    final rawQueue = json['queue'] as List<dynamic>? ?? const <dynamic>[];
    if (rawQueue.length > maxQueueLength) {
      throw const FormatException('Connect queue is too large');
    }
    final queue = rawQueue
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .where((item) => (item['id'] as String? ?? '').isNotEmpty)
        .toList(growable: false);
    final rawIndex = (json['currentIndex'] as num?)?.toInt() ?? -1;
    final currentIndex =
        queue.isEmpty ? -1 : rawIndex.clamp(0, queue.length - 1);
    return AriamiPlaybackSnapshot(
      queue: queue,
      backingOrder: validateConnectBackingOrder(
        json['backingOrder'],
        queue.length,
      ),
      currentIndex: currentIndex,
      positionMs:
          ((json['positionMs'] as num?)?.toInt() ?? 0).clamp(0, 86400000),
      durationMs:
          ((json['durationMs'] as num?)?.toInt() ?? 0).clamp(0, 86400000),
      isPlaying: json['isPlaying'] as bool? ?? false,
      shuffle: json['shuffle'] as bool? ?? false,
      repeatMode: switch (json['repeatMode']) {
        'all' => 'all',
        'one' => 'one',
        _ => 'off',
      },
      volume: ((json['volume'] as num?)?.toDouble() ?? 1).clamp(0.0, 1.0),
      sourceId: json['sourceId'] as String?,
      castDeviceName: json['castDeviceName'] as String?,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    );
  }

  /// Decodes a v3 progress message while retaining the already-validated
  /// queue objects received in the matching `connect_queue` message.
  ///
  /// A normal progress tick changes only scalar playback state. Copying every
  /// track map and revalidating the full backing permutation on each tick puts
  /// queue-sized work back on Flutter's UI isolate, defeating the v3 split.
  factory AriamiPlaybackSnapshot.fromSplitState(
    Map<String, dynamic> json, {
    required List<Map<String, dynamic>> queue,
    required List<int> backingOrder,
    required String? sourceId,
    String? castDeviceName,
    DateTime? updatedAt,
  }) {
    if (queue.length > maxQueueLength || backingOrder.length != queue.length) {
      throw const FormatException('Invalid Connect queue state');
    }
    final rawIndex = (json['currentIndex'] as num?)?.toInt() ?? -1;
    return AriamiPlaybackSnapshot._validated(
      queue: queue,
      backingOrder: backingOrder,
      currentIndex: queue.isEmpty ? -1 : rawIndex.clamp(0, queue.length - 1),
      positionMs:
          ((json['positionMs'] as num?)?.toInt() ?? 0).clamp(0, 86400000),
      durationMs:
          ((json['durationMs'] as num?)?.toInt() ?? 0).clamp(0, 86400000),
      isPlaying: json['isPlaying'] as bool? ?? false,
      shuffle: json['shuffle'] as bool? ?? false,
      repeatMode: switch (json['repeatMode']) {
        'all' => 'all',
        'one' => 'one',
        _ => 'off',
      },
      volume: ((json['volume'] as num?)?.toDouble() ?? 1).clamp(0.0, 1.0),
      sourceId: sourceId,
      castDeviceName: castDeviceName ?? json['castDeviceName'] as String?,
      updatedAt:
          updatedAt ?? DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    );
  }

  AriamiPlaybackSnapshot compensated(DateTime now) {
    final timestamp = updatedAt;
    if (!isPlaying || timestamp == null) return this;
    final elapsed = now.toUtc().difference(timestamp.toUtc()).inMilliseconds;
    if (elapsed <= 0) return this;
    final maximum = durationMs > 0 ? durationMs : 86400000;
    // The compensated position is now anchored at [now]. Handoffs pass through
    // several stages (hub prepare, target prepare, hub commit, target commit),
    // and retaining the original timestamp makes every stage add the same
    // elapsed interval again. That compounds playback drift and can push the
    // target to the end of the track, causing an unexpected skip.
    return copyWith(
      positionMs: (positionMs + elapsed).clamp(0, maximum),
      updatedAt: now.toUtc(),
    );
  }

  AriamiPlaybackSnapshot copyWith({
    int? positionMs,
    bool? isPlaying,
    String? repeatMode,
    double? volume,
    String? castDeviceName,
    bool clearCastDeviceName = false,
    DateTime? updatedAt,
  }) =>
      AriamiPlaybackSnapshot._validated(
        queue: queue,
        backingOrder: backingOrder,
        currentIndex: currentIndex,
        positionMs: positionMs ?? this.positionMs,
        durationMs: durationMs,
        isPlaying: isPlaying ?? this.isPlaying,
        shuffle: shuffle,
        repeatMode: repeatMode ?? this.repeatMode,
        volume: volume ?? this.volume,
        sourceId: sourceId,
        castDeviceName: clearCastDeviceName
            ? null
            : (castDeviceName ?? this.castDeviceName),
        updatedAt: updatedAt ?? this.updatedAt,
      );

  /// Version-2 snapshot encoding. [includeBackingOrder] is used by upgraded handoff
  /// payloads and by validateConnectSnapshotPayload for v2 state/play_context
  /// snapshots carrying backingOrder; ordinary v2 state remains byte-shape
  /// compatible and cannot claim an order it never supplied.
  Map<String, dynamic> toJson({bool includeBackingOrder = false}) =>
      <String, dynamic>{
        'queue': queue,
        if (includeBackingOrder) 'backingOrder': backingOrder,
        'currentIndex': currentIndex,
        'positionMs': positionMs,
        'durationMs': durationMs,
        'isPlaying': isPlaying,
        'shuffle': shuffle,
        'repeatMode': repeatMode,
        'volume': volume,
        if (sourceId != null) 'sourceId': sourceId,
        if (castDeviceName != null) 'castDeviceName': castDeviceName,
        'updatedAt': (updatedAt ?? DateTime.now().toUtc()).toIso8601String(),
      };

  /// Computed once per snapshot. Publishing consults the fingerprint several
  /// times per progress tick, and canonicalizing a full queue is far too
  /// expensive to repeat on the playback device's UI isolate.
  late final String queueFingerprint = canonicalConnectQueueFingerprint(
    queue: queue,
    backingOrder: backingOrder,
    sourceId: sourceId,
  );
}

/// Returns a complete permutation for [length], defaulting absent v2 data to
/// identity order. Malformed positional data is rejected rather than silently
/// corrupting shuffle restoration.
List<int> validateConnectBackingOrder(Object? raw, int length) {
  if (raw == null) {
    return List<int>.unmodifiable(List<int>.generate(length, (i) => i));
  }
  if (raw is! List || raw.length != length) {
    throw const FormatException('Invalid Connect backing order');
  }
  final order = List<int>.filled(length, 0);
  final seen = Uint8List(length);
  for (var i = 0; i < length; i++) {
    final value = raw[i];
    if (value is! num || !value.isFinite) {
      throw const FormatException('Invalid Connect backing order');
    }
    final index = value.toInt();
    if (value != index || index < 0 || index >= length || seen[index] != 0) {
      throw const FormatException('Invalid Connect backing order');
    }
    seen[index] = 1;
    order[i] = index;
  }
  return UnmodifiableListView<int>(order);
}

/// Converts a play order — queue indices in resolved play order — into the
/// backing order the wire carries: positions into the resolved array, listed
/// in backing-queue order. Indices the play order never references are
/// dropped, so the result stays a complete permutation of what was resolved.
List<int> connectBackingOrderFor(List<int> resolvedOrder, int queueLength) {
  final positions = List<int>.filled(queueLength, -1);
  for (var position = 0; position < resolvedOrder.length; position++) {
    final queueIndex = resolvedOrder[position];
    if (positions[queueIndex] < 0) positions[queueIndex] = position;
  }
  return positions.where((position) => position >= 0).toList(growable: false);
}

/// Stable 32-char 128-bit hex digest of the canonical queue identity.
/// Uses JS-safe 32-bit masked arithmetic (`<= 21-bit` inner multipliers so
/// `h * prime < 2^53`) to guarantee bit-exact parity across Dart VM, Wasm, and
/// JS without allocating intermediate maps or multi-megabyte strings.
String canonicalConnectQueueFingerprint({
  required List<Map<String, dynamic>> queue,
  required List<int> backingOrder,
  required String? sourceId,
}) {
  final hasher = _CanonicalHash128();
  hasher.mixWord(0x51); // 'Q'
  hasher.writeValue(sourceId);
  hasher.writeIntList(backingOrder);
  hasher.mixWord(queue.length);
  for (var i = 0; i < queue.length; i++) {
    hasher.writeMap(queue[i]);
  }
  return hasher.finish();
}

/// Stable 32-char 128-bit hex digest of any canonical JSON-like Connect value
/// (used for bounded command payload deduplication).
String canonicalConnectValueFingerprint(Object? value) {
  final hasher = _CanonicalHash128();
  hasher.writeValue(value);
  return hasher.finish();
}

/// Fast streaming 128-bit non-cryptographic canonical hasher.
///
/// Inner-loop multiplies keep one operand `<= 0x1FFFFF` (21 bits) so every
/// intermediate product fits strictly below `2^53` (exact in IEEE-754 double),
/// guaranteeing identical digests on Dart VM and `dart2js`.
class _CanonicalHash128 {
  static const int _mask32 = 0xFFFFFFFF;
  static const int _p0 = 0x0019E377; // 1696631 (odd, < 2^21)
  static const int _p1 = 0x00185EB3; // 1597107 (odd, < 2^21)
  static const int _p2 = 0x001C2B2B; // 1846059 (odd, < 2^21)
  static const int _p3 = 0x0015A4E5; // 1418469 (odd, < 2^21)

  int _h0 = 0x811C9DC5;
  int _h1 = 0x9E3779B9;
  int _h2 = 0x85EBCA6B;
  int _h3 = 0xC2B2AE35;
  int _words = 0;
  List<String>? _cachedSortedKeys;
  final List<Object?> _cachedValues = <Object?>[];
  bool _inCachedMap = false;

  void mixWord(int word) {
    final w = word & _mask32;
    final slot = _words++ & 3;
    if (slot == 0) {
      _h0 = ((_h0 ^ w) * _p0) & _mask32;
    } else if (slot == 1) {
      _h1 = ((_h1 ^ w) * _p1) & _mask32;
    } else if (slot == 2) {
      _h2 = ((_h2 ^ w) * _p2) & _mask32;
    } else {
      _h3 = ((_h3 ^ w) * _p3) & _mask32;
    }
  }

  void writeIntList(List<int> values) {
    final len = values.length;
    mixWord(0x49000000 ^ len);
    var h0 = _h0, h1 = _h1, h2 = _h2, h3 = _h3;
    var i = 0;
    final quadLen = len & ~3;
    while (i < quadLen) {
      h0 = ((h0 ^ (values[i] & _mask32)) * _p0) & _mask32;
      h1 = ((h1 ^ (values[i + 1] & _mask32)) * _p1) & _mask32;
      h2 = ((h2 ^ (values[i + 2] & _mask32)) * _p2) & _mask32;
      h3 = ((h3 ^ (values[i + 3] & _mask32)) * _p3) & _mask32;
      i += 4;
    }
    _h0 = h0;
    _h1 = h1;
    _h2 = h2;
    _h3 = h3;
    _words += quadLen;
    while (i < len) {
      mixWord(values[i++]);
    }
  }

  void writeString(String value) {
    final len = value.length;
    mixWord(0x53000000 ^ len);
    var h0 = _h0, h1 = _h1, h2 = _h2, h3 = _h3;
    var i = 0;
    final octLen = len & ~7;
    while (i < octLen) {
      final w0 = (value.codeUnitAt(i) << 16) | value.codeUnitAt(i + 1);
      final w1 = (value.codeUnitAt(i + 2) << 16) | value.codeUnitAt(i + 3);
      final w2 = (value.codeUnitAt(i + 4) << 16) | value.codeUnitAt(i + 5);
      final w3 = (value.codeUnitAt(i + 6) << 16) | value.codeUnitAt(i + 7);
      h0 = ((h0 ^ w0) * _p0) & _mask32;
      h1 = ((h1 ^ w1) * _p1) & _mask32;
      h2 = ((h2 ^ w2) * _p2) & _mask32;
      h3 = ((h3 ^ w3) * _p3) & _mask32;
      i += 8;
    }
    _h0 = ((h0 + h3) & _mask32);
    _h1 = ((h1 + h0) & _mask32);
    _h2 = ((h2 + h1) & _mask32);
    _h3 = ((h3 + h2) & _mask32);
    _words += octLen >> 1;
    while (i + 1 < len) {
      mixWord((value.codeUnitAt(i) << 16) | value.codeUnitAt(i + 1));
      i += 2;
    }
    if (i < len) {
      mixWord(value.codeUnitAt(i) << 16);
    }
  }

  void writeMap(Map<Object?, Object?> map) {
    final length = map.length;
    mixWord(0x4D000000 ^ length);
    if (length == 0) return;
    final cached = _inCachedMap ? null : _cachedSortedKeys;
    if (cached != null && cached.length == length) {
      if (_cachedValues.length < length) {
        _cachedValues.length = length;
      }
      var allMatch = true;
      for (var i = 0; i < length; i++) {
        final key = cached[i];
        final v = map[key];
        if (v == null && !map.containsKey(key)) {
          allMatch = false;
          break;
        }
        _cachedValues[i] = v;
      }
      if (allMatch) {
        _inCachedMap = true;
        try {
          for (var i = 0; i < length; i++) {
            writeString(cached[i]);
            writeValue(_cachedValues[i]);
          }
        } finally {
          _inCachedMap = false;
        }
        return;
      }
    }
    final keys = <String>[];
    for (final key in map.keys) {
      keys.add('$key');
    }
    keys.sort();
    _cachedSortedKeys = keys;
    for (var i = 0; i < keys.length; i++) {
      final key = keys[i];
      writeString(key);
      writeValue(map[key]);
    }
  }

  void writeValue(Object? value) {
    if (value == null) {
      mixWord(0x4E);
    } else if (value is bool) {
      mixWord(value ? 0x54 : 0x46);
    } else if (value is int) {
      _writeIntValue(value);
    } else if (value is double) {
      if (value.isFinite && value == value.toInt()) {
        _writeIntValue(value.toInt());
      } else {
        mixWord(0x64);
        writeString(value.toString());
      }
    } else if (value is String) {
      writeString(value);
    } else if (value is List) {
      final len = value.length;
      mixWord(0x4C000000 ^ len);
      for (var i = 0; i < len; i++) {
        writeValue(value[i]);
      }
    } else if (value is Map) {
      writeMap(value);
    } else {
      writeString('$value');
    }
  }

  void _writeIntValue(int value) {
    mixWord(0x69);
    if (value >= 0 && value <= _mask32) {
      mixWord(value);
    } else {
      // Fall back to canonical decimal for negative or >32-bit ints (JS-safe).
      writeString(value.toString());
    }
  }

  static int _mul32(int a, int b) {
    final al = a & 0xFFFF;
    final ah = (a >>> 16) & 0xFFFF;
    final bl = b & 0xFFFF;
    final bh = (b >>> 16) & 0xFFFF;
    return (al * bl + (((ah * bl + al * bh) & 0xFFFF) << 16)) & _mask32;
  }

  static int _fmix32(int h) {
    h = _mul32(h ^ (h >>> 16), 0x85EBCA6B);
    h = _mul32(h ^ (h >>> 13), 0xC2B2AE35);
    return (h ^ (h >>> 16)) & _mask32;
  }

  String finish() {
    final words = _words & _mask32;
    var h0 = (_h0 ^ words) & _mask32;
    var h1 = (_h1 ^ (words * _p0)) & _mask32;
    var h2 = (_h2 ^ (words * _p1)) & _mask32;
    var h3 = (_h3 ^ (words * _p2)) & _mask32;
    h0 = (h0 + h1) & _mask32;
    h2 = (h2 + h3) & _mask32;
    h1 = (h1 ^ h2) & _mask32;
    h3 = (h3 ^ h0) & _mask32;
    h0 = _fmix32(h0);
    h1 = _fmix32(h1);
    h2 = _fmix32(h2);
    h3 = _fmix32(h3);
    h0 = (h0 + h3) & _mask32;
    h1 = (h1 + h0) & _mask32;
    h2 = (h2 + h1) & _mask32;
    h3 = (h3 + h2) & _mask32;
    return '${h0.toRadixString(16).padLeft(8, '0')}'
        '${h1.toRadixString(16).padLeft(8, '0')}'
        '${h2.toRadixString(16).padLeft(8, '0')}'
        '${h3.toRadixString(16).padLeft(8, '0')}';
  }
}
