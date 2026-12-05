import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../album_detail_screen.dart';
import '../artist_detail_screen.dart';
import '../playlist/playlist_detail_screen.dart';
import 'library_screen.dart';
import 'nested_tab_navigator.dart';

final libraryNavigatorKey = GlobalKey<NavigatorState>();

class LibraryNavigator extends StatelessWidget {
  const LibraryNavigator({
    super.key,
    this.onBackAtRoot,
    this.isActive = true,
    this.onCanPopChanged,
  });

  final VoidCallback? onBackAtRoot;
  final bool isActive;
  final ValueChanged<bool>? onCanPopChanged;

  @override
  Widget build(BuildContext context) {
    return NestedTabNavigator(
      navigatorKey: libraryNavigatorKey,
      onBackAtRoot: onBackAtRoot,
      isActive: isActive,
      onCanPopChanged: onCanPopChanged,
      onGenerateRoute: (settings) {
        final page = switch (settings.name) {
          '/album' => AlbumDetailScreen(album: settings.arguments as AlbumModel),
          '/playlist' =>
            PlaylistDetailScreen(playlistId: settings.arguments as String),
          '/artist' =>
            ArtistDetailScreen(artistName: settings.arguments as String),
          _ => const LibraryScreen(),
        };
        return MaterialPageRoute(builder: (_) => page, settings: settings);
      },
    );
  }
}
