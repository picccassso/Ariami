import 'package:flutter/material.dart';

import '../../../../models/album_stats.dart';
import '../../../../models/api_models.dart';
import '../../../../models/artist_stats.dart';
import '../../../../models/song_stats.dart';
import '../../../../services/stats/stats_artwork_resolver.dart';
import '../../../../utils/constants.dart';
import '../../../../widgets/common/cached_artwork.dart';

String _countLabel(int count, String singular) =>
    '$count ${count == 1 ? singular : '${singular}s'}';

class TopSongTile extends StatelessWidget {
  const TopSongTile({
    super.key,
    required this.stat,
    required this.rank,
    required this.artworkResolver,
  });

  final SongStats stat;
  final int rank;
  final StatsArtworkResolver artworkResolver;

  @override
  Widget build(BuildContext context) => _RankedStatTile(
        rank: rank,
        artwork: artworkResolver.forSong(stat),
        title: stat.songTitle ?? 'Unknown Track',
        subtitle: stat.songArtist ?? 'Unknown Artist',
        detail: '${stat.playCount} plays, ${stat.formattedTime}',
      );
}

class TopArtistTile extends StatelessWidget {
  const TopArtistTile({
    super.key,
    required this.stat,
    required this.rank,
    required this.artworkResolver,
  });

  final ArtistStats stat;
  final int rank;
  final StatsArtworkResolver artworkResolver;

  @override
  Widget build(BuildContext context) => _RankedStatTile(
        rank: rank,
        artwork: artworkResolver.forArtist(stat),
        fallbackIcon: Icons.person_rounded,
        title: stat.artistName,
        subtitle: stat.uniqueSongsCount > 0
            ? _countLabel(stat.uniqueSongsCount, 'song')
            : _countLabel(stat.playCount, 'play'),
        subtitleEllipsis: false,
        detail: '${stat.playCount} plays, ${stat.formattedTime}',
      );
}

class TopAlbumTile extends StatelessWidget {
  const TopAlbumTile({
    super.key,
    required this.stat,
    required this.rank,
    required this.artworkResolver,
    required this.albumsById,
  });

  final AlbumStats stat;
  final int rank;
  final StatsArtworkResolver artworkResolver;
  final Map<String, AlbumModel> albumsById;

  @override
  Widget build(BuildContext context) {
    final count = stat.uniqueSongsCount > 0
        ? _countLabel(stat.uniqueSongsCount, 'song')
        : _countLabel(stat.playCount, 'play');
    final album = albumsById[stat.albumId];
    return _RankedStatTile(
      rank: rank,
      artwork: artworkResolver.forAlbum(stat),
      title: stat.albumName ?? album?.title ?? 'Unknown Album',
      subtitle: stat.albumArtist ?? album?.artist ?? 'Unknown Artist',
      detail: '$count, ${stat.formattedTime}',
    );
  }
}

class _RankedStatTile extends StatelessWidget {
  const _RankedStatTile({
    required this.rank,
    required this.artwork,
    required this.title,
    required this.subtitle,
    required this.detail,
    this.fallbackIcon = Icons.album,
    this.subtitleEllipsis = true,
  });

  final int rank;
  final StatsArtworkIdentity artwork;
  final String title;
  final String subtitle;
  final String detail;
  final IconData fallbackIcon;
  final bool subtitleEllipsis;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? Colors.grey[700] : Colors.grey[400];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Text('$rank',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                  color: muted,
                  letterSpacing: -0.5,
                )),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.coverRadius),
            child: CachedArtwork(
              albumId: artwork.cacheId,
              artworkUrl: artwork.artworkUrl,
              width: 52,
              height: 52,
              fit: BoxFit.cover,
              fallbackIcon: fallbackIcon,
              fallbackIconSize: 24,
              sizeHint: ArtworkSizeHint.thumbnail,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isDark ? Colors.white : Colors.black,
                    )),
                const SizedBox(height: 2),
                Text(subtitle,
                    maxLines: subtitleEllipsis ? 1 : null,
                    overflow: subtitleEllipsis ? TextOverflow.ellipsis : null,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: isDark ? Colors.grey[500] : Colors.grey[600],
                    )),
                const SizedBox(height: 6),
                Text(detail,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    )),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
