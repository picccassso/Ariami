import 'package:flutter/material.dart';
import '../../models/api_models.dart';
import '../album_detail_screen.dart';
import '../artist_detail_screen.dart';
import '../settings/connection_settings_screen.dart';
import '../settings/downloads/downloads_screen.dart';
import '../settings/equalizer_screen.dart';
import '../settings/general_settings_screen.dart';
import '../settings/import_export_screen.dart';
import '../settings/music_discovery_screen.dart';
import '../settings/playback_settings_screen.dart';
import '../settings/profile_screen.dart';
import '../settings/quality_settings_screen.dart';
import '../settings/recently_played_screen.dart';
import '../settings/stats/streaming_stats_screen.dart';
import '../settings/tv_license_screen.dart';
import 'nested_tab_navigator.dart';
import 'settings_screen.dart';

final settingsNavigatorKey = GlobalKey<NavigatorState>();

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
        final page = switch (settings.name) {
          '/connection' => const ConnectionSettingsScreen(),
          '/downloads' => const DownloadsScreen(),
          '/stats' => const StreamingStatsScreen(),
          '/discover' => const MusicDiscoveryScreen(),
          '/recently-played' => const RecentlyPlayedScreen(),
          '/import-export' => const ImportExportScreen(),
          '/playback' => const PlaybackSettingsScreen(),
          '/general' => const GeneralSettingsScreen(),
          '/quality' => const QualitySettingsScreen(),
          '/equalizer' => const EqualizerScreen(),
          '/profile' => const ProfileScreen(),
          '/tv-license' => const TvLicenseScreen(),
          '/album' => AlbumDetailScreen(album: settings.arguments as AlbumModel),
          '/artist' =>
            ArtistDetailScreen(artistName: settings.arguments as String),
          _ => const SettingsScreen(),
        };
        return MaterialPageRoute(builder: (_) => page, settings: settings);
      },
    );
  }
}
