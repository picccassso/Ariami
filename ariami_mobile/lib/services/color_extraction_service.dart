import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:palette_generator/palette_generator.dart';

import '../models/gradient_colors.dart';
import '../models/song.dart';
import '../utils/dynamic_theme_seed.dart';
import 'api/connection_service.dart';
import 'cache/cache_manager.dart';

class ColorExtractionService extends ChangeNotifier {
  static final ColorExtractionService _instance =
      ColorExtractionService._internal();
  factory ColorExtractionService() => _instance;
  ColorExtractionService._internal() {
    _cacheManager.cacheUpdateStream.listen(_onCacheUpdated);
  }

  final CacheManager _cacheManager = CacheManager();
  final ConnectionService _connectionService = ConnectionService();
  final Map<String, GradientColors> _colorCache = {};
  final Set<String> _pendingExtractions = {};

  GradientColors _currentColors = GradientColors.fallback;
  String? _currentCacheId;
  String? _requestedCacheId;
  Song? _requestedSong;

  GradientColors get currentColors => _currentColors;
  String? get currentCacheId => _currentCacheId;

  static String _cacheIdFor(String songId, String? albumId) =>
      albumId ?? 'song_$songId';

  Future<void> extractColorsForSong(Song? song) async {
    if (song == null) {
      _requestedCacheId = null;
      _requestedSong = null;
      _resetCurrent();
      return;
    }

    final cacheId = _cacheIdFor(song.id, song.albumId);
    _requestedCacheId = cacheId;
    _requestedSong = song;
    if (cacheId == _currentCacheId) return;

    final cached = _colorCache[cacheId];
    if (cached != null) {
      _publishIfCurrent(cacheId, cached);
      return;
    }
    if (!_pendingExtractions.add(cacheId)) return;

    try {
      final colors = await _extractColors(song.id, song.albumId);
      if (colors == null) {
        if (_requestedCacheId == cacheId) _resetCurrent();
        return;
      }
      _colorCache[cacheId] = colors;
      _publishIfCurrent(cacheId, colors);
    } catch (e) {
      debugPrint('[ColorExtractionService] Error extracting colors: $e');
      if (_requestedCacheId == cacheId) _resetCurrent();
    } finally {
      _pendingExtractions.remove(cacheId);
    }
  }

  void _publishIfCurrent(String cacheId, GradientColors colors) {
    if (_requestedCacheId != cacheId) return;
    _currentColors = colors;
    _currentCacheId = cacheId;
    notifyListeners();
  }

  void _resetCurrent() {
    _currentColors = GradientColors.fallback;
    _currentCacheId = null;
    notifyListeners();
  }

  void _onCacheUpdated(CacheUpdateEvent event) {
    if (!event.affectsArtworkCache) return;
    final song = _requestedSong;
    if (song == null) return;
    if (_currentCacheId == _cacheIdFor(song.id, song.albumId)) return;
    unawaited(extractColorsForSong(song));
  }

  Future<Color> getDominantColorForSong(String songId, String? albumId) async {
    final cacheId = _cacheIdFor(songId, albumId);
    final cached = _colorCache[cacheId];
    if (cached != null) return cached.primary;

    try {
      final colors = await _extractColors(songId, albumId);
      if (colors == null) return GradientColors.fallback.primary;
      _colorCache[cacheId] = colors;
      return colors.primary;
    } catch (e) {
      debugPrint(
        '[ColorExtractionService] Error extracting color for song $songId: $e',
      );
      return GradientColors.fallback.primary;
    }
  }

  Future<GradientColors?> _extractColors(String songId, String? albumId) async {
    final cacheId = _cacheIdFor(songId, albumId);
    final cachedPath = await _cacheManager.getArtworkPathWithFallback(
      albumId != null ? '${albumId}_thumb' : cacheId,
      albumId != null ? cacheId : null,
    );
    if (cachedPath != null) {
      final file = File(cachedPath);
      if (await file.exists()) {
        final colors = await _extractFromProvider(FileImage(file));
        if (colors != null) return colors;
      }
    }

    if (!_connectionService.isConnected) return null;
    final serverInfo = _connectionService.serverInfo;
    if (serverInfo == null) return null;
    final url = albumId != null
        ? '${serverInfo.baseUrl}/api/artwork/$albumId'
        : '${serverInfo.baseUrl}/api/song-artwork/$songId';
    final separator = url.contains('?') ? '&' : '?';
    return _extractFromProvider(
      NetworkImage(
        '$url${separator}size=thumbnail',
        headers: _connectionService.authHeaders,
      ),
    );
  }

  Future<GradientColors?> _extractFromProvider(ImageProvider provider) async {
    try {
      final palette = await PaletteGenerator.fromImageProvider(
        ResizeImage.resizeIfNeeded(120, null, provider),
        size: const Size(120, 120),
        maximumColorCount: 16,
      );
      return _colorsFromPalette(palette);
    } catch (e) {
      debugPrint('[ColorExtractionService] Error extracting palette: $e');
      return null;
    }
  }

  GradientColors _colorsFromPalette(PaletteGenerator palette) {
    final primary = palette.dominantColor?.color ??
        palette.vibrantColor?.color ??
        GradientColors.fallback.primary;
    final swatches = [
      for (final s in palette.paletteColors)
        (color: s.color, population: s.population),
    ];
    final themeSeed = selectDynamicThemeSeed(swatches);
    return GradientColors(
      primary: primary,
      secondary: palette.darkMutedColor?.color ??
          palette.darkVibrantColor?.color ??
          _darken(primary, 0.3),
      accent: palette.lightVibrantColor?.color ?? palette.vibrantColor?.color,
      themeSeed: themeSeed,
      ambientColors:
          themeSeed != null ? selectAmbientColors(swatches, themeSeed) : null,
    );
  }

  Color _darken(Color color, double factor) => Color.fromARGB(
        (color.a * 255).round(),
        (color.r * 255 * (1 - factor)).round(),
        (color.g * 255 * (1 - factor)).round(),
        (color.b * 255 * (1 - factor)).round(),
      );

  void clearCache() {
    _colorCache.clear();
    _requestedCacheId = null;
    _requestedSong = null;
    _resetCurrent();
  }
}
