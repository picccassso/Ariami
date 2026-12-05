import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../services/api/connection_service.dart';
import '../../services/cache/cache_manager.dart';
import '../../services/download/download_manager.dart';
import '../../services/download/local_artwork_extractor.dart';
import '../../services/media/media_request_scheduler.dart';
import '../../services/offline/offline_playback_service.dart';
import '../../utils/image_decode.dart';

final artworkFallbackColors = [
  Colors.blue[300]!,
  Colors.purple[300]!,
  Colors.green[300]!,
  Colors.orange[300]!,
  Colors.pink[300]!,
];

enum ArtworkSizeHint { thumbnail, full }

class CachedArtwork extends StatefulWidget {
  final String albumId;
  final String? artworkUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final Widget? fallback;
  final Color? fallbackColor;
  final IconData fallbackIcon;
  final double fallbackIconSize;
  final ArtworkSizeHint sizeHint;
  final Widget Function(ImageProvider cover)? imageBuilder;

  const CachedArtwork({
    super.key,
    required this.albumId,
    this.artworkUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.fallback,
    this.fallbackColor,
    this.fallbackIcon = Icons.album,
    this.fallbackIconSize = 48,
    this.sizeHint = ArtworkSizeHint.full,
    this.imageBuilder,
  });

  @override
  State<CachedArtwork> createState() => _CachedArtworkState();
}

class _CachedArtworkState extends State<CachedArtwork> {
  static final _pendingExtractions = <String>{};

  final _cacheManager = CacheManager();
  final _downloadManager = DownloadManager();
  final _offlineService = OfflinePlaybackService();
  final _connectionService = ConnectionService();

  String? _localPath;
  String? _networkFallbackUrl;
  bool _isLoading = true;
  bool _retriedUnreadableLocalFile = false;
  MediaRequestCancellationToken? _requestToken;
  ImageProvider? _displayedFileProvider;

  String get _cacheKey => widget.sizeHint == ArtworkSizeHint.thumbnail
      ? '${widget.albumId}_thumb'
      : widget.albumId;

  String? get _fallbackCacheKey {
    if (widget.sizeHint == ArtworkSizeHint.thumbnail) return widget.albumId;
    if (_offlineService.isOffline || _effectiveUrl == null) {
      return '${widget.albumId}_thumb';
    }
    return null;
  }

  String? get _effectiveUrl {
    final raw = widget.artworkUrl;
    if (raw == null || raw.isEmpty) return null;
    final resolved = _connectionService.resolveServerUrl(raw);
    if (resolved == null || resolved.isEmpty) return null;
    if (widget.sizeHint != ArtworkSizeHint.thumbnail) return resolved;
    return '$resolved${resolved.contains('?') ? '&' : '?'}size=thumbnail';
  }

  MediaRequestPriority get _requestPriority =>
      widget.sizeHint == ArtworkSizeHint.thumbnail
          ? MediaRequestPriority.visibleNow
          : MediaRequestPriority.nearby;

  bool get _useLayoutBoundsForImage =>
      !(widget.width ?? widget.height ?? double.infinity).isFinite;

  @override
  void initState() {
    super.initState();
    final memoryPath = _cacheManager.getArtworkPathSync(_cacheKey);
    if (memoryPath != null) {
      _localPath = memoryPath;
      _isLoading = false;
      _revalidateCachedArtwork(memoryPath);
    } else {
      _loadArtwork();
    }
  }

  @override
  void didUpdateWidget(CachedArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.albumId != widget.albumId ||
        oldWidget.artworkUrl != widget.artworkUrl ||
        oldWidget.sizeHint != widget.sizeHint) {
      _cancelRequest();
      _retriedUnreadableLocalFile = false;
      _loadArtwork();
    }
  }

  @override
  void dispose() {
    _cancelRequest();
    super.dispose();
  }

  void _cancelRequest() {
    _requestToken?.cancel();
    _requestToken = null;
  }

  bool _isActive(MediaRequestCancellationToken token) =>
      mounted && _requestToken == token && !token.isCancelled;

  void _setLoaded(
    MediaRequestCancellationToken token, {
    String? localPath,
    String? networkUrl,
  }) {
    if (!_isActive(token)) return;
    setState(() {
      _localPath = localPath;
      _networkFallbackUrl = networkUrl;
      _isLoading = false;
    });
  }

  Future<void> _loadArtwork() async {
    if (!mounted) return;
    _cancelRequest();
    final token = _requestToken = MediaRequestCancellationToken();
    final cacheKey = _cacheKey;
    final effectiveUrl = _effectiveUrl;

    final memoryPath = _cacheManager.getArtworkPathSync(cacheKey);
    if (memoryPath != null) {
      _setLoaded(token, localPath: memoryPath);
      return;
    }

    setState(() {
      _isLoading = true;
      _localPath = null;
      _networkFallbackUrl = null;
    });

    try {
      var path = await _cacheManager.getArtworkPathWithFallback(
        cacheKey,
        _fallbackCacheKey,
      );
      if (path != null && await File(path).exists()) {
        _setLoaded(token, localPath: path);
        if (_isActive(token)) _revalidateCachedArtwork(path);
        return;
      }

      path = await _tryExtractFromLocalFile(token);
      if (path != null && await File(path).exists()) {
        _setLoaded(token, localPath: path);
        return;
      }

      if (_offlineService.isOffline || effectiveUrl == null) {
        _setLoaded(token);
        return;
      }

      Future<String?> fetch() => _cacheManager.cacheArtwork(
            cacheKey,
            effectiveUrl,
            priority: _requestPriority,
            cancellationToken: token,
          );
      path = await fetch();
      if (path == null && _requestToken == token && !token.isCancelled) {
        await Future<void>.delayed(const Duration(milliseconds: 220));
        if (_requestToken == token && !token.isCancelled) path = await fetch();
      }

      _setLoaded(
        token,
        localPath: path,
        networkUrl: path == null ? effectiveUrl : null,
      );
    } catch (e) {
      if (token.isCancelled) return;
      debugPrint(
          '[CachedArtwork] Error loading artwork for ${widget.albumId}: $e');
      _setLoaded(token);
    }
  }

  void _revalidateCachedArtwork(String displayedPath) {
    final effectiveUrl = _effectiveUrl;
    if (_offlineService.isOffline || effectiveUrl == null) return;

    unawaited(() async {
      final result = await _cacheManager.revalidateCachedArtwork(
        _cacheKey,
        effectiveUrl,
      );
      if (!result.changed) return;

      await FileImage(File(displayedPath)).evict();
      await _displayedFileProvider?.evict();
      if (!mounted || _localPath != displayedPath) return;
      setState(() {
        _localPath = result.path;
        _networkFallbackUrl = null;
        _isLoading = false;
      });
    }());
  }

  Future<String?> _tryExtractFromLocalFile(
    MediaRequestCancellationToken token,
  ) async {
    await _downloadManager.initialize();
    if (token.isCancelled) return null;

    var sourceKey = widget.albumId.trim();
    if (sourceKey.endsWith('_thumb')) {
      sourceKey = sourceKey.substring(0, sourceKey.length - 6);
    }
    if (sourceKey.isEmpty) return null;

    final extractionKey = 'source:$sourceKey';
    if (_pendingExtractions.contains(extractionKey)) {
      for (var i = 0; i < 6; i++) {
        if (token.isCancelled) return null;
        await Future<void>.delayed(const Duration(milliseconds: 60));
        final existing = await _cacheManager.getArtworkPathWithFallback(
          _cacheKey,
          _fallbackCacheKey,
        );
        if (existing != null && await File(existing).exists()) return existing;
      }
      return null;
    }

    _pendingExtractions.add(extractionKey);
    try {
      if (token.isCancelled) return null;
      final String? songPath;
      if (sourceKey.startsWith('song_') && sourceKey.length > 5) {
        final songId = sourceKey.substring(5).trim();
        songPath = songId.isEmpty
            ? null
            : _downloadManager.getDownloadedSongPath(songId);
      } else {
        songPath = _downloadManager.getAnyDownloadedSongPathForAlbum(sourceKey);
      }

      if (songPath == null || songPath.isEmpty || !await File(songPath).exists()) {
        return null;
      }
      final bytes = await LocalArtworkExtractor.extractArtwork(songPath);
      if (token.isCancelled || bytes == null || bytes.isEmpty) return null;
      return await _cacheManager.cacheArtworkFromBytes(_cacheKey, bytes);
    } catch (e) {
      debugPrint(
          '[CachedArtwork] Local artwork extraction failed for ${widget.albumId}: $e');
      return null;
    } finally {
      _pendingExtractions.remove(extractionKey);
    }
  }

  void _retryAfterUnreadableLocalFile(String failedPath) {
    if (_retriedUnreadableLocalFile) return;
    _retriedUnreadableLocalFile = true;
    _cacheManager.forgetArtworkPath(failedPath);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        final file = File(failedPath);
        if (await file.exists()) await file.delete();
      } catch (_) {}
      if (mounted && _localPath == failedPath) await _loadArtwork();
    });
  }

  @override
  Widget build(BuildContext context) {
    final imageBuilder = widget.imageBuilder;
    if (imageBuilder != null) {
      if (_isLoading) return const SizedBox.shrink();
      if (_localPath != null) return imageBuilder(FileImage(File(_localPath!)));
      if (_networkFallbackUrl != null && !_offlineService.isOffline) {
        return imageBuilder(
          NetworkImage(
            _networkFallbackUrl!,
            headers: _connectionService.authHeaders,
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final Widget imageWidget;
    if (_isLoading) {
      imageWidget = _buildTile(showLoading: true);
    } else if (_localPath != null) {
      final path = _localPath!;
      final file = File(path);
      imageWidget = _buildSizedImage(
        provider: (ctx, size) => _displayedFileProvider =
            resizedForDisplay(ctx, FileImage(file), size),
        errorBuilder: (_, __, ___) {
          _retryAfterUnreadableLocalFile(path);
          return _buildFallback();
        },
      );
    } else if (_networkFallbackUrl != null && !_offlineService.isOffline) {
      imageWidget = _buildSizedImage(
        provider: (ctx, size) => resizedForDisplay(
          ctx,
          NetworkImage(
            _networkFallbackUrl!,
            headers: _connectionService.authHeaders,
          ),
          size,
        ),
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : _buildTile(showLoading: true),
        errorBuilder: (_, __, ___) => _buildFallback(),
      );
    } else {
      imageWidget = _buildFallback();
    }

    return widget.borderRadius != null
        ? ClipRRect(borderRadius: widget.borderRadius!, child: imageWidget)
        : imageWidget;
  }

  Widget _buildSizedImage({
    required ImageProvider Function(BuildContext, double?) provider,
    ImageLoadingBuilder? loadingBuilder,
    required ImageErrorWidgetBuilder errorBuilder,
  }) {
    Widget buildImage(BuildContext ctx, double? w, double? h) => Image(
          image: provider(ctx, w ?? h),
          width: w,
          height: h,
          fit: widget.fit,
          gaplessPlayback: true,
          loadingBuilder: loadingBuilder,
          errorBuilder: errorBuilder,
        );

    if (!_useLayoutBoundsForImage) {
      return buildImage(context, widget.width, widget.height);
    }
    return LayoutBuilder(
      builder: (ctx, c) => buildImage(
        ctx,
        c.maxWidth.isFinite ? c.maxWidth : null,
        c.maxHeight.isFinite ? c.maxHeight : null,
      ),
    );
  }

  Widget _buildFallback() => widget.fallback ?? _buildTile();

  Widget _buildTile({bool showLoading = false}) => Container(
        width: widget.width,
        height: widget.height,
        color: widget.fallbackColor ??
            artworkFallbackColors[(widget.albumId.hashCode % 5).abs()],
        child: showLoading
            ? const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white54,
                  ),
                ),
              )
            : Icon(
                widget.fallbackIcon,
                size: widget.fallbackIconSize,
                color: Colors.white,
              ),
      );
}
