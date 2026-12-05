import 'package:flutter/material.dart';

import '../../services/audio/gapless_playback_service.dart';
import '../../services/audio/keep_queue_on_tap_service.dart';
import '../../services/audio/play_buttons_follow_playback_service.dart';
import '../../services/audio/stack_play_next_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/settings/settings_section.dart';
import '../../widgets/settings/settings_tile.dart';
import 'settings_ui_helpers.dart';

class PlaybackSettingsScreen extends StatefulWidget {
  const PlaybackSettingsScreen({super.key});

  @override
  State<PlaybackSettingsScreen> createState() => _PlaybackSettingsScreenState();
}

class _PlaybackSettingsScreenState extends State<PlaybackSettingsScreen> {
  final _gapless = GaplessPlaybackService();
  final _playButtons = PlayButtonsFollowPlaybackService();
  final _keepQueue = KeepQueueOnTapService();
  final _stackPlayNext = StackPlayNextService();

  @override
  void initState() {
    super.initState();
    _gapless.initialize();
    _playButtons.initialize();
    _keepQueue.initialize();
    _stackPlayNext.initialize();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    SettingsTile toggleTile({
      required IconData icon,
      required String title,
      required String subtitle,
      required bool value,
      required ValueChanged<bool> onChanged,
    }) =>
        SettingsTile(
          icon: icon,
          title: title,
          subtitle: subtitle,
          onTap: () => onChanged(!value),
          trailing: settingsSwitch(colorScheme, value: value, onChanged: onChanged),
        );

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: settingsAppBar(context, 'Playback'),
      body: ContentWidthLimiter(
        child: ListenableBuilder(
          listenable: Listenable.merge([_gapless, _playButtons, _keepQueue, _stackPlayNext]),
          builder: (context, _) => ListView(
            padding: EdgeInsets.only(bottom: getMiniPlayerScrollBottomPadding(context)),
            children: [
              SettingsSection(
                title: 'Playback',
                tiles: [
                  toggleTile(
                    icon: Icons.playlist_play_rounded,
                    title: 'Gapless Playback',
                    subtitle: 'Play consecutive tracks without pauses',
                    value: _gapless.isEnabled,
                    onChanged: _gapless.setEnabled,
                  ),
                  toggleTile(
                    icon: Icons.play_circle_outline_rounded,
                    title: 'Play Button Follows Playback',
                    subtitle: 'Show Pause on the album or playlist that is '
                        'playing, here or on another device',
                    value: _playButtons.isEnabled,
                    onChanged: _playButtons.setEnabled,
                  ),
                  toggleTile(
                    icon: Icons.queue_play_next_rounded,
                    title: 'Keep My Queue When Tapping a Song',
                    subtitle: 'Play the song now, then carry on with your '
                        'queue from where you left off',
                    value: _keepQueue.isEnabled,
                    onChanged: _keepQueue.setEnabled,
                  ),
                  toggleTile(
                    icon: Icons.playlist_add_rounded,
                    title: 'Stack Play Next',
                    subtitle: 'Play Next adds after songs you already chose '
                        'to play next, instead of straight after this one',
                    value: _stackPlayNext.isEnabled,
                    onChanged: _stackPlayNext.setEnabled,
                  ),
                  SettingsTile(
                    icon: Icons.equalizer_rounded,
                    title: 'Equalizer',
                    subtitle: 'Presets and frequency bands',
                    onTap: () => Navigator.of(context).pushNamed('/equalizer'),
                  ),
                ],
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }
}
