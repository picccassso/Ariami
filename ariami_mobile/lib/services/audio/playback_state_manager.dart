import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/playback_queue.dart';
import '../../models/repeat_mode.dart';
import '../../models/song.dart';

class PlaybackStateManager {
  static const _keyCurrentSongId = 'playback_current_song_id';
  static const _keyCurrentSongPath = 'playback_current_song_path';
  static const _keyPosition = 'playback_position';
  static const _keyIsPlaying = 'playback_is_playing';
  static const _keyVolume = 'playback_volume';
  static const _keySpeed = 'playback_speed';

  static const _keyQueue = 'playback_queue';
  static const _keyShuffle = 'playback_shuffle';
  static const _keyRepeat = 'playback_repeat';
  static const _keyOriginalQueue = 'playback_original_queue';
  static const _keySourceId = 'playback_source_id';
  static const _keyStateVersion = 'playback_state_version';
  static const _currentVersion = 1;

  static const _legacyKeys = [
    _keyCurrentSongId,
    _keyCurrentSongPath,
    _keyPosition,
    _keyIsPlaying,
    _keyVolume,
    _keySpeed,
  ];

  static const _completeKeys = [
    _keyStateVersion,
    _keyQueue,
    _keyShuffle,
    _keyRepeat,
    _keyPosition,
    _keyOriginalQueue,
    _keySourceId,
  ];

  String _scopedKey(String key, String? userId) {
    final normalized = userId?.trim();
    return (normalized == null || normalized.isEmpty)
        ? key
        : '${key}_$normalized';
  }

  Future<void> clearState() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in _legacyKeys) {
      await prefs.remove(key);
    }
  }

  Future<void> saveCompletePlaybackState({
    required PlaybackQueue queue,
    required bool isShuffleEnabled,
    required RepeatMode repeatMode,
    required Duration position,
    List<Song>? originalQueue,
    String? sourceId,
    String? userId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String k(String key) => _scopedKey(key, userId);

      await prefs.setInt(k(_keyStateVersion), _currentVersion);
      if (queue.isNotEmpty) {
        await prefs.setString(k(_keyQueue), jsonEncode(queue.toJson()));
      } else {
        await prefs.remove(k(_keyQueue));
      }
      await prefs.setBool(k(_keyShuffle), isShuffleEnabled);
      await prefs.setString(k(_keyRepeat), repeatMode.toStorageString());
      await prefs.setInt(k(_keyPosition), position.inMilliseconds);

      if (originalQueue != null && originalQueue.isNotEmpty && isShuffleEnabled) {
        await prefs.setString(
          k(_keyOriginalQueue),
          jsonEncode([for (final s in originalQueue) s.toJson()]),
        );
      } else {
        await prefs.remove(k(_keyOriginalQueue));
      }

      if (sourceId != null) {
        await prefs.setString(k(_keySourceId), sourceId);
      } else {
        await prefs.remove(k(_keySourceId));
      }
    } catch (e) {
      debugPrint('[PlaybackStateManager] Error saving complete state: $e');
    }
  }

  Future<CompletePlaybackState?> loadCompletePlaybackState({
    String? userId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String k(String key) => _scopedKey(key, userId);

      if (prefs.getInt(k(_keyStateVersion)) == null) return null;
      final queueStr = prefs.getString(k(_keyQueue));
      if (queueStr == null) return null;

      final queue =
          PlaybackQueue.fromJson(jsonDecode(queueStr) as Map<String, dynamic>);
      if (queue.isEmpty) return null;

      List<Song>? originalQueue;
      if (prefs.getString(k(_keyOriginalQueue)) case final raw?) {
        originalQueue = [
          for (final item in jsonDecode(raw) as List)
            Song.fromJson(item as Map<String, dynamic>),
        ];
      }

      return CompletePlaybackState(
        queue: queue,
        isShuffleEnabled: prefs.getBool(k(_keyShuffle)) ?? false,
        repeatMode: RepeatMode.fromStorageString(
          prefs.getString(k(_keyRepeat)) ?? 'none',
        ),
        position: Duration(milliseconds: prefs.getInt(k(_keyPosition)) ?? 0),
        originalQueue: originalQueue,
        sourceId: prefs.getString(k(_keySourceId)),
      );
    } catch (e) {
      debugPrint('[PlaybackStateManager] Error loading complete state: $e');
      await clearCompletePlaybackState(userId: userId);
      return null;
    }
  }

  Future<void> clearCompletePlaybackState({String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in _completeKeys) {
      await prefs.remove(_scopedKey(key, userId));
    }
  }

  Future<void> migrateLegacyCompletePlaybackStateToUser(String userId) async {
    final normalized = userId.trim();
    if (normalized.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final scopedVersionKey = _scopedKey(_keyStateVersion, normalized);
    if (prefs.containsKey(scopedVersionKey)) return;

    final legacyVersion = prefs.getInt(_keyStateVersion);
    final legacyQueue = prefs.getString(_keyQueue);
    if (legacyVersion == null || legacyQueue == null || legacyQueue.isEmpty) {
      return;
    }

    await prefs.setInt(scopedVersionKey, legacyVersion);
    await prefs.setString(_scopedKey(_keyQueue, normalized), legacyQueue);
    if (prefs.getBool(_keyShuffle) case final v?) {
      await prefs.setBool(_scopedKey(_keyShuffle, normalized), v);
    }
    if (prefs.getString(_keyRepeat) case final v?) {
      await prefs.setString(_scopedKey(_keyRepeat, normalized), v);
    }
    if (prefs.getInt(_keyPosition) case final v?) {
      await prefs.setInt(_scopedKey(_keyPosition, normalized), v);
    }
    if (prefs.getString(_keyOriginalQueue) case final v?) {
      await prefs.setString(_scopedKey(_keyOriginalQueue, normalized), v);
    }
    await clearCompletePlaybackState();
  }
}

class CompletePlaybackState {
  final PlaybackQueue queue;
  final bool isShuffleEnabled;
  final RepeatMode repeatMode;
  final Duration position;
  final List<Song>? originalQueue;
  final String? sourceId;

  CompletePlaybackState({
    required this.queue,
    required this.isShuffleEnabled,
    required this.repeatMode,
    required this.position,
    this.originalQueue,
    this.sourceId,
  });
}
