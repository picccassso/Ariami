import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../album_detail_screen.dart';
import '../artist_detail_screen.dart';
import '../playlist/playlist_detail_screen.dart';
import 'library_screen.dart';
import 'nested_tab_navigator.dart';

final GlobalKey<NavigatorState> libraryNavigatorKey =
    GlobalKey<NavigatorState>();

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
        Widget page;

        switch (settings.name) {
          case '/':
            page = const LibraryScreen();
            break;
          case '/album':
            final album = settings.arguments as AlbumModel;
            page = AlbumDetailScreen(album: album);
            break;
          case '/playlist':
            final playlistId = settings.arguments as String;
            page = PlaylistDetailScreen(playlistId: playlistId);
            break;
          case '/artist':
            final artistName = settings.arguments as String;
            page = ArtistDetailScreen(artistName: artistName);
            break;
          default:
            page = const LibraryScreen();
        }

        return MaterialPageRoute(
          builder: (context) => page,
          settings: settings,
        );
      },
    );
  }
}
