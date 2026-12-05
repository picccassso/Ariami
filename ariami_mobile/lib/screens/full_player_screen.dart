import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../models/api_models.dart';
import '../models/repeat_mode.dart' as playback_repeat;
import '../models/song.dart';
import '../services/api/connection_service.dart';
import '../services/color_extraction_service.dart';
import '../services/download/download_manager.dart';
import '../services/playback_manager.dart';
import '../services/playlist_service.dart';
import '../utils/artwork_url.dart';
import '../utils/constants.dart';
import '../widgets/common/ambient_backdrop.dart';
import '../widgets/common/artist_picker_sheet.dart';
import '../widgets/common/blurred_cover.dart';
import '../widgets/common/cached_artwork.dart';
import '../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../widgets/common/queue_action_confirmation.dart';
import '../widgets/player/player_artwork.dart';
import '../widgets/player/player_info.dart';
import '../widgets/player/player_lyrics_view.dart';
import '../widgets/player/player_output_button.dart';
import '../widgets/player/player_secondary_controls.dart';
import '../widgets/player/player_seek_bar.dart';
import '../widgets/player/player_top_bar.dart';
import '../widgets/player/tablet_turntable_deck.dart';
import 'main/album_page_opener.dart';
import 'main/artist_page_opener.dart';
import 'playlist/add_to_playlist_screen.dart';
import 'queue_screen.dart';

class FullPlayerScreen extends StatefulWidget {
  const FullPlayerScreen({super.key});

  @override
  State<FullPlayerScreen> createState() => _FullPlayerScreenState();
}

class _FullPlayerScreenState extends State<FullPlayerScreen> {
  final _playback = PlaybackManager();
  final _playlists = PlaylistService();
  final _colors = ColorExtractionService();
  final _artworkController = PlayerArtworkController();

  int? _pendingSkipIndex;
  int? _lastQueueLength;
  bool _lyricsActive = false;

  Song? get _song => _playback.currentSong;
  bool get _hasLyrics => _song != null && (_song!.hasLyrics || DownloadManager().hasDownloadedLyrics(_song!.id));
  bool get _isLyricsVisible => _lyricsActive && _hasLyrics;
  bool get _isFavorite => _song != null && _playlists.isLikedSong(_song!.id);

  @override
  void initState() {
    super.initState();
    dismissQueueActionConfirmation();
    MiniPlayerVisibility.pushFullPlayer();
    _playback.addListener(_onPlaybackChanged);
    _playlists.loadPlaylists();
    _playlists.addListener(_refresh);
    _colors.addListener(_refresh);
    if (_song != null) _colors.extractColorsForSong(_song);
  }

  @override
  void dispose() {
    dismissQueueActionConfirmation();
    _playback.removeListener(_onPlaybackChanged);
    _playlists.removeListener(_refresh);
    _colors.removeListener(_refresh);
    MiniPlayerVisibility.popFullPlayer();
    super.dispose();
  }

  void _refresh() => setState(() {});

  void _onPlaybackChanged() {
    _resetPendingSkipIfQueueChanged();
    if (_pendingSkipIndex == _playback.queue.currentIndex) _pendingSkipIndex = null;
    setState(() {});
  }

  void _resetPendingSkipIfQueueChanged() {
    final len = _playback.queue.length;
    if (_lastQueueLength != len) {
      _pendingSkipIndex = null;
      _lastQueueLength = len;
    }
  }

  int? _computeSkipTarget(int delta) {
    final len = _playback.queue.length;
    if (len == 0) return null;
    final next = (_pendingSkipIndex ?? _playback.queue.currentIndex) + delta;
    if (next >= 0 && next < len) return next;
    if (_playback.repeatMode == playback_repeat.RepeatMode.all && len > 1) return delta > 0 ? 0 : len - 1;
    return null;
  }

  void _skip(int delta) {
    _resetPendingSkipIfQueueChanged();
    if (delta < 0 && _playback.position.inSeconds > 3) {
      _pendingSkipIndex = null;
      unawaited(_playback.seek(Duration.zero));
      return;
    }
    final target = _computeSkipTarget(delta);
    if (target == null) {
      _pendingSkipIndex = null;
      unawaited(delta > 0 ? _playback.skipNext() : _playback.skipPrevious());
      return;
    }
    _pendingSkipIndex = target;
    unawaited(_artworkController.animateToIndex(target).then((animated) {
      if (!animated && mounted) unawaited(_playback.skipToQueueItem(target));
    }));
  }

  void _openQueue() => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ListenableBuilder(
            listenable: _playback,
            builder: (_, __) => QueueScreen(
              queue: _playback.queue,
              onReorder: _playback.reorderQueueFromDisplayOrder,
              onTap: _playback.skipToQueueItem,
              onRemove: _playback.removeQueueItem,
              onUndoRemove: _playback.undoRemoveQueueItem,
              onClear: _playback.clearQueue,
            ),
          ),
        ),
      );

  void _enqueue({required bool playNext}) {
    final s = _song;
    if (s == null) return;
    showQueueAdditionToast(
      context,
      message: playNext ? 'Playing next' : 'Added to end of queue',
      firstIndex: playNext ? _playback.playNext(s) : _playback.addToQueue(s),
      secondaryActionLabel: 'Open',
      onSecondaryAction: _openQueue,
    );
  }

  Future<void> _toggleFavorite() async {
    final s = _song;
    if (s == null) return;
    await _playlists.toggleLikedSong(s.id, s.albumId, title: s.title, artist: s.artist, duration: s.duration.inSeconds);
  }

  void _openAddToPlaylist() {
    final s = _song;
    if (s == null) return;
    AddToPlaylistScreen.showForSong(context, s.id, albumId: s.albumId, title: s.title, artist: s.artist, duration: s.duration.inSeconds);
  }

  bool _hasAlbum(Song s) =>
      (s.albumId?.isNotEmpty ?? false) ||
      (s.album != null && s.album!.trim().isNotEmpty && s.album!.trim() != 'Unknown Album');

  Future<void> _openAlbumPage() async {
    final s = _song;
    if (s == null || !_hasAlbum(s)) return;
    final album = await _resolveAlbum(s);
    if (album == null || !mounted) return;
    Navigator.pop(context);
    AlbumPageOpener().open(album);
  }

  Future<AlbumModel?> _resolveAlbum(Song s) async {
    final facade = ConnectionService().libraryReadFacade;
    if (s.albumId?.isNotEmpty == true) {
      return await facade.getAlbumById(s.albumId!) ??
          AlbumModel(id: s.albumId!, title: s.album ?? 'Unknown Album', artist: s.albumArtist ?? s.artist, songCount: 0, duration: 0);
    }
    final name = s.album?.trim().toLowerCase();
    if (name == null || name.isEmpty || name == 'unknown album') return null;
    final albumArtist = s.albumArtist?.toLowerCase(), songArtist = s.artist.toLowerCase();
    AlbumModel? fallback;
    for (final a in await facade.getAlbums()) {
      if (a.title.toLowerCase() != name) continue;
      final candidate = a.artist.toLowerCase();
      if (candidate == albumArtist || candidate == songArtist) return a;
      fallback ??= a;
    }
    return fallback;
  }

  Future<void> _openArtistPage() async {
    final s = _song;
    if (s == null) return;
    final api = ConnectionService().apiClient;
    final selected = await openArtistOrPicker(
      context,
      artistName: s.artist,
      songTitle: s.title,
      fallbackArtworkUrl: api != null ? '${api.baseUrl}/song-artwork/${s.id}' : null,
      fallbackAlbumId: s.albumId?.isNotEmpty == true ? s.albumId : 'song_${s.id}',
    );
    if (selected == null || !mounted) return;
    Navigator.pop(context);
    ArtistPageOpener().open(selected);
  }

  @override
  Widget build(BuildContext context) {
    final colors = _colors.currentColors;
    final overlayStyle = (colors.primary.computeLuminance() > 0.55
            ? SystemUiOverlayStyle.dark
            : SystemUiOverlayStyle.light)
        .copyWith(statusBarColor: Colors.transparent);

    return Theme(
      data: AppTheme.buildColorSourceTheme(seedColor: colors.primary, ambient: colors.ambientColors),
      child: Builder(
        builder: (themedCtx) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlayStyle,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Stack(
              fit: StackFit.expand,
              children: [
                _buildBackdrop(themedCtx),
                _song == null ? _buildEmptyState(themedCtx) : _buildPlayer(themedCtx),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBackdrop(BuildContext context) {
    final colors = context.colors;
    final s = _song;
    final key = s?.albumId ?? s?.id;
    final art = s == null ? null : resolveSongArtwork(songId: s.id, albumId: s.albumId?.isNotEmpty == true ? s.albumId : null);
    return PlayerBackdrop(
      layoutSeed: (key ?? '').hashCode,
      pulse: true,
      foreground: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 900),
            child: art == null
                ? const SizedBox.shrink()
                : SizedBox.expand(
                    key: ValueKey(key),
                    child: CachedArtwork(albumId: art.cacheId, artworkUrl: art.url, sizeHint: ArtworkSizeHint.thumbnail, imageBuilder: BlurredCover.new),
                  ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [colors.base.withValues(alpha: 0.25), colors.base.withValues(alpha: 0.7)],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext themedCtx) {
    final outline = Theme.of(themedCtx).colorScheme.outline;
    return SafeArea(
      child: Column(
        children: [
          PlayerTopBar(onMinimize: () => Navigator.pop(context), onOpenQueue: _openQueue),
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(LucideIcons.music, size: 100, color: outline),
                  const SizedBox(height: 24),
                  Text('No song playing', style: Theme.of(themedCtx).textTheme.headlineSmall?.copyWith(color: outline)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayer(BuildContext themedCtx) => GestureDetector(
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) > 0) Navigator.pop(context);
        },
        child: SafeArea(
          child: LayoutBuilder(
            builder: (_, c) {
              if (c.maxWidth > c.maxHeight) {
                final s = _song!;
                return TabletTurntableDeck(
                  playbackManager: _playback,
                  song: s,
                  isFavorite: _isFavorite,
                  hasLyrics: _hasLyrics,
                  onMinimize: () => Navigator.pop(context),
                  onToggleFavorite: _toggleFavorite,
                  onAddToPlaylist: _openAddToPlaylist,
                  onSkipPrevious: () => unawaited(_playback.skipPrevious()),
                  onSkipNext: () => unawaited(_playback.skipNext()),
                  onAlbumTap: _hasAlbum(s) ? _openAlbumPage : null,
                  onArtistTap: _openArtistPage,
                );
              }
              final compact = c.maxHeight < 680 || (c.maxHeight < 820 && c.maxWidth / c.maxHeight >= 0.65);
              return _buildPortraitPlayer(themedCtx, compact: compact);
            },
          ),
        ),
      );

  Widget _buildPortraitPlayer(BuildContext themedCtx, {required bool compact}) {
    final s = _song!;
    return Column(
      children: [
        if (compact)
          PlayerCompactTopBar(
            playbackManager: _playback,
            onMinimize: () => Navigator.pop(context),
            onOpenQueue: _openQueue,
            onAddToPlaylist: _openAddToPlaylist,
            onPlayNext: () => _enqueue(playNext: true),
            onAddToQueue: () => _enqueue(playNext: false),
            isLyricsVisible: _isLyricsVisible,
            hasLyrics: _hasLyrics,
            onToggleLyrics: () => setState(() => _lyricsActive = !_lyricsActive),
          )
        else
          PlayerTopBar(onMinimize: () => Navigator.pop(context), onOpenQueue: _openQueue),
        SizedBox(height: compact ? 8 : 16),
        Expanded(flex: compact ? 1 : 4, child: _buildArtworkOrLyrics()),
        SizedBox(height: compact ? 12 : 24),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: compact ? 460 : 500),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlayerInfo(
                song: s,
                isFavorite: _isFavorite,
                onAlbumTap: _hasAlbum(s) ? _openAlbumPage : null,
                onArtistTap: _openArtistPage,
                onToggleFavorite: _toggleFavorite,
                compact: compact,
              ),
              SizedBox(height: compact ? 8 : 24),
              ValueListenableBuilder<Duration>(
                valueListenable: _playback.positionNotifier,
                builder: (_, __, ___) => PlayerSeekBar(
                  position: _playback.position,
                  duration: _playback.duration ?? Duration.zero,
                  onSeek: _playback.seek,
                ),
              ),
              SizedBox(height: compact ? 8 : 24),
              _buildMainControls(themedCtx, compact: compact),
              if (!compact) ...[
                const SizedBox(height: 16),
                PlayerSecondaryControls(
                  outputButton: PlayerOutputButton(playbackManager: _playback, showDeviceName: false),
                  outputCaption: PlayerOutputCaption(playbackManager: _playback),
                  onPlayNext: () => _enqueue(playNext: true),
                  onAddToQueue: () => _enqueue(playNext: false),
                  onOpenQueue: _openQueue,
                  isLyricsVisible: _isLyricsVisible,
                  hasLyrics: _hasLyrics,
                  onToggleLyrics: () => setState(() => _lyricsActive = !_lyricsActive),
                  onAddToPlaylist: _openAddToPlaylist,
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: compact ? 12 : 24),
      ],
    );
  }

  Widget _buildArtworkOrLyrics() {
    final s = _song, outId = _playback.volumeOutputId;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      layoutBuilder: (cur, prev) => Stack(fit: StackFit.expand, children: [...prev, if (cur != null) cur]),
      child: _isLyricsVisible && s != null
          ? PlayerLyricsView(key: const ValueKey('lyrics'), song: s)
          : KeyedSubtree(
              key: const ValueKey('artwork'),
              child: PlayerArtwork(
                controller: _artworkController,
                queue: _playback.queue,
                currentIndex: _playback.queue.currentIndex,
                repeatMode: _playback.repeatMode,
                volumeOutputId: outId,
                volume: _playback.outputVolume,
                volumeLabel: _playback.outputVolumeLabel,
                onVolumeChanged: outId == null ? null : (v) => _playback.setOutputVolume(v, outputId: outId),
                onVolumeChangeEnd: outId == null ? null : () => _playback.flushOutputVolume(outputId: outId),
                onPageChanged: (i) {
                  _pendingSkipIndex = null;
                  _playback.skipToQueueItem(i);
                },
              ),
            ),
    );
  }

  Widget _buildMainControls(BuildContext themedCtx, {required bool compact}) {
    final scheme = Theme.of(themedCtx).colorScheme;
    final inactive = scheme.onSurface.withValues(alpha: 0.9);
    final playSize = compact ? 56.0 : 72.0;
    final skipSize = compact ? 32.0 : 48.0;
    final sideSize = compact ? 22.0 : 28.0;
    final loadSize = compact ? 24.0 : 32.0;
    final repeat = _playback.repeatMode;

    Widget btn(IconData icon, VoidCallback? onPressed, String tip, double size, {Color? color}) =>
        IconButton(icon: Icon(icon), onPressed: onPressed, tooltip: tip, iconSize: size, color: color);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          btn(Icons.shuffle_rounded, _playback.toggleShuffle, _playback.isShuffleEnabled ? 'Shuffle on' : 'Shuffle off', sideSize,
              color: _playback.isShuffleEnabled ? scheme.primary : inactive),
          btn(LucideIcons.skipBack, _playback.hasPrevious ? () => _skip(-1) : null, 'Previous', skipSize),
          Container(
            width: playSize,
            height: playSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.primary,
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: _playback.isPlaying ? 0.55 : 0.2),
                  blurRadius: _playback.isPlaying ? 36 : 14,
                  spreadRadius: _playback.isPlaying ? 2 : 0,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: _playback.isLoading
                ? Center(
                    child: SizedBox(
                      width: loadSize,
                      height: loadSize,
                      child: CircularProgressIndicator(strokeWidth: 3, valueColor: AlwaysStoppedAnimation(scheme.onPrimary)),
                    ),
                  )
                : IconButton(
                    icon: Icon(_playback.isPlaying ? LucideIcons.pause : LucideIcons.play, color: scheme.onPrimary),
                    iconSize: compact ? 30.0 : 42.0,
                    onPressed: _playback.togglePlayPause,
                    tooltip: _playback.isPlaying ? 'Pause' : 'Play',
                  ),
          ),
          btn(LucideIcons.skipForward, _playback.hasNext ? () => _skip(1) : null, 'Next', skipSize),
          btn(
            repeat == playback_repeat.RepeatMode.one ? Icons.repeat_one_rounded : Icons.repeat_rounded,
            _playback.toggleRepeat,
            switch (repeat) {
              playback_repeat.RepeatMode.none => 'Repeat off',
              playback_repeat.RepeatMode.all => 'Repeat all',
              playback_repeat.RepeatMode.one => 'Repeat one',
            },
            sideSize,
            color: repeat != playback_repeat.RepeatMode.none ? scheme.primary : inactive,
          ),
        ],
      ),
    );
  }
}
