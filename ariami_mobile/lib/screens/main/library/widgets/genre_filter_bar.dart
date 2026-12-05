import 'package:ariami_core/services/recommendations/music_recommendation_models.dart';
import 'package:flutter/material.dart';
import '../../../../widgets/library/genre_label.dart';
import '../library_state.dart';

class GenreFilterBar extends StatefulWidget {
  const GenreFilterBar({
    super.key,
    required this.state,
    required this.onChanged,
  });

  final LibraryState state;
  final ValueChanged<String?> onChanged;

  @override
  State<GenreFilterBar> createState() => _GenreFilterBarState();
}

class _GenreFilterBarState extends State<GenreFilterBar> {
  static const _collapsedLimit = 8;
  bool _expanded = false;

  Widget _chip(String label, bool selected, VoidCallback onTap) => ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        visualDensity: VisualDensity.compact,
      );

  @override
  Widget build(BuildContext context) {
    final genres = widget.state.genreIndex.genres;
    if (genres.isEmpty) return const SizedBox.shrink();

    final selected = widget.state.genreFilter;
    final visible = visibleGenreFacets(
      genres,
      selected,
      limit: _collapsedLimit,
      expanded: _expanded,
    );
    final hidden = genres.length - _collapsedLimit;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        children: [
          _chip('All', selected == null, () => widget.onChanged(null)),
          for (final genre in visible) ...[
            const SizedBox(width: 8),
            _chip(
              '${musicDiscoveryTagLabel(genre)} (${widget.state.genreAlbumCount(genre)})',
              selected == genre,
              () => widget.onChanged(selected == genre ? null : genre),
            ),
          ],
          if (hidden > 0) ...[
            const SizedBox(width: 8),
            _chip(
              _expanded ? 'Show less' : '+$hidden more',
              false,
              () => setState(() => _expanded = !_expanded),
            ),
          ],
        ],
      ),
    );
  }
}
