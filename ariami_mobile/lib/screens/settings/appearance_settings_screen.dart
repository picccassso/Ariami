import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';

import '../../services/color_extraction_service.dart';
import '../../services/playback_manager.dart';
import '../../services/theme_service.dart';
import '../../utils/artwork_url.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/cached_artwork.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/settings/settings_section.dart';
import '../../widgets/settings/settings_tile.dart';
import 'settings_ui_helpers.dart';
import 'song_selection_screen.dart';

class AppearanceSettingsScreen extends StatefulWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  State<AppearanceSettingsScreen> createState() =>
      _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState extends State<AppearanceSettingsScreen> {
  static const _presetColors = [
    Color(0xFFFFFFFF), Color(0xFFE53935), Color(0xFF43A047), Color(0xFF1E88E5),
    Color(0xFF8E24AA), Color(0xFFFDD835), Color(0xFFF4511E), Color(0xFF00ACC1),
  ];

  final _theme = ThemeService();
  final _playback = PlaybackManager();

  Future<void> _applyStaticSong(String id, String title, String artist, String? albumId) async {
    final color = await ColorExtractionService().getDominantColorForSong(id, albumId);
    await _theme.setStaticSong(id, title, artist, albumId, color);
  }

  void _showColorPicker() {
    var pickerColor = _theme.customColor;
    showAriamiSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      header: const AriamiSheetSectionTitle('Pick a color'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ColorPicker(
              pickerColor: pickerColor,
              onColorChanged: (c) => pickerColor = c,
              pickerAreaHeightPercent: 0.8,
              enableAlpha: false,
              displayThumbColor: true,
              paletteType: PaletteType.hsvWithHue,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () {
                    _theme.setCustomColor(pickerColor);
                    _theme.setThemeSource(ThemeSource.custom);
                    Navigator.of(context).pop();
                  },
                  child: const Text('Save'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _themeRadio(ThemeSource value, String title, {String? subtitle, VoidCallback? onSelected}) =>
      RadioListTile<ThemeSource>(
        title: Text(title),
        subtitle: subtitle != null ? Text(subtitle) : null,
        value: value,
        // ignore: deprecated_member_use
        groupValue: _theme.themeSource,
        // ignore: deprecated_member_use
        onChanged: (selected) {
          if (selected == null) return;
          _theme.setThemeSource(selected);
          onSelected?.call();
        },
        activeColor: Theme.of(context).colorScheme.primary,
      );

  Widget _swatch(Color color, {required Color borderColor, bool selected = false, VoidCallback? onTap}) {
    final box = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: borderColor, width: selected ? 3 : 1),
      ),
      child: selected
          ? Icon(Icons.check, color: color.computeLuminance() > 0.5 ? Colors.black : Colors.white)
          : null,
    );
    return onTap == null ? box : GestureDetector(onTap: onTap, child: box);
  }

  Widget _buildStaticSongPreview() {
    final artwork = resolveSongArtwork(songId: _theme.staticSongId!, albumId: _theme.staticSongAlbumId);
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        CachedArtwork(
          albumId: artwork.cacheId,
          artworkUrl: artwork.url,
          width: 56,
          height: 56,
          borderRadius: BorderRadius.circular(6),
          fallbackIcon: Icons.music_note,
          fallbackIconSize: 28,
          sizeHint: ArtworkSizeHint.thumbnail,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _theme.staticSongTitle!,
                style: textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                _theme.staticSongArtist!,
                style: textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colorScheme = Theme.of(context).colorScheme;
    final border = isDark ? Colors.white24 : Colors.black12;

    return Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: ContentWidthLimiter(
        child: ListenableBuilder(
          listenable: Listenable.merge([_playback, _theme]),
          builder: (context, _) => ListView(
            padding: EdgeInsets.only(bottom: getMiniPlayerScrollBottomPadding(context) + 16),
            children: [
              SettingsSection(
                title: 'Theme source',
                tiles: [
                  _themeRadio(ThemeSource.systemNeutral, 'System',
                      subtitle: 'Neutral black/white based on device appearance'),
                  _themeRadio(ThemeSource.lightNeutral, 'Light', subtitle: 'Neutral white theme'),
                  _themeRadio(ThemeSource.darkNeutral, 'Dark', subtitle: 'Neutral black theme'),
                  _themeRadio(ThemeSource.preset, 'Preset colors'),
                  if (_theme.themeSource == ThemeSource.preset)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          for (final c in _presetColors)
                            _swatch(
                              c,
                              selected: _theme.presetColor.toARGB32() == c.toARGB32(),
                              borderColor: _theme.presetColor.toARGB32() == c.toARGB32()
                                  ? colorScheme.primary
                                  : border,
                              onTap: () => _theme.setPresetColor(c),
                            ),
                        ],
                      ),
                    ),
                  _themeRadio(
                    ThemeSource.custom,
                    'Custom color',
                    onSelected: () {
                      if (_theme.customColor == const Color(0xFFFFFFFF)) _showColorPicker();
                    },
                  ),
                  if (_theme.themeSource == ThemeSource.custom)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Row(
                        children: [
                          _swatch(_theme.customColor, borderColor: border),
                          const SizedBox(width: 16),
                          ElevatedButton(onPressed: _showColorPicker, child: const Text('Pick color')),
                        ],
                      ),
                    ),
                  _themeRadio(ThemeSource.dynamicCoverArt, 'Dynamic cover art',
                      subtitle: 'Theme changes based on the currently playing song'),
                  _themeRadio(ThemeSource.staticCoverArt, 'Static cover art',
                      subtitle: 'Use the cover art of a specific song'),
                  if (_theme.themeSource == ThemeSource.staticCoverArt)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ElevatedButton(
                              onPressed: _playback.currentSong == null
                                  ? null
                                  : () {
                                      final s = _playback.currentSong!;
                                      _applyStaticSong(s.id, s.title, s.artist, s.albumId);
                                    },
                              child: const Text('Use current song'),
                            ),
                            const SizedBox(width: 12),
                            ElevatedButton(
                              onPressed: () async {
                                final s = await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const SongSelectionScreen()),
                                );
                                if (s != null && mounted) {
                                  await _applyStaticSong(s.id, s.title, s.artist, s.albumId);
                                }
                              },
                              child: const Text('Use different song'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_theme.staticSongTitle != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: _buildStaticSongPreview(),
                    ),
                ],
              ),
              SettingsSection(
                title: 'Background',
                tiles: [
                  SettingsTile(
                    icon: Icons.graphic_eq_rounded,
                    title: 'Moving background',
                    subtitle: 'Drifts behind the full player while music plays '
                        'on this device, and pulses with the kick drum',
                    onTap: () => _theme.setMovingBackdrop(!_theme.movingBackdrop),
                    trailing: settingsSwitch(
                      colorScheme,
                      value: _theme.movingBackdrop,
                      onChanged: _theme.setMovingBackdrop,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
