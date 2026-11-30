import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../album_detail_screen.dart';
import '../artist_detail_screen.dart';
import 'settings_screen.dart';
import '../settings/connection_settings_screen.dart';
import '../settings/downloads/downloads_screen.dart';
import '../settings/equalizer_screen.dart';
import '../settings/general_settings_screen.dart';
import '../settings/import_export_screen.dart';
import '../settings/music_discovery_screen.dart';
import '../settings/playback_settings_screen.dart';
import '../settings/quality_settings_screen.dart';
import '../settings/recently_played_screen.dart';
import '../settings/stats/streaming_stats_screen.dart';
import '../settings/profile_screen.dart';
import '../settings/tv_license_screen.dart';
import 'nested_tab_navigator.dart';

final GlobalKey<NavigatorState> settingsNavigatorKey =
    GlobalKey<NavigatorState>();

/// Wrapper widget that provides nested navigation for the Settings tab.
/// This allows detail screens to be shown within the tab
/// while keeping the bottom navigation bar and mini player visible.
class SettingsNavigator extends StatelessWidget {
  const SettingsNavigator({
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
      navigatorKey: settingsNavigatorKey,
      onBackAtRoot: onBackAtRoot,
      isActive: isActive,
      onCanPopChanged: onCanPopChanged,
      onGenerateRoute: (settings) {
        Widget page;

        switch (settings.name) {
          case '/':
            page = const SettingsScreen();
            break;
          case '/connection':
            page = const ConnectionSettingsScreen();
            break;
          case '/downloads':
            page = const DownloadsScreen();
            break;
          case '/stats':
            page = const StreamingStatsScreen();
            break;
          case '/discover':
            page = const MusicDiscoveryScreen();
            break;
          case '/recently-played':
            page = const RecentlyPlayedScreen();
            break;
          case '/import-export':
            page = const ImportExportScreen();
            break;
          case '/playback':
            page = const PlaybackSettingsScreen();
            break;
          case '/general':
            page = const GeneralSettingsScreen();
            break;
          case '/quality':
            page = const QualitySettingsScreen();
            break;
          case '/equalizer':
            page = const EqualizerScreen();
            break;
          case '/profile':
            page = const ProfileScreen();
            break;
          case '/tv-license':
            page = const TvLicenseScreen();
            break;
          case '/album':
            final album = settings.arguments as AlbumModel;
            page = AlbumDetailScreen(album: album);
            break;
          case '/artist':
            final artistName = settings.arguments as String;
            page = ArtistDetailScreen(artistName: artistName);
            break;
          default:
            page = const SettingsScreen();
        }

        return MaterialPageRoute(
          builder: (context) => page,
          settings: settings,
        );
      },
    );
  }
}
