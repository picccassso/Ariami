import 'dart:math';

import 'package:ariami_core/services/stats/credited_artist_splitter.dart';
import 'package:flutter/material.dart';

import '../../screens/main/library/library_controller.dart';
import '../../services/api/connection_service.dart';
import '../../services/artist_image_service.dart';
import 'cached_artwork.dart';
import 'mini_player_aware_bottom_sheet.dart';

Future<String?> openArtistOrPicker(
  BuildContext context, {
  required String artistName,
  String? songTitle,
  String? fallbackArtworkUrl,
  String? fallbackAlbumId,
}) async {
  final credits = CreditedArtistSplitter().split(artistName);
  if (credits.length <= 1) {
    return credits.isEmpty ? artistName : credits.first.display;
  }
  return showArtistPickerSheet(
    context: context,
    artistName: artistName,
    credits: credits,
    songTitle: songTitle,
    fallbackArtworkUrl: fallbackArtworkUrl,
    fallbackAlbumId: fallbackAlbumId,
  );
}

Future<String?> showArtistPickerSheet({
  required BuildContext context,
  required String artistName,
  List<CreditedArtist>? credits,
  String? songTitle,
  String? fallbackArtworkUrl,
  String? fallbackAlbumId,
}) {
  final resolved = credits ?? CreditedArtistSplitter().split(artistName);
  final theme = Theme.of(context);

  return showAriamiSheet<String>(
    context: context,
    header: AriamiSheetHeader(title: 'Artists', subtitle: songTitle),
    items: [
      for (final credit in resolved)
        ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          leading: SizedBox.square(
            dimension: 44,
            child: _ArtistAvatar(
              artistName: credit.display,
              fallbackArtworkUrl: fallbackArtworkUrl,
              fallbackAlbumId: fallbackAlbumId,
            ),
          ),
          title: Text(
            credit.display,
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          trailing: Icon(
            Icons.chevron_right,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.4),
          ),
          onTap: () => Navigator.of(context).pop(credit.display),
        ),
    ],
  );
}

typedef _ArtworkSource = ({String cacheId, String? url});

class _ArtistAvatar extends StatefulWidget {
  const _ArtistAvatar({
    required this.artistName,
    this.fallbackArtworkUrl,
    this.fallbackAlbumId,
  });

  final String artistName;
  final String? fallbackArtworkUrl;
  final String? fallbackAlbumId;

  @override
  State<_ArtistAvatar> createState() => _ArtistAvatarState();
}

class _ArtistAvatarState extends State<_ArtistAvatar> {
  late _ArtworkSource _source = _resolveArtwork();

  @override
  void didUpdateWidget(covariant _ArtistAvatar old) {
    super.didUpdateWidget(old);
    if (old.artistName != widget.artistName ||
        old.fallbackArtworkUrl != widget.fallbackArtworkUrl ||
        old.fallbackAlbumId != widget.fallbackAlbumId) {
      _source = _resolveArtwork();
    }
  }

  _ArtworkSource _resolveArtwork() {
    final normalizedKey = 'artist_${normalizeArtistKey(widget.artistName)}';
    final customVersion =
        ArtistImageService().artistImageVersion(widget.artistName);
    final apiClient = ConnectionService().apiClient;

    if (customVersion != null && apiClient != null) {
      return (
        cacheId: '${normalizedKey}_v$customVersion',
        url: apiClient.artistImageUrl(widget.artistName, version: customVersion),
      );
    }

    final library = LibraryController();
    final unique = <String, _ArtworkSource>{};

    void addAlbum(String id, String? coverArt) {
      if (coverArt != null && coverArt.isNotEmpty) {
        unique.putIfAbsent(id, () => (cacheId: id, url: coverArt));
      }
    }

    for (final album in [
      ...library.artistAlbums(widget.artistName),
      ...library.artistAppearsOn(widget.artistName),
    ]) {
      addAlbum(album.id, album.coverArt);
    }

    final albumsById = {for (final a in library.state.albums) a.id: a};
    for (final track in library.artistTracks(widget.artistName)) {
      final album = track.albumId != null ? albumsById[track.albumId] : null;
      if (album?.coverArt != null && album!.coverArt!.isNotEmpty) {
        addAlbum(album.id, album.coverArt);
      } else if (apiClient != null) {
        final id = 'song_${track.id}';
        unique.putIfAbsent(
          id,
          () => (cacheId: id, url: '${apiClient.baseUrl}/song-artwork/${track.id}'),
        );
      }
    }

    if (unique.isNotEmpty) {
      final list = unique.values.toList();
      return list[Random().nextInt(list.length)];
    }

    return (
      cacheId: widget.fallbackAlbumId ?? normalizedKey,
      url: widget.fallbackArtworkUrl,
    );
  }

  @override
  Widget build(BuildContext context) => ClipOval(
        child: CachedArtwork(
          key: ValueKey('artist-picker-${_source.cacheId}'),
          albumId: _source.cacheId,
          artworkUrl: _source.url,
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          fallbackIcon: Icons.person_rounded,
          fallbackIconSize: 22,
          sizeHint: ArtworkSizeHint.thumbnail,
        ),
      );
}
