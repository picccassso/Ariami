import 'package:ariami_core/models/library_curation.dart';
import 'package:ariami_core/models/library_curation_picker.dart';
import 'package:flutter/material.dart';

import '../../../models/api_models.dart';
import '../../../utils/constants.dart';
import '../../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../../widgets/settings/settings_header.dart';
import 'curation_rows.dart';

Future<void> _showDetailSheet(
  BuildContext context, {
  required AriamiSheetHeader header,
  required double maxHeightFactor,
  required Widget Function(BuildContext, StateSetter) builder,
}) =>
    showAriamiSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      header: header,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor),
        child: StatefulBuilder(builder: builder),
      ),
    );

Future<void> showArtistCurationSheet(
  BuildContext context, {
  required CurationArtistGroup group,
  required CurationDraft draft,
  required Map<String, List<CurationCatalogSong>> songsByAlbum,
  required Map<String, AlbumModel> albumsById,
  required String? fallbackAlbumId,
  required String? fallbackSongId,
  required VoidCallback onChanged,
}) =>
    _showDetailSheet(
      context,
      maxHeightFactor: 0.72,
      header: AriamiSheetHeader(
        title: group.displayName,
        leading: CurationArtistArtwork(
          artistName: group.displayName,
          fallbackAlbumId: fallbackAlbumId,
          fallbackAlbumCoverArt: fallbackAlbumId == null ? null : albumsById[fallbackAlbumId]?.coverArt?.trim(),
          fallbackSongId: fallbackSongId,
          size: 36,
        ),
      ),
      builder: (_, setSheetState) => ArtistCurationDetailPane(
        group: group,
        draft: draft,
        songsByAlbum: songsByAlbum,
        albumsById: albumsById,
        onChanged: () {
          setSheetState(() {});
          onChanged();
        },
      ),
    );

Future<void> showAlbumTracksCurationSheet(
  BuildContext context, {
  required AlbumModel album,
  required List<CurationCatalogSong> tracks,
  required CurationDraft draft,
  required VoidCallback onChanged,
}) {
  final catalogAlbum = CurationCatalogAlbum(
    id: album.id,
    title: album.title,
    artist: album.artist,
    songCount: album.songCount,
  );
  return _showDetailSheet(
    context,
    maxHeightFactor: 0.68,
    header: AriamiSheetHeader(
      title: album.title,
      subtitle: '${album.artist} · ${tracks.length} tracks',
      leading: CurationAlbumArtwork(albumId: album.id, coverArt: album.coverArt, size: 40),
    ),
    builder: (sheetContext, setSheetState) {
      final colors = sheetContext.colors;
      final filter = draft.filter;
      void notify() {
        setSheetState(() {});
        onChanged();
      }

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          _SimpleToggleRow(
            title: 'Include entire album',
            bold: true,
            included: filter.isAlbumIncluded(albumId: album.id, artist: album.artist),
            onTap: () {
              draft.toggleAlbum(catalogAlbum);
              notify();
            },
          ),
          Divider(height: 1, color: colors.border),
          if (tracks.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text('No tracks found for this album.', style: TextStyle(color: colors.textSecondary)),
              ),
            )
          else
            for (final song in tracks)
              _SimpleToggleRow(
                title: song.title,
                trackNumber: song.trackNumber,
                included: filter.isSongIncluded(
                  songId: song.id,
                  artist: song.artist,
                  albumId: album.id,
                  albumArtist: album.artist,
                ),
                onTap: () {
                  draft.toggleSong(song, albumArtist: album.artist);
                  notify();
                },
              ),
        ],
      );
    },
  );
}

class ArtistCurationDetailPane extends StatefulWidget {
  const ArtistCurationDetailPane({
    super.key,
    required this.group,
    required this.draft,
    required this.songsByAlbum,
    required this.onChanged,
    this.albumsById = const {},
  });

  final CurationArtistGroup group;
  final CurationDraft draft;
  final Map<String, List<CurationCatalogSong>> songsByAlbum;
  final VoidCallback onChanged;
  final Map<String, AlbumModel> albumsById;

  @override
  State<ArtistCurationDetailPane> createState() => _ArtistCurationDetailPaneState();
}

class _ArtistCurationDetailPaneState extends State<ArtistCurationDetailPane> {
  final Set<String> _expandedAlbumIds = {};

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final group = widget.group;
    final draft = widget.draft;
    final filter = draft.filter;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          title: Text(
            'Include all albums & future releases',
            style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: colors.textPrimary),
          ),
          subtitle: Text(
            'New albums synced for ${group.displayName} appear automatically.',
            style: TextStyle(fontSize: 12, color: colors.textSecondary),
          ),
          value: draft.isArtistWholeEnabled(group.key),
          onChanged: (value) {
            draft.setArtistAllToggle(group, value);
            widget.onChanged();
          },
        ),
        Divider(height: 1, color: colors.border),
        for (final album in group.albums) ...[
          _buildAlbumRow(context, album, filter, draft),
          if (_expandedAlbumIds.contains(album.id))
            for (final song in widget.songsByAlbum[album.id] ?? const [])
              Padding(
                padding: const EdgeInsets.only(left: 28),
                child: _SimpleToggleRow(
                  title: song.title,
                  trackNumber: song.trackNumber,
                  included: filter.isSongIncluded(
                    songId: song.id,
                    artist: song.artist,
                    albumId: album.id,
                    albumArtist: album.artist,
                  ),
                  onTap: () {
                    draft.toggleSong(song, albumArtist: album.artist);
                    widget.onChanged();
                  },
                ),
              ),
        ],
        if (group.standaloneSongs.isNotEmpty) ...[
          Divider(height: 1, color: colors.border),
          const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 4), child: SettingsLabel('Standalone singles')),
          for (final song in group.standaloneSongs)
            _SimpleToggleRow(
              title: song.title,
              included: filter.isSongIncluded(songId: song.id, artist: song.artist),
              onTap: () {
                draft.toggleSong(song);
                widget.onChanged();
              },
            ),
        ],
      ],
    );
  }

  Widget _buildAlbumRow(
    BuildContext context,
    CurationCatalogAlbum album,
    LibraryCurationFilter filter,
    CurationDraft draft,
  ) {
    final expanded = _expandedAlbumIds.contains(album.id);
    void toggle() {
      draft.toggleAlbum(album);
      widget.onChanged();
    }

    return CurationRowTile(
      leading: CurationAlbumArtwork(albumId: album.id, coverArt: widget.albumsById[album.id]?.coverArt?.trim(), size: 40),
      title: album.title,
      subtitle: curationCountLabel(album.songCount, 'song'),
      selectionState: curationBoolState(filter.isAlbumIncluded(albumId: album.id, artist: album.artist)),
      onTap: toggle,
      onToggle: toggle,
      extraTrailing: IconButton(
        icon: Icon(expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: context.colors.textSecondary),
        tooltip: expanded ? 'Hide tracks' : 'Show tracks',
        visualDensity: VisualDensity.compact,
        onPressed: () => setState(() {
          expanded ? _expandedAlbumIds.remove(album.id) : _expandedAlbumIds.add(album.id);
        }),
      ),
    );
  }
}

class _SimpleToggleRow extends StatelessWidget {
  const _SimpleToggleRow({
    required this.title,
    required this.included,
    required this.onTap,
    this.trackNumber,
    this.bold = false,
  });

  final String title;
  final bool included, bold;
  final VoidCallback onTap;
  final int? trackNumber;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      onTap: onTap,
      child: Container(
        height: bold ? null : 46,
        padding: bold ? const EdgeInsets.fromLTRB(16, 10, 8, 10) : const EdgeInsets.fromLTRB(16, 0, 8, 0),
        decoration: bold
            ? null
            : BoxDecoration(border: Border(bottom: BorderSide(color: colors.border.withValues(alpha: 0.35)))),
        child: Row(
          children: [
            if (trackNumber != null && trackNumber! > 0)
              SizedBox(
                width: 28,
                child: Text('$trackNumber', style: TextStyle(fontSize: 12, color: colors.textSecondary, fontFeatures: AppTheme.tabular)),
              ),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: bold ? 14.5 : 13.5,
                  fontWeight: bold ? FontWeight.w600 : null,
                  color: colors.textPrimary,
                ),
              ),
            ),
            CurationCheckCircle(state: curationBoolState(included), onTap: onTap),
          ],
        ),
      ),
    );
  }
}
