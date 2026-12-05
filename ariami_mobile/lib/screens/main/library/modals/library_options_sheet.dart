import 'dart:async';
import 'package:ariami_core/models/library_curation.dart';
import 'package:flutter/material.dart';
import '../../../../services/curation/library_curation_service.dart';
import '../../../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../../curation/curate_library_screen.dart';
import '../library_controller.dart';

class LibraryOptionsSheet extends StatelessWidget {
  final LibraryController controller;
  final bool isOffline;
  final VoidCallback onRefresh;

  const LibraryOptionsSheet({
    super.key,
    required this.controller,
    required this.isOffline,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final state = controller.state;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.arrow_circle_down_rounded),
              title: const Text('Downloaded Only'),
              value: state.showDownloadedOnly,
              onChanged: (_) => controller.toggleShowDownloadedOnly(),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.grid_view_rounded),
              title: const Text('Grid View'),
              value: state.isGridView,
              onChanged: (_) => controller.toggleViewMode(),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.all_inclusive_rounded),
              title: const Text('Mix Playlists & Albums'),
              value: state.isMixedMode,
              onChanged: (_) => controller.toggleMixedMode(),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.tune_rounded),
              title: const Text('Curate My Library…'),
              subtitle: Text(
                UserLibraryCuration.formatSummaryLabel(
                  LibraryCurationService().curation.toSummaryJson(),
                ),
              ),
              enabled: !isOffline,
              onTap: isOffline
                  ? null
                  : () {
                      final rootNav =
                          Navigator.of(context, rootNavigator: true);
                      Navigator.pop(context);
                      unawaited(
                        rootNav.push<bool>(
                          MaterialPageRoute(
                            builder: (_) => const CurateLibraryScreen(),
                          ),
                        ),
                      );
                    },
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add_check_rounded),
              title: const Text('Select Multiple'),
              onTap: () {
                Navigator.pop(context);
                controller.enterSelectionMode();
              },
            ),
            ListTile(
              leading: const Icon(Icons.sync_rounded),
              title: const Text('Refresh Library'),
              enabled: !isOffline,
              onTap: isOffline
                  ? null
                  : () {
                      Navigator.pop(context);
                      onRefresh();
                    },
            ),
          ],
        );
      },
    );
  }
}

Future<void> showLibraryOptionsSheet({
  required BuildContext context,
  required LibraryController controller,
  required bool isOffline,
  required VoidCallback onRefresh,
}) =>
    showAriamiSheet<void>(
      context: context,
      header: const AriamiSheetHeader(
        title: 'Library Options',
        leading: Icon(Icons.tune_rounded),
      ),
      child: LibraryOptionsSheet(
        controller: controller,
        isOffline: isOffline,
        onRefresh: onRefresh,
      ),
    );
