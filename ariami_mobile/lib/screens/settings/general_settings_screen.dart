import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/settings/search_settings_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/settings/option_sheet.dart';
import '../../widgets/settings/settings_section.dart';
import '../../widgets/settings/settings_tile.dart';
import 'settings_ui_helpers.dart';

const recentSearchesLimitSheetKey = Key('recent_searches_limit_sheet');

class GeneralSettingsScreen extends StatefulWidget {
  const GeneralSettingsScreen({super.key});

  @override
  State<GeneralSettingsScreen> createState() => _GeneralSettingsScreenState();
}

class _GeneralSettingsScreenState extends State<GeneralSettingsScreen> {
  final _searchSettingsService = SearchSettingsService();

  @override
  void initState() {
    super.initState();
    _searchSettingsService.initialize();
  }

  int? _parseValidLimit(String text) {
    final parsed = int.tryParse(text.trim());
    if (parsed == null ||
        parsed < SearchSettingsService.minRecentSearchesLimit ||
        parsed > SearchSettingsService.maxRecentSearchesLimit) {
      return null;
    }
    return parsed;
  }

  Future<void> _showSearchModeSheet() => showAriamiSheet<void>(
        context: context,
        backgroundColor: Theme.of(context).colorScheme.surface,
        header: const AriamiSheetSectionTitle('Search Mode'),
        items: [
          for (final mode in SearchMode.values)
            OptionSheetTile(
              icon: mode == SearchMode.standard
                  ? Icons.search_rounded
                  : Icons.bolt_rounded,
              title: mode.label,
              subtitle: mode.description,
              selected: mode == _searchSettingsService.mode,
              onTap: () {
                Navigator.pop(context);
                _searchSettingsService.setMode(mode);
              },
            ),
        ],
      );

  Future<void> _showRecentSearchesLimitSheet() async {
    var isCustom = _searchSettingsService.isCustomRecentLimit;
    final controller = TextEditingController(
      text: _searchSettingsService.customRecentLimit.toString(),
    );
    final focusNode = FocusNode();
    String? errorText;
    const rangeError =
        'Enter a number between ${SearchSettingsService.minRecentSearchesLimit} and ${SearchSettingsService.maxRecentSearchesLimit}';

    await showAriamiSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      header: const AriamiSheetSectionTitle('Recent Searches Limit'),
      child: KeyedSubtree(
        key: recentSearchesLimitSheetKey,
        child: StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            Future<void> submit() async {
              if (isCustom) {
                final parsed = _parseValidLimit(controller.text);
                if (parsed == null) {
                  setSheetState(() => errorText = rangeError);
                  return;
                }
                Navigator.of(sheetContext).pop();
                await _searchSettingsService.setRecentSearchesLimit(
                  isCustom: true,
                  customLimit: parsed,
                );
              } else {
                Navigator.of(sheetContext).pop();
                await _searchSettingsService.setRecentSearchesLimit(isCustom: false);
              }
            }

            OptionSheetTile optionTile(bool value, IconData icon, String title, String subtitle) =>
                OptionSheetTile(
                  icon: icon,
                  title: title,
                  subtitle: subtitle,
                  selected: isCustom == value,
                  onTap: () => setSheetState(() {
                    isCustom = value;
                    if (isCustom) {
                      errorText = _parseValidLimit(controller.text) == null ? rangeError : null;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (focusNode.canRequestFocus) focusNode.requestFocus();
                      });
                    } else {
                      errorText = null;
                    }
                  }),
                );

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                optionTile(false, Icons.history_rounded, 'Standard (30)',
                    'Default limit of 30 recent searches'),
                optionTile(true, Icons.tune_rounded, 'Custom',
                    'Set a custom limit between 5 and 500'),
                if (isCustom)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: TextField(
                      controller: controller,
                      focusNode: focusNode,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Limit (5 - 500)',
                        hintText: '30',
                        errorText: errorText,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (value) => setSheetState(() {
                        errorText = _parseValidLimit(value) == null ? rangeError : null;
                      }),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: submit, child: const Text('Save')),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    controller.dispose();
    focusNode.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: settingsAppBar(context, 'General'),
      body: ContentWidthLimiter(
        child: ListenableBuilder(
          listenable: _searchSettingsService,
          builder: (context, _) => ListView(
            padding: EdgeInsets.only(bottom: getMiniPlayerScrollBottomPadding(context)),
            children: [
              SettingsSection(
                title: 'General',
                tiles: [
                  SettingsTile(
                    icon: Icons.search_rounded,
                    title: 'Search Mode',
                    subtitle: _searchSettingsService.mode.label,
                    onTap: _showSearchModeSheet,
                  ),
                  SettingsTile(
                    icon: Icons.history_rounded,
                    title: 'Recent Searches Limit',
                    subtitle: _searchSettingsService.recentSearchesLimitLabel,
                    onTap: _showRecentSearchesLimitSheet,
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
