import 'package:flutter/material.dart';

import 'artist_picker_sheet.dart';

class ArtistLink extends StatelessWidget {
  const ArtistLink({
    super.key,
    required this.name,
    this.style,
    this.maxLines = 1,
    this.enabled = true,
  });

  final String name;
  final TextStyle? style;
  final int maxLines;
  final bool enabled;

  Future<void> _handleTap(BuildContext context) async {
    final selected = await openArtistOrPicker(context, artistName: name);
    if (selected == null || !context.mounted) return;

    final route = ModalRoute.of(context);
    final args = route?.settings.arguments;
    if (route?.settings.name == '/artist' &&
        args is String &&
        args.trim().toLowerCase() == selected.trim().toLowerCase()) {
      return;
    }

    Navigator.of(context).pushNamed('/artist', arguments: selected);
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(
      name,
      style: style,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
    return enabled
        ? GestureDetector(onTap: () => _handleTap(context), child: text)
        : text;
  }
}
