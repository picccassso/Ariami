import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../album_detail_screen.dart';
import '../artist_detail_screen.dart';
import '../playlist/playlist_detail_screen.dart';
import 'nested_tab_navigator.dart';
import 'search_screen.dart';

final searchNavigatorKey = GlobalKey<NavigatorState>();

class SearchNavigator extends StatelessWidget {
  const SearchNavigator({
    super.key,
    this.onBackAtRoot,
    this.reselectionRequests,
    this.isActive = true,
    this.onCanPopChanged,
  });

  final VoidCallback? onBackAtRoot;
  final ValueListenable<int>? reselectionRequests;
  final bool isActive;
  final ValueChanged<bool>? onCanPopChanged;

  @override
  Widget build(BuildContext context) {
    return NestedTabNavigator(
      navigatorKey: searchNavigatorKey,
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
          _ => SearchScreen(reselectionRequests: reselectionRequests),
        };
        return MaterialPageRoute(builder: (_) => page, settings: settings);
      },
    );
  }
}
