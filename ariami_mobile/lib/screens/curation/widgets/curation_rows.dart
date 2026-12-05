import 'dart:io';

import 'package:ariami_core/models/library_curation_picker.dart';
import 'package:ariami_core/services/stats/credited_artist_splitter.dart';
import 'package:flutter/material.dart';

import '../../../services/api/connection_service.dart';
import '../../../services/artist_image_service.dart';
import '../../../services/playlist_service.dart';
import '../../../utils/artwork_url.dart';
import '../../../utils/constants.dart';
import '../../../widgets/common/cached_artwork.dart';
import '../../../widgets/library/playlist_artwork.dart';

const double kCurationRowHeight = 64.0;

String curationCountLabel(int count, String singular) =>
    '$count ${count == 1 ? singular : '${singular}s'}';

CurationArtistSelectionState curationBoolState(bool included) => included
    ? CurationArtistSelectionState.all
    : CurationArtistSelectionState.none;

class CurationCheckCircle extends StatelessWidget {
  const CurationCheckCircle({
    super.key,
    required this.state,
    required this.onTap,
    this.semanticsLabel,
  });

  final CurationArtistSelectionState state;
  final VoidCallback onTap;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isAll = state == CurationArtistSelectionState.all;
    final isPartial = state == CurationArtistSelectionState.partial;
    return Semantics(
      button: true,
      checked: isAll,
      label: semanticsLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isAll ? colors.textPrimary : (isPartial ? colors.surfaceHigh : Colors.transparent),
                border: Border.all(
                  color: isAll || isPartial ? colors.textPrimary : colors.textSecondary.withValues(alpha: 0.45),
                  width: 1.5,
                ),
              ),
              child: isAll
                  ? Icon(Icons.check_rounded, size: 14, color: colors.base)
                  : isPartial
                      ? Icon(Icons.remove_rounded, size: 14, color: colors.textPrimary)
                      : null,
            ),
          ),
        ),
      ),
    );
  }
}

class CurationArtistArtwork extends StatelessWidget {
  const CurationArtistArtwork({
    super.key,
    required this.artistName,
    this.fallbackAlbumId,
    this.fallbackAlbumCoverArt,
    this.fallbackSongId,
    this.size = 44,
  });

  final String artistName;
  final String? fallbackAlbumId, fallbackAlbumCoverArt, fallbackSongId;
  final double size;

  CachedArtwork _thumb(Key key, String albumId, String? url, Widget fallback) => CachedArtwork(
        key: key,
        albumId: albumId,
        artworkUrl: url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        sizeHint: ArtworkSizeHint.thumbnail,
        fallback: fallback,
      );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final apiClient = ConnectionService().apiClient;
    final trimmed = artistName.trim();
    Widget fallback = Container(
      width: size,
      height: size,
      color: colors.surfaceHigh,
      alignment: Alignment.center,
      child: Text(
        trimmed.isNotEmpty ? trimmed[0].toUpperCase() : '?',
        style: AppTheme.heading(size * 0.4, color: colors.textSecondary),
      ),
    );
    final songId = fallbackSongId?.trim();
    if (songId != null && songId.isNotEmpty) {
      fallback = _thumb(
        ValueKey('curation-artist-song-$songId'),
        'song_$songId',
        '/api/song-artwork/${Uri.encodeComponent(songId)}',
        fallback,
      );
    }
    final albumId = fallbackAlbumId?.trim();
    if (albumId != null && albumId.isNotEmpty) {
      fallback = _thumb(
        ValueKey('curation-artist-album-$albumId'),
        albumId,
        resolveAlbumArtworkUrl(albumId: albumId, coverArt: fallbackAlbumCoverArt),
        fallback,
      );
    }
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: ListenableBuilder(
          listenable: ArtistImageService(),
          builder: (_, __) {
            final version = ArtistImageService().artistImageVersion(artistName);
            if (version == null || apiClient == null) return fallback;
            final safeKey = Uri.encodeComponent(normalizeArtistKey(artistName));
            return _thumb(
              ValueKey('curation-artist-custom-${safeKey}_v$version'),
              'artist_${safeKey}_v$version',
              apiClient.artistImageUrl(artistName, version: version),
              fallback,
            );
          },
        ),
      ),
    );
  }
}

class CurationAlbumArtwork extends StatelessWidget {
  const CurationAlbumArtwork({super.key, required this.albumId, this.coverArt, this.size = 44});

  final String albumId;
  final String? coverArt;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.coverRadius),
        child: CachedArtwork(
          albumId: albumId,
          artworkUrl: resolveAlbumArtworkUrl(albumId: albumId, coverArt: coverArt),
          width: size,
          height: size,
          fit: BoxFit.cover,
          sizeHint: ArtworkSizeHint.thumbnail,
          fallbackIconSize: size * 0.5,
        ),
      );
}

class CurationPlaylistArtwork extends StatelessWidget {
  const CurationPlaylistArtwork({super.key, required this.playlist, required this.albumIds});

  final CurationCatalogPlaylist playlist;
  final List<String> albumIds;

  @override
  Widget build(BuildContext context) {
    final service = PlaylistService();
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.coverRadius),
      child: SizedBox.square(
        dimension: 44,
        child: ListenableBuilder(
          listenable: service,
          builder: (_, __) {
            final customPath = service.customImagePathForServerPlaylist(playlist.id);
            final customExists = customPath != null && File(customPath).existsSync();
            final artwork = PlaylistArtwork(
              playlistName: playlist.name,
              customImagePath: customPath,
              customImageExists: customExists,
              albumIds: albumIds,
              isLikedSongs: false,
              iconSize: 20,
              decodeWidth: 44,
            );
            final version = customExists ? null : service.serverPlaylistImageVersion(playlist.id);
            if (version == null) return artwork;
            final safeId = Uri.encodeComponent(playlist.id);
            return CachedArtwork(
              key: ValueKey('curation-playlist-custom-${safeId}_v$version'),
              albumId: 'playlist_${safeId}_v$version',
              artworkUrl: '/api/playlists/$safeId/image?v=$version',
              width: 44,
              height: 44,
              fit: BoxFit.cover,
              sizeHint: ArtworkSizeHint.thumbnail,
              fallback: artwork,
            );
          },
        ),
      ),
    );
  }
}

class CurationRowTile extends StatelessWidget {
  const CurationRowTile({
    super.key,
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.selectionState,
    required this.onTap,
    required this.onToggle,
    this.extraTrailing,
    this.highlighted = false,
  });

  final Widget leading;
  final String title, subtitle;
  final CurationArtistSelectionState selectionState;
  final VoidCallback onTap, onToggle;
  final Widget? extraTrailing;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SizedBox(
      height: kCurationRowHeight,
      child: Material(
        color: highlighted ? colors.surfaceHover : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.border.withValues(alpha: 0.6))),
            ),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: colors.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: colors.textSecondary, fontFeatures: AppTheme.tabular),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                if (extraTrailing != null) extraTrailing!,
                CurationCheckCircle(state: selectionState, onTap: onToggle, semanticsLabel: 'Toggle $title'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
