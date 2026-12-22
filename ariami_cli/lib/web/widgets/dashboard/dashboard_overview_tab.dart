import 'package:ariami_core/models/music_availability.dart';
import 'package:flutter/material.dart';

import 'package:ariami_core/models/listening_stats_models.dart';
import 'package:ariami_core/models/playlist_suggestion.dart';
import 'package:ariami_core/services/update/server_update_checker.dart';

import '../../utils/layout.dart';
import 'auth_required_banner.dart';
import 'dashboard_keep_alive_tab.dart';
import 'library_stats_section.dart';
import 'server_status_card.dart';
import 'server_update_banner.dart';
import 'spotify_stats_section.dart';
import 'suggested_playlists_section.dart';

class DashboardOverviewTab extends StatelessWidget {
  const DashboardOverviewTab({
    super.key,
    required this.serverRunning,
    this.musicAvailability = MusicAvailability.unknown,
    required this.isScanning,
    required this.pulseController,
    required this.authRequired,
    required this.songCount,
    required this.albumCount,
    required this.connectedClients,
    required this.connectedUsers,
    required this.activeSessions,
    required this.lastScanTimeFormatted,
    required this.playlistSuggestions,
    required this.decidingSuggestionPaths,
    required this.onImportSuggestion,
    required this.onIgnoreSuggestion,
    required this.onRescanLibrary,
    this.onUploadMusic,
    required this.onImportSpotifyStats,
    required this.onRemoveSpotifyStats,
    required this.spotifyImportStatus,
    this.lanServer,
    this.lanServerAlias,
    this.tailscaleServer,
    this.tailscaleServerAlias,
    this.serverUpdate,
    this.showUpdateBanner = false,
    this.onShowUpdateDetails,
    this.onDismissUpdateBanner,
  });

  final bool serverRunning;
  final MusicAvailability musicAvailability;
  final bool isScanning;
  final AnimationController pulseController;
  final bool authRequired;
  final int songCount;
  final int albumCount;
  final int connectedClients;
  final int connectedUsers;
  final int activeSessions;
  final String lastScanTimeFormatted;
  final List<PlaylistSuggestion> playlistSuggestions;
  final Set<String> decidingSuggestionPaths;
  final void Function(PlaylistSuggestion suggestion) onImportSuggestion;
  final void Function(PlaylistSuggestion suggestion) onIgnoreSuggestion;
  final VoidCallback onRescanLibrary;
  final VoidCallback? onUploadMusic;
  final VoidCallback onImportSpotifyStats;
  final VoidCallback onRemoveSpotifyStats;
  final SpotifyImportStatus? spotifyImportStatus;
  final String? lanServer;
  final String? lanServerAlias;
  final String? tailscaleServer;
  final String? tailscaleServerAlias;
  final ServerUpdateInfo? serverUpdate;
  final bool showUpdateBanner;
  final VoidCallback? onShowUpdateDetails;
  final VoidCallback? onDismissUpdateBanner;

  @override
  Widget build(BuildContext context) {
    final gap = AppLayout.sectionGap(AppLayout.of(context));

    return DashboardKeepAliveTab(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ServerStatusCard(
            serverRunning: serverRunning,
            musicAvailability: musicAvailability,
            isScanning: isScanning,
            pulseController: pulseController,
            lanServer: lanServer,
            lanServerAlias: lanServerAlias,
            tailscaleServer: tailscaleServer,
            tailscaleServerAlias: tailscaleServerAlias,
            serverUpdate: serverUpdate,
            onShowUpdateDetails: onShowUpdateDetails,
          ),
          if (showUpdateBanner &&
              serverUpdate != null &&
              serverUpdate!.updateAvailable &&
              onShowUpdateDetails != null &&
              onDismissUpdateBanner != null) ...[
            const SizedBox(height: 12),
            ServerUpdateBanner(
              update: serverUpdate!,
              onShowDetails: onShowUpdateDetails!,
              onDismiss: onDismissUpdateBanner!,
            ),
          ],
          if (authRequired) ...[
            const SizedBox(height: 12),
            const AuthRequiredBanner(),
          ],
          SizedBox(height: gap),
          LibraryStatsSection(
            songCount: songCount,
            albumCount: albumCount,
            connectedClients: connectedClients,
            connectedUsers: connectedUsers,
            activeSessions: activeSessions,
            lastScanTimeFormatted: lastScanTimeFormatted,
            isScanning: isScanning,
            onRescanLibrary: onRescanLibrary,
            onUploadMusic: onUploadMusic,
          ),
          if (playlistSuggestions.isNotEmpty) ...[
            SizedBox(height: gap),
            SuggestedPlaylistsSection(
              suggestions: playlistSuggestions,
              decidingFolderPaths: decidingSuggestionPaths,
              onImport: onImportSuggestion,
              onIgnore: onIgnoreSuggestion,
            ),
          ],
          SizedBox(height: gap),
          SpotifyStatsSection(
            importStatus: spotifyImportStatus,
            onImportSpotifyStats: onImportSpotifyStats,
            onRemoveSpotifyStats: onRemoveSpotifyStats,
          ),
        ],
      ),
    );
  }
}
