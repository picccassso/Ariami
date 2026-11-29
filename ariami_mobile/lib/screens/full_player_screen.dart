import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../models/api_models.dart';
import '../models/song.dart';
import '../services/api/connection_service.dart';
import '../services/playback_manager.dart';
import '../services/playlist_service.dart';
import '../services/color_extraction_service.dart';
import '../utils/constants.dart';
import '../models/repeat_mode.dart' as playback_repeat;
import '../widgets/player/player_top_bar.dart';
import '../widgets/player/player_artwork.dart';
import '../services/download/download_manager.dart';
import '../widgets/player/player_lyrics_view.dart';
import '../widgets/player/player_info.dart';
import '../widgets/player/player_seek_bar.dart';
import '../widgets/player/player_secondary_controls.dart';
import '../widgets/player/player_output_button.dart';
import '../widgets/player/tablet_turntable_deck.dart';
import '../widgets/common/artist_picker_sheet.dart';
import '../widgets/common/ambient_backdrop.dart';
import '../widgets/common/blurred_cover.dart';
import '../widgets/common/cached_artwork.dart';
import '../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../widgets/common/queue_action_confirmation.dart';
import 'playlist/add_to_playlist_screen.dart';
import 'queue_screen.dart';
import 'main/album_page_opener.dart';
import 'main/artist_page_opener.dart';

class FullPlayerScreen extends StatefulWidget {
  const FullPlayerScreen({super.key});

  @override
  State<FullPlayerScreen> createState() => _FullPlayerScreenState();
}

class _FullPlayerScreenState extends State<FullPlayerScreen> {
  final PlaybackManager _playbackManager = PlaybackManager();
  final PlaylistService _playlistService = PlaylistService();
  final ColorExtractionService _colorService = ColorExtractionService();
  final ConnectionService _connectionService = ConnectionService();
  final PlayerArtworkController _artworkController = PlayerArtworkController();

  /// Optimistic queue index while rapid skip taps are in flight.
  int? _pendingSkipIndex;
  int? _lastKnownQueueLength;
  bool _lyricsActive = false;

  bool get _currentHasLyrics {
    final song = _playbackManager.currentSong;
    return song != null &&
        (song.hasLyrics || DownloadManager().hasDownloadedLyrics(song.id));
  }

  bool get _isLyricsVisible => _lyricsActive && _currentHasLyrics;

  void _toggleLyrics() {
    setState(() {
      _lyricsActive = !_lyricsActive;
    });
  }

  @override
  void initState() {
    super.initState();
    dismissQueueActionConfirmation();
    MiniPlayerVisibility.pushFullPlayer();
    _playbackManager.addListener(_onPlaybackStateChanged);
    _playlistService.loadPlaylists();
    _playlistService.addListener(_onPlaylistsChanged);
    _colorService.addListener(_onColorsChanged);
    if (_playbackManager.currentSong != null) {
      _colorService.extractColorsForSong(_playbackManager.currentSong);
    }
  }

  @override
  void dispose() {
    dismissQueueActionConfirmation();
    _playbackManager.removeListener(_onPlaybackStateChanged);
    _playlistService.removeListener(_onPlaylistsChanged);
    _colorService.removeListener(_onColorsChanged);
    MiniPlayerVisibility.popFullPlayer();
    super.dispose();
  }

  void _onColorsChanged() {
    setState(() {});
  }

  void _onPlaybackStateChanged() {
    _resetPendingSkipOnQueueChange();
    _clearPendingSkipIfCaughtUp();
    setState(() {});
  }

  int get _effectiveSkipIndex =>
      _pendingSkipIndex ?? _playbackManager.queue.currentIndex;

  void _resetPendingSkipOnQueueChange() {
    final length = _playbackManager.queue.length;
    if (_lastKnownQueueLength != length) {
      _pendingSkipIndex = null;
      _lastKnownQueueLength = length;
    }
  }

  void _clearPendingSkipIfCaughtUp() {
    final currentIndex = _playbackManager.queue.currentIndex;
    if (_pendingSkipIndex == null || _pendingSkipIndex == currentIndex) {
      _pendingSkipIndex = null;
    }
  }

  int? _computeNextSkipTarget() {
    final queueLength = _playbackManager.queue.length;
    if (queueLength == 0) {
      return null;
    }

    final fromIndex = _effectiveSkipIndex;
    if (fromIndex < queueLength - 1) {
      return fromIndex + 1;
    }

    if (_playbackManager.repeatMode == playback_repeat.RepeatMode.all &&
        queueLength > 1) {
      return 0;
    }

    return null;
  }

  int? _computePreviousSkipTarget() {
    final queueLength = _playbackManager.queue.length;
    if (queueLength == 0) {
      return null;
    }

    final fromIndex = _effectiveSkipIndex;
    if (fromIndex > 0) {
      return fromIndex - 1;
    }

    if (_playbackManager.repeatMode == playback_repeat.RepeatMode.all &&
        queueLength > 1) {
      return queueLength - 1;
    }

    return null;
  }

  void _performSkipToIndex(int targetIndex) {
    _pendingSkipIndex = targetIndex;
    // Like a swipe: the artwork animates first and the carousel's scroll-end
    // triggers the skip, so playback work doesn't land mid-animation.
    unawaited(_artworkController.animateToIndex(targetIndex).then((animated) {
      if (!animated && mounted) {
        unawaited(_playbackManager.skipToQueueItem(targetIndex));
      }
    }));
  }

  void _onPlaylistsChanged() {
    setState(() {});
  }

  bool get _isFavorite {
    final currentSong = _playbackManager.currentSong;
    if (currentSong == null) return false;
    return _playlistService.isLikedSong(currentSong.id);
  }

  void _openQueue() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ListenableBuilder(
          listenable: _playbackManager,
          builder: (context, _) => QueueScreen(
            queue: _playbackManager.queue,
            onReorder: (oldIndex, newIndex) {
              _playbackManager.reorderQueueFromDisplayOrder(oldIndex, newIndex);
            },
            onTap: _playbackManager.skipToQueueItem,
            onRemove: _playbackManager.removeQueueItem,
            onUndoRemove: _playbackManager.undoRemoveQueueItem,
            onClear: _playbackManager.clearQueue,
          ),
        ),
      ),
    );
  }

  void _addCurrentSongToQueue() {
    final song = _playbackManager.currentSong;
    if (song == null) return;

    final index = _playbackManager.addToQueue(song);
    _showQueueAdditionToast('Added to end of queue', index);
  }

  void _playCurrentSongNext() {
    final song = _playbackManager.currentSong;
    if (song == null) return;

    final index = _playbackManager.playNext(song);
    _showQueueAdditionToast('Playing next', index);
  }

  void _showQueueAdditionToast(String message, int firstIndex) {
    showQueueAdditionToast(
      context,
      message: message,
      firstIndex: firstIndex,
      secondaryActionLabel: 'Open',
      onSecondaryAction: _openQueue,
    );
  }

  void _skipNextWithArtworkAnimation() {
    _resetPendingSkipOnQueueChange();

    final targetIndex = _computeNextSkipTarget();
    if (targetIndex != null) {
      _performSkipToIndex(targetIndex);
      return;
    }

    _pendingSkipIndex = null;
    unawaited(_playbackManager.skipNext());
  }

  void _skipPreviousWithArtworkAnimation() {
    _resetPendingSkipOnQueueChange();

    if (_playbackManager.position.inSeconds > 3) {
      _pendingSkipIndex = null;
      unawaited(_playbackManager.seek(Duration.zero));
      return;
    }

    final targetIndex = _computePreviousSkipTarget();
    if (targetIndex != null) {
      _performSkipToIndex(targetIndex);
      return;
    }

    _pendingSkipIndex = null;
    unawaited(_playbackManager.skipPrevious());
  }

  @override
  Widget build(BuildContext context) {
    final colors = _colorService.currentColors;
    final useDarkStatusIcons = colors.primary.computeLuminance() > 0.55;
    final overlayStyle = (useDarkStatusIcons
            ? SystemUiOverlayStyle.dark
            : SystemUiOverlayStyle.light)
        .copyWith(statusBarColor: Colors.transparent);

    return Theme(
      data: AppTheme.buildColorSourceTheme(
        seedColor: colors.primary,
        ambient: colors.ambientColors,
      ),
      child: Builder(
        builder: (themedContext) {
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: Stack(
                fit: StackFit.expand,
                children: [
                  _BlurredArtworkBackdrop(song: _playbackManager.currentSong),
                  _playbackManager.currentSong == null
                      ? _buildEmptyState(themedContext)
                      : _buildPlayer(themedContext),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmptyState(BuildContext themedContext) {
    return SafeArea(
      child: Column(
        children: [
          PlayerTopBar(
            onMinimize: () => Navigator.pop(context),
            onOpenQueue: _openQueue,
          ),
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    LucideIcons.music,
                    size: 100,
                    color: Theme.of(themedContext).colorScheme.outline,
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'No song playing',
                    style: Theme.of(themedContext)
                        .textTheme
                        .headlineSmall
                        ?.copyWith(
                          color: Theme.of(themedContext).colorScheme.outline,
                        ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayer(BuildContext themedContext) {
    return GestureDetector(
      onVerticalDragEnd: (details) {
        if (details.primaryVelocity! > 0) {
          Navigator.pop(context);
        }
      },
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > constraints.maxHeight;
            final isTabletLandscape = isWide &&
                constraints.maxWidth >= 680 &&
                constraints.maxHeight >= 460;
            if (isTabletLandscape) {
              return _buildTabletDeck();
            }
            if (isWide) {
              return _buildWidePlayer(themedContext, constraints);
            }
            final isCompactPortrait = constraints.maxHeight < 680 ||
                (constraints.maxHeight < 820 &&
                    constraints.maxWidth / constraints.maxHeight >= 0.65);
            return isCompactPortrait
                ? _buildCompactPortraitPlayer(themedContext)
                : _buildPortraitPlayer(themedContext);
          },
        ),
      ),
    );
  }

  /// Artwork, crossfading to the lyrics view while lyrics are shown. The
  /// lyrics view is only mounted while visible, so it never fetches lyrics or
  /// follows playback position behind the artwork.
  Widget _buildArtworkOrLyrics() {
    final song = _playbackManager.currentSong;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [...previous, if (current != null) current],
      ),
      child: _isLyricsVisible && song != null
          ? PlayerLyricsView(key: const ValueKey('lyrics'), song: song)
          : KeyedSubtree(
              key: const ValueKey('artwork'),
              child: _buildArtwork(),
            ),
    );
  }

  Widget _buildCompactPortraitPlayer(BuildContext themedContext) {
    return Column(
      children: [
        PlayerCompactTopBar(
          playbackManager: _playbackManager,
          onMinimize: () => Navigator.pop(context),
          onOpenQueue: _openQueue,
          onAddToPlaylist: _openAddToPlaylist,
          onPlayNext: _playCurrentSongNext,
          onAddToQueue: _addCurrentSongToQueue,
          isLyricsVisible: _isLyricsVisible,
          hasLyrics: _currentHasLyrics,
          onToggleLyrics: _toggleLyrics,
        ),
        const SizedBox(height: 8),
        Expanded(child: _buildArtworkOrLyrics()),
        const SizedBox(height: 12),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildPlayerInfo(compact: true),
              const SizedBox(height: 8),
              _buildSeekBar(),
              const SizedBox(height: 8),
              _buildMainControls(themedContext, compact: true),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildPortraitPlayer(BuildContext themedContext) {
    return Column(
      children: [
        PlayerTopBar(
          onMinimize: () => Navigator.pop(context),
          onOpenQueue: _openQueue,
        ),
        const SizedBox(height: 16),
        Expanded(
          flex: 4,
          child: _buildArtworkOrLyrics(),
        ),
        const SizedBox(height: 24),
        // Cap the controls block so it doesn't stretch edge-to-edge on
        // portrait tablets.
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildPlayerInfo(),
              const SizedBox(height: 24),
              _buildSeekBar(),
              const SizedBox(height: 24),
              _buildMainControls(themedContext),
              const SizedBox(height: 16),
              _buildSecondaryControls(),
            ],
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }

  /// Landscape/tablet layout: artwork on the left, info and controls on the
  /// right. The controls column scrolls if a short landscape phone runs out
  /// of height.
  Widget _buildWidePlayer(
    BuildContext themedContext,
    BoxConstraints constraints,
  ) {
    // Size the artwork explicitly so artwork + controls center together as
    // one composition, instead of each floating in its own half of the
    // screen with a dead gap between them.
    const gap = 48.0;
    final artExtent = math
        .min(constraints.maxHeight - 160.0, constraints.maxWidth * 0.42)
        .clamp(200.0, 480.0);
    final controlsWidth = math.min(
      500.0,
      constraints.maxWidth - artExtent - gap - 64.0,
    );
    return Column(
      children: [
        PlayerTopBar(
          onMinimize: () => Navigator.pop(context),
          onOpenQueue: _openQueue,
        ),
        Expanded(
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: artExtent,
                  height: artExtent,
                  child: _buildArtworkOrLyrics(),
                ),
                const SizedBox(width: gap),
                SizedBox(
                  width: controlsWidth,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildPlayerInfo(),
                        const SizedBox(height: 24),
                        _buildSeekBar(),
                        const SizedBox(height: 24),
                        _buildMainControls(themedContext),
                        const SizedBox(height: 16),
                        _buildSecondaryControls(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _buildArtwork() {
    final outputId = _playbackManager.volumeOutputId;
    return PlayerArtwork(
      controller: _artworkController,
      queue: _playbackManager.queue,
      currentIndex: _playbackManager.queue.currentIndex,
      repeatMode: _playbackManager.repeatMode,
      volumeOutputId: outputId,
      volume: _playbackManager.outputVolume,
      volumeLabel: _playbackManager.outputVolumeLabel,
      onVolumeChanged: outputId == null
          ? null
          : (value) =>
              _playbackManager.setOutputVolume(value, outputId: outputId),
      onVolumeChangeEnd: outputId == null
          ? null
          : () => _playbackManager.flushOutputVolume(outputId: outputId),
      onPageChanged: (index) {
        _pendingSkipIndex = null;
        _playbackManager.skipToQueueItem(index);
      },
    );
  }

  Widget _buildTabletDeck() {
    final song = _playbackManager.currentSong!;
    return TabletTurntableDeck(
      playbackManager: _playbackManager,
      song: song,
      isFavorite: _isFavorite,
      hasLyrics: _currentHasLyrics,
      onMinimize: () => Navigator.pop(context),
      onToggleFavorite: _toggleFavorite,
      onAddToPlaylist: _openAddToPlaylist,
      onSkipPrevious: () => unawaited(_playbackManager.skipPrevious()),
      onSkipNext: () => unawaited(_playbackManager.skipNext()),
      onAlbumTap: _hasAlbum(song) ? _openAlbumPage : null,
      onArtistTap: _openArtistPage,
    );
  }

  Future<void> _toggleFavorite() async {
    final currentSong = _playbackManager.currentSong;
    if (currentSong == null) return;
    await _playlistService.toggleLikedSong(
      currentSong.id,
      currentSong.albumId,
      title: currentSong.title,
      artist: currentSong.artist,
      duration: currentSong.duration.inSeconds,
    );
  }

  void _openAddToPlaylist() {
    final song = _playbackManager.currentSong;
    if (song == null) return;
    AddToPlaylistScreen.showForSong(
      context,
      song.id,
      albumId: song.albumId,
      title: song.title,
      artist: song.artist,
      duration: song.duration.inSeconds,
    );
  }

  Widget _buildPlayerInfo({bool compact = false}) {
    final song = _playbackManager.currentSong!;
    return PlayerInfo(
      song: song,
      isFavorite: _isFavorite,
      onAlbumTap: _hasAlbum(song) ? _openAlbumPage : null,
      onArtistTap: _openArtistPage,
      onToggleFavorite: _toggleFavorite,
      compact: compact,
    );
  }

  bool _hasAlbum(Song song) {
    final albumId = song.albumId;
    if (albumId != null && albumId.isNotEmpty) return true;
    final album = song.album;
    if (album != null &&
        album.trim().isNotEmpty &&
        album.trim() != 'Unknown Album') {
      return true;
    }
    return false;
  }

  /// Closes the full player and opens the album's page in the active tab.
  /// Leaving this full-screen route up would hide the page underneath it.
  Future<void> _openAlbumPage() async {
    final song = _playbackManager.currentSong;
    if (song == null || !_hasAlbum(song)) return;

    final album = await _resolveAlbum(song);
    if (album == null) return;
    if (!mounted) return;

    Navigator.of(context).pop();
    AlbumPageOpener().open(album);
  }

  Future<AlbumModel?> _resolveAlbum(Song song) async {
    final albumId = song.albumId;
    if (albumId != null && albumId.isNotEmpty) {
      final fetched =
          await _connectionService.libraryReadFacade.getAlbumById(albumId);
      if (fetched != null) return fetched;
      return AlbumModel(
        id: albumId,
        title: song.album ?? 'Unknown Album',
        artist: song.albumArtist ?? song.artist,
        songCount: 0,
        duration: 0,
      );
    }

    final albumName = song.album?.trim();
    if (albumName != null &&
        albumName.isNotEmpty &&
        albumName != 'Unknown Album') {
      final albums = await _connectionService.libraryReadFacade.getAlbums();
      for (final a in albums) {
        if (a.title.toLowerCase() == albumName.toLowerCase()) {
          if (song.albumArtist != null &&
              a.artist.toLowerCase() == song.albumArtist!.toLowerCase()) {
            return a;
          }
          if (a.artist.toLowerCase() == song.artist.toLowerCase()) {
            return a;
          }
        }
      }
      final matches = albums
          .where((a) => a.title.toLowerCase() == albumName.toLowerCase())
          .toList();
      if (matches.isNotEmpty) {
        return matches.first;
      }
    }
    return null;
  }

  /// Closes the full player and opens the artist's page in the active tab.
  /// If the current song credits multiple collaborating artists, presents a
  /// picker so the user can choose which artist's page to open.
  Future<void> _openArtistPage() async {
    final song = _playbackManager.currentSong;
    if (song == null) return;

    final apiClient = _connectionService.apiClient;
    final fallbackArtworkUrl = apiClient != null
        ? '${apiClient.baseUrl}/song-artwork/${song.id}'
        : null;

    final selectedArtist = await openArtistOrPicker(
      context,
      artistName: song.artist,
      songTitle: song.title,
      fallbackArtworkUrl: fallbackArtworkUrl,
      fallbackAlbumId: song.albumId != null && song.albumId!.isNotEmpty
          ? song.albumId
          : 'song_${song.id}',
    );
    if (selectedArtist == null || !mounted) return;

    Navigator.of(context).pop();
    ArtistPageOpener().open(selectedArtist);
  }

  Widget _buildSeekBar() {
    return ValueListenableBuilder<Duration>(
      valueListenable: _playbackManager.positionNotifier,
      builder: (context, _, __) => PlayerSeekBar(
        position: _playbackManager.position,
        duration: _playbackManager.duration ?? Duration.zero,
        onSeek: _playbackManager.seek,
      ),
    );
  }

  Widget _buildSecondaryControls() {
    return PlayerSecondaryControls(
      outputButton: PlayerOutputButton(
        playbackManager: _playbackManager,
        showDeviceName: false,
      ),
      outputCaption: PlayerOutputCaption(playbackManager: _playbackManager),
      onPlayNext: _playCurrentSongNext,
      onAddToQueue: _addCurrentSongToQueue,
      onOpenQueue: _openQueue,
      isLyricsVisible: _isLyricsVisible,
      hasLyrics: _currentHasLyrics,
      onToggleLyrics: _toggleLyrics,
      onAddToPlaylist: _openAddToPlaylist,
    );
  }

  Widget _buildMainControls(
    BuildContext themedContext, {
    bool compact = false,
  }) {
    final playSize = compact ? 56.0 : 72.0;
    final playIconSize = compact ? 30.0 : 42.0;
    final skipIconSize = compact ? 32.0 : 48.0;
    final sideIconSize = compact ? 22.0 : 28.0;
    final loadingSize = compact ? 24.0 : 32.0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: const Icon(Icons.shuffle_rounded),
            onPressed: _playbackManager.toggleShuffle,
            tooltip: _playbackManager.isShuffleEnabled
                ? 'Shuffle on'
                : 'Shuffle off',
            iconSize: sideIconSize,
            color: _playbackManager.isShuffleEnabled
                ? Theme.of(themedContext).colorScheme.primary
                : Theme.of(themedContext)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.9),
          ),
          IconButton(
            icon: const Icon(LucideIcons.skipBack),
            iconSize: skipIconSize,
            onPressed: _playbackManager.hasPrevious
                ? _skipPreviousWithArtworkAnimation
                : null,
            tooltip: 'Previous',
          ),
          Container(
            width: playSize,
            height: playSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Theme.of(themedContext).colorScheme.primary,
              boxShadow: [
                BoxShadow(
                  color: Theme.of(themedContext).colorScheme.primary.withValues(
                        alpha: _playbackManager.isPlaying ? 0.55 : 0.2,
                      ),
                  blurRadius: _playbackManager.isPlaying ? 36 : 14,
                  spreadRadius: _playbackManager.isPlaying ? 2 : 0,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: _playbackManager.isLoading
                ? Center(
                    child: SizedBox(
                      width: loadingSize,
                      height: loadingSize,
                      child: CircularProgressIndicator(
                        strokeWidth: 3,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          Theme.of(themedContext).colorScheme.onPrimary,
                        ),
                      ),
                    ),
                  )
                : IconButton(
                    icon: Icon(
                      _playbackManager.isPlaying
                          ? LucideIcons.pause
                          : LucideIcons.play,
                      color: Theme.of(themedContext).colorScheme.onPrimary,
                    ),
                    iconSize: playIconSize,
                    onPressed: _playbackManager.togglePlayPause,
                    tooltip: _playbackManager.isPlaying ? 'Pause' : 'Play',
                  ),
          ),
          IconButton(
            icon: const Icon(LucideIcons.skipForward),
            iconSize: skipIconSize,
            onPressed:
                _playbackManager.hasNext ? _skipNextWithArtworkAnimation : null,
            tooltip: 'Next',
          ),
          IconButton(
            icon: Icon(_getRepeatIcon(_playbackManager.repeatMode)),
            onPressed: _playbackManager.toggleRepeat,
            tooltip: _getRepeatTooltip(_playbackManager.repeatMode),
            iconSize: sideIconSize,
            color:
                _playbackManager.repeatMode != playback_repeat.RepeatMode.none
                    ? Theme.of(themedContext).colorScheme.primary
                    : Theme.of(themedContext)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.9),
          ),
        ],
      ),
    );
  }

  IconData _getRepeatIcon(playback_repeat.RepeatMode mode) {
    switch (mode) {
      case playback_repeat.RepeatMode.none:
        return Icons.repeat_rounded;
      case playback_repeat.RepeatMode.all:
        return Icons.repeat_rounded;
      case playback_repeat.RepeatMode.one:
        return Icons.repeat_one_rounded;
    }
  }

  String _getRepeatTooltip(playback_repeat.RepeatMode mode) {
    switch (mode) {
      case playback_repeat.RepeatMode.none:
        return 'Repeat off';
      case playback_repeat.RepeatMode.all:
        return 'Repeat all';
      case playback_repeat.RepeatMode.one:
        return 'Repeat one';
    }
  }
}

/// Blurred cover art layered over the ambient glow backdrop so the
/// whole screen takes on the record's colours.
class _BlurredArtworkBackdrop extends StatelessWidget {
  const _BlurredArtworkBackdrop({required this.song});

  final Song? song;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final song = this.song;
    final key = song?.albumId ?? song?.id;
    final connectionService = ConnectionService();
    final apiClient = connectionService.apiClient;
    final artworkUrl = (song != null && apiClient != null)
        ? (song.albumId != null && song.albumId!.isNotEmpty
            ? '${apiClient.baseUrl}/artwork/${song.albumId}'
            : '${apiClient.baseUrl}/song-artwork/${song.id}')
        : null;

    return PlayerBackdrop(
      layoutSeed: (key ?? '').hashCode,
      pulse: true,
      foreground: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 900),
            child: song == null
                ? const SizedBox.shrink()
                : SizedBox.expand(
                    key: ValueKey(key),
                    child: CachedArtwork(
                      albumId: song.albumId != null && song.albumId!.isNotEmpty
                          ? song.albumId!
                          : 'song_${song.id}',
                      artworkUrl: artworkUrl,
                      sizeHint: ArtworkSizeHint.thumbnail,
                      imageBuilder: BlurredCover.new,
                    ),
                  ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colors.base.withValues(alpha: 0.25),
                  colors.base.withValues(alpha: 0.7),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
