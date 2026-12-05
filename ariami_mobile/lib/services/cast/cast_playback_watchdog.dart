import 'dart:async';

import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';

class CastPlaybackWatchdog {
  CastPlaybackWatchdog({
    required this.onFailure,
    this.stallTimeout = const Duration(seconds: 15),
  });

  final void Function() onFailure;
  final Duration stallTimeout;

  Timer? _stallTimer;
  String? _songId;
  bool _failureSignalled = false;

  void update({
    required bool isConnected,
    required String? songId,
    required CastMediaPlayerState? playerState,
    required GoogleCastMediaIdleReason? idleReason,
  }) {
    if (!isConnected || songId == null) {
      reset();
      return;
    }
    if (_songId != songId) {
      _cancelStall();
      _songId = songId;
      _failureSignalled = false;
    }

    switch (playerState) {
      case CastMediaPlayerState.playing || CastMediaPlayerState.paused:
        _cancelStall();
        _failureSignalled = false;
      case CastMediaPlayerState.idle:
        _cancelStall();
        if (idleReason == GoogleCastMediaIdleReason.error) _signalFailure();
      case CastMediaPlayerState.loading || CastMediaPlayerState.buffering:
        _stallTimer ??= Timer(stallTimeout, _signalFailure);
      default:
        _cancelStall();
    }
  }

  void reset() {
    _cancelStall();
    _songId = null;
    _failureSignalled = false;
  }

  void dispose() => reset();

  void _cancelStall() {
    _stallTimer?.cancel();
    _stallTimer = null;
  }

  void _signalFailure() {
    _cancelStall();
    if (_failureSignalled) return;
    _failureSignalled = true;
    onFailure();
  }
}
