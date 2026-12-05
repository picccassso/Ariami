import 'dart:async';
import 'dart:convert';

import 'package:ariami_core/ariami_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utils/image_decode.dart';

typedef DiscoverySetupConfig = ({
  bool enabled,
  bool needsPersonalKey,
  bool hasLocalKey,
  bool canManageWebhook,
  MusicDiscoveryApiKeySyncState apiKeyState,
  MusicDiscoveryPreferences preferences,
  Set<String> libraryTags,
  String? webhookUrl,
  (String lidarr, String text)? feedUrls,
  ValueChanged<Uri> onOpenUrl,
});

sealed class DiscoverySetupResult { const DiscoverySetupResult(); }
final class EnableDiscoveryResult extends DiscoverySetupResult {
  const EnableDiscoveryResult(this.apiKey, this.preferences, {this.webhookUrl});
  final String? apiKey, webhookUrl;
  final MusicDiscoveryPreferences preferences;
}
final class DisableDiscoveryResult extends DiscoverySetupResult { const DisableDiscoveryResult(); }
final class RemoveHouseholdKeyResult extends DiscoverySetupResult { const RemoveHouseholdKeyResult(); }
final class ClearLocalKeyResult extends DiscoverySetupResult { const ClearLocalKeyResult(); }

class DiscoveryBannerCard extends StatelessWidget {
  const DiscoveryBannerCard({
    super.key, required this.message, this.icon = Icons.error_outline_rounded,
    this.isError = false, this.actionLabel, this.onAction,
  });

  final String message;
  final IconData icon;
  final bool isError;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), scheme = theme.colorScheme;
    final fg = isError ? scheme.onErrorContainer : scheme.onSurfaceVariant;
    return Card(
      margin: EdgeInsets.only(bottom: isError ? 14 : 12),
      color: isError ? scheme.errorContainer : scheme.surfaceContainerHighest,
      child: Padding(
        padding: isError ? const EdgeInsets.fromLTRB(16, 12, 12, 12) : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Row(
              crossAxisAlignment: isError ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              spacing: isError ? 12 : 10,
              children: [
                Icon(icon, size: isError ? null : 18, color: fg),
                Expanded(child: Text(message, style: isError ? TextStyle(color: fg) : theme.textTheme.bodyMedium)),
              ],
            ),
            if (actionLabel != null && onAction != null)
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  onPressed: onAction,
                  style: OutlinedButton.styleFrom(foregroundColor: fg, side: BorderSide(color: fg.withValues(alpha: 0.4))),
                  child: Text(actionLabel!),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class DiscoveryStatusView extends StatelessWidget {
  const DiscoveryStatusView({
    super.key, required this.icon, required this.title, required this.subtitle,
    this.prominent = false, this.padding, this.extra, this.actions = const [],
  });

  final IconData icon;
  final String title, subtitle;
  final bool prominent;
  final EdgeInsets? padding;
  final Widget? extra;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = Column(
      mainAxisAlignment: prominent ? MainAxisAlignment.center : MainAxisAlignment.start,
      spacing: prominent ? 14 : 10,
      children: [
        Icon(icon, size: prominent ? 58 : 46, color: prominent ? theme.colorScheme.secondary : null),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: prominent ? 24 : null, fontWeight: prominent ? FontWeight.w800 : FontWeight.w700),
        ),
        Text(subtitle, textAlign: TextAlign.center, style: prominent ? theme.textTheme.bodyMedium : theme.textTheme.bodySmall),
        if (extra != null) extra!,
        if (actions.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: prominent ? 10 : 4),
            child: Wrap(spacing: prominent ? 12 : 8, runSpacing: prominent ? 10 : 8, alignment: WrapAlignment.center, children: actions),
          ),
      ],
    );
    return prominent
        ? Center(child: SingleChildScrollView(padding: padding ?? const EdgeInsets.all(28), child: body))
        : Padding(padding: padding ?? const EdgeInsets.symmetric(vertical: 48, horizontal: 16), child: body);
  }
}

class DiscoveryHeader extends StatelessWidget {
  const DiscoveryHeader({
    super.key, required this.snapshot, required this.preferences, required this.dismissedCount,
    required this.savedCount, required this.showSavedOnly, required this.onToggleSavedOnly,
    required this.onUpdatePreferences, required this.onOpenSetup, required this.onRestoreDismissed,
  });

  final MusicRecommendationSnapshot? snapshot;
  final MusicDiscoveryPreferences preferences;
  final int dismissedCount, savedCount;
  final bool showSavedOnly;
  final ValueChanged<bool> onToggleSavedOnly;
  final ValueChanged<MusicDiscoveryPreferences> onUpdatePreferences;
  final VoidCallback onOpenSetup, onRestoreDismissed;

  @override
  Widget build(BuildContext context) {
    final tags = preferences.preferredTags.toList()..sort();
    final updatedAt = snapshot?.generatedAt;
    final seeds = snapshot == null ? 0 : snapshot!.artistSeeds.length + snapshot!.trackSeeds.length;
    final subtitle = updatedAt == null
        ? 'New music based on what you actually play in Ariami.'
        : seeds == 0
            ? 'Updated ${_relativeTime(updatedAt)}. Music you already own has been removed.'
            : 'Using $seeds private taste seeds · updated ${_relativeTime(updatedAt)}. Music you already own has been removed.';

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          const Text('Recommended from your listening', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          Text(subtitle),
          Text(discoveryPreferenceSummary(preferences), style: Theme.of(context).textTheme.bodySmall),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final mix in MusicDiscoveryMix.values)
                  ChoiceChip(
                    label: Text(_mixChipLabel(mix)),
                    selected: !showSavedOnly && preferences.mix == mix,
                    onSelected: (selected) {
                      if (!selected) return;
                      if (showSavedOnly) onToggleSavedOnly(false);
                      if (preferences.mix != mix) onUpdatePreferences(preferences.copyWith(mix: mix));
                    },
                  ),
                if (savedCount > 0 || showSavedOnly)
                  FilterChip(
                    avatar: const Icon(Icons.bookmark_rounded, size: 16),
                    label: Text('Saved ($savedCount)'),
                    selected: showSavedOnly,
                    onSelected: onToggleSavedOnly,
                  ),
                if (preferences.instrumentalOnly)
                  InputChip(
                    label: const Text('Instrumental'),
                    onDeleted: () => onUpdatePreferences(preferences.copyWith(instrumentalOnly: false)),
                  ),
                for (final tag in tags)
                  InputChip(
                    label: Text(musicDiscoveryTagLabel(tag)),
                    onDeleted: () => onUpdatePreferences(
                      preferences.copyWith(preferredTags: {...preferences.preferredTags}..remove(tag)),
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Tag'),
                  tooltip: 'Add or edit exploration tags',
                  onPressed: onOpenSetup,
                ),
                if (dismissedCount > 0)
                  TextButton(onPressed: onRestoreDismissed, child: Text('Restore $dismissedCount hidden')),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _relativeTime(DateTime value) {
    final diff = DateTime.now().toUtc().difference(value.toUtc());
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }
}

class DiscoveryRecommendationGroup extends StatelessWidget {
  const DiscoveryRecommendationGroup({
    super.key, required this.title, required this.items, required this.matchedArtistFor,
    required this.isWishlisted, required this.onToggleWishlist, required this.onOpenArtist,
    this.onDismiss, required this.onFind,
  });

  final String title;
  final List<MusicRecommendation> items;
  final String? Function(MusicRecommendation) matchedArtistFor;
  final bool Function(MusicRecommendation) isWishlisted;
  final ValueChanged<MusicRecommendation> onToggleWishlist, onFind;
  final ValueChanged<MusicRecommendation>? onDismiss;
  final ValueChanged<String> onOpenArtist;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ),
            for (final item in items) _buildCard(context, item),
          ],
        ),
      );

  Widget _buildCard(BuildContext context, MusicRecommendation item) {
    final matched = matchedArtistFor(item);
    final openInLibrary = item.kind == MusicRecommendationKind.artist && matched != null;
    final saved = isWishlisted(item);

    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            onTap: () => openInLibrary ? onOpenArtist(matched) : onFind(item),
            leading: CircleAvatar(
              child: item.imageUrl == null
                  ? _kindIcon(item.kind)
                  : ClipOval(
                      child: Image(
                        image: resizedForDisplay(context, NetworkImage(item.imageUrl.toString()), 40),
                        width: 40, height: 40, fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _kindIcon(item.kind),
                      ),
                    ),
            ),
            title: Text(item.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [if (item.displaySubtitle != null) item.displaySubtitle!, item.discoveryReason].join('\n'),
              maxLines: 3, overflow: TextOverflow.ellipsis,
            ),
            isThreeLine: true,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _iconBtn(saved ? 'Remove from wishlist' : 'Save to wishlist',
                    saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, () => onToggleWishlist(item)),
                if (onDismiss != null) _iconBtn('Not interested', Icons.close_rounded, () => onDismiss!(item)),
                _iconBtn('Find on…', Icons.open_in_new_rounded, () => onFind(item)),
              ],
            ),
          ),
          if (matched != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(72, 0, 16, 10),
              child: ActionChip(
                avatar: const Icon(Icons.library_music_rounded, size: 15),
                label: const Text('In library'),
                tooltip: 'Open $matched in Ariami',
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onPressed: () => onOpenArtist(matched),
              ),
            ),
        ],
      ),
    );
  }

  static Widget _iconBtn(String tooltip, IconData icon, VoidCallback onTap) =>
      IconButton(tooltip: tooltip, visualDensity: VisualDensity.compact, onPressed: onTap, icon: Icon(icon, size: 20));

  static Widget _kindIcon(MusicRecommendationKind kind) => Icon(switch (kind) {
        MusicRecommendationKind.track => Icons.music_note_rounded,
        MusicRecommendationKind.artist => Icons.person_search_rounded,
        MusicRecommendationKind.album => Icons.album_rounded,
      });
}

class DiscoverySetupDialog extends StatefulWidget {
  const DiscoverySetupDialog({super.key, required this.config});
  final DiscoverySetupConfig config;

  @override
  State<DiscoverySetupDialog> createState() => _DiscoverySetupDialogState();
}

class _DiscoverySetupDialogState extends State<DiscoverySetupDialog> {
  DiscoverySetupConfig get _cfg => widget.config;
  late final _keyCtrl = TextEditingController(text: _cfg.apiKeyState.effectiveKey ?? '');
  late final _webhookCtrl = TextEditingController(text: _cfg.webhookUrl ?? '');
  late MusicDiscoveryMix _mix = _cfg.preferences.mix;
  late int _limit = _cfg.preferences.resultLimit, _depth = _cfg.preferences.seedDepth;
  late StatsRange _range = MusicDiscoveryPreferences.tasteRangeChoices.contains(_cfg.preferences.tasteRange)
      ? _cfg.preferences.tasteRange
      : StatsRange.all;
  late final Set<String> _selectedTags = {..._cfg.preferences.preferredTags};
  late bool _instrumentalOnly = _cfg.preferences.instrumentalOnly;
  bool _obscure = true, _keyTouched = false;
  String? _copiedNotice;

  @override
  void dispose() {
    _keyCtrl.dispose();
    _webhookCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trimmedKey = _keyCtrl.text.trim();
    final keyTooLong = _cfg.needsPersonalKey && utf8.encode(trimmedKey).length > MusicDiscoveryApiKeyConfig.maxApiKeyBytes;
    final keyMissing = _cfg.needsPersonalKey && trimmedKey.isEmpty;
    final keyError = keyTooLong
        ? 'API key must be at most ${MusicDiscoveryApiKeyConfig.maxApiKeyBytes} bytes.'
        : (keyMissing && _keyTouched ? 'Enter a Last.fm API key.' : null);

    final trimmedWebhook = _webhookCtrl.text.trim();
    final webhookInvalid = _cfg.canManageWebhook &&
        trimmedWebhook.isNotEmpty &&
        HouseholdMusicDiscoveryStore.normalizeWebhookUrl(trimmedWebhook) == null;
    final canSubmit = (!_cfg.needsPersonalKey || (!keyMissing && !keyTooLong)) && !webhookInvalid;

    return AlertDialog(
      title: const Text('Private music discovery'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            const Text(
              'Ariami sends only your selected exploration tags and a handful of favourite artist and track '
              'names to Last.fm. Listening history, playlists, account details, and your full library stay private.',
            ),
            ..._buildApiKeySection(theme, keyError),
            ..._buildPreferencesSection(theme),
            ..._buildWishlistSection(theme, webhookInvalid),
            _caption(theme, 'No Last.fm account is connected and Ariami never scrobbles. Last.fm and MusicBrainz terms still apply.'),
          ],
        ),
      ),
      actions: [
        if (_cfg.enabled) TextButton(onPressed: () => Navigator.pop(context, const DisableDiscoveryResult()), child: const Text('Disable')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: canSubmit
              ? () => Navigator.pop(
                    context,
                    EnableDiscoveryResult(
                      _cfg.needsPersonalKey ? trimmedKey : null,
                      MusicDiscoveryPreferences(
                        mix: _mix, resultLimit: _limit, tasteRange: _range,
                        seedDepth: _depth, preferredTags: _selectedTags, instrumentalOnly: _instrumentalOnly,
                      ),
                      webhookUrl: _cfg.canManageWebhook ? trimmedWebhook : null,
                    ),
                  )
              : null,
          child: Text(_cfg.enabled ? 'Save' : 'Enable'),
        ),
      ],
    );
  }

  List<Widget> _buildApiKeySection(ThemeData theme, String? keyError) {
    if (!_cfg.needsPersonalKey) {
      return const [Text('This build includes an Ariami Last.fm API key. Enabling discovery is still your choice.')];
    }
    final ks = _cfg.apiKeyState;
    final canRemoveShared = ks.canManageHousehold && ks.isHouseholdManaged;
    return [
      TextField(
        controller: _keyCtrl,
        obscureText: _obscure,
        readOnly: ks.isHouseholdManaged && !ks.canManageHousehold,
        onChanged: (_) => setState(() => _keyTouched = true),
        decoration: InputDecoration(
          labelText: 'Last.fm API key',
          errorText: keyError,
          helperText: switch ((ks.isHouseholdManaged, ks.canManageHousehold)) {
            (true, true) => 'Shared by your Ariami server with signed-in devices.',
            (true, false) => 'Synced from this Ariami server by its owner.',
            (false, true) => 'Saving shares this key with your signed-in Ariami devices.',
            (false, false) => 'Stored locally unless the server owner shares a key.',
          },
          suffixIcon: IconButton(
            tooltip: _obscure ? 'Show API key' : 'Hide API key',
            onPressed: () => setState(() => _obscure = !_obscure),
            icon: Icon(_obscure ? Icons.visibility_rounded : Icons.visibility_off_rounded),
          ),
        ),
      ),
      TextButton.icon(
        onPressed: () => _cfg.onOpenUrl(Uri.parse('https://www.last.fm/api/account/create')),
        icon: const Icon(Icons.open_in_new_rounded, size: 16),
        label: const Text('Get a personal API key'),
      ),
      _caption(theme, 'A Last.fm developer account is only needed to obtain the key; Ariami never signs into it.'),
      if (canRemoveShared || _cfg.hasLocalKey)
        Wrap(spacing: 8, children: [
          if (canRemoveShared) _popAction(Icons.link_off_rounded, 'Remove shared key', const RemoveHouseholdKeyResult()),
          if (_cfg.hasLocalKey) _popAction(Icons.delete_outline_rounded, 'Clear local key', const ClearLocalKeyResult()),
        ]),
    ];
  }

  List<Widget> _buildPreferencesSection(ThemeData theme) => [
        ..._section('Recommendations'),
        _dropdown('Show', _mix, MusicDiscoveryMix.values, _mixLabel, (v) => setState(() {
          _mix = v;
          if (v != MusicDiscoveryMix.tracks) _instrumentalOnly = false;
        }), key: ValueKey(_mix)),
        _dropdown('Amount', _limit, const [12, 24, 36], _limitLabel, (v) => setState(() => _limit = v)),
        const Padding(padding: EdgeInsets.only(top: 4), child: Text('Refine suggestions', style: TextStyle(fontWeight: FontWeight.w700))),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Instrumental only'),
          subtitle: const Text("Explores Last.fm's instrumental pool and keeps only tracks with explicit instrumental evidence."),
          value: _instrumentalOnly,
          onChanged: (v) => setState(() {
            _instrumentalOnly = v;
            if (v) _mix = MusicDiscoveryMix.tracks;
          }),
        ),
        Text('Explore tags', style: theme.textTheme.labelLarge),
        _MusicTagPicker(selectedTags: _selectedTags, libraryTags: _cfg.libraryTags),
        _caption(
          theme,
          'Tags choose the Last.fm music Ariami explores. Multiple tags broaden the results; Instrumental remains '
          'an extra requirement. Library genres gently rank matching results and appear here as suggestions; they never limit you.',
        ),
        _dropdown('Taste from', _range, MusicDiscoveryPreferences.tasteRangeChoices, MusicDiscoveryPreferences.tasteRangeLabel, (v) => setState(() => _range = v)),
        _dropdown('Taste depth', _depth, MusicDiscoveryPreferences.seedDepthChoices, _depthLabel, (v) => setState(() => _depth = v)),
        _caption(theme, 'Deeper reaches further down your favourites, so results get broader and refreshing takes longer.'),
      ];

  List<Widget> _buildWishlistSection(ThemeData theme, bool webhookInvalid) => [
        ..._section('Wishlist automation'),
        if (_cfg.feedUrls case (final lidarrUrl, final textUrl)) ...[
          _caption(theme, 'Copy a server feed URL for Lidarr Custom Lists or MusicGrabber.'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _copyBtn('Copy Lidarr URL', lidarrUrl, 'Lidarr JSON URL copied.'),
            _copyBtn('Copy Text URL', textUrl, 'Text list URL copied.'),
          ]),
          if (_copiedNotice != null) _caption(theme, _copiedNotice!, color: theme.colorScheme.secondary),
        ] else
          _caption(theme, 'Connect to your Ariami server to copy wishlist feed URLs.'),
        if (_cfg.canManageWebhook)
          TextField(
            controller: _webhookCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Webhook URL (optional)',
              hintText: 'https://example.com/webhook',
              errorText: webhookInvalid ? 'Enter a valid http:// or https:// URL.' : null,
              helperText: 'Receives a JSON POST whenever you bookmark an item.',
            ),
          ),
      ];

  static Widget _caption(ThemeData theme, String text, {Color? color}) =>
      Text(text, style: theme.textTheme.bodySmall?.copyWith(color: color));

  static List<Widget> _section(String title) => [
        const Divider(),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      ];

  Widget _popAction(IconData icon, String label, DiscoverySetupResult result) =>
      TextButton.icon(onPressed: () => Navigator.pop(context, result), icon: Icon(icon, size: 16), label: Text(label));

  Widget _copyBtn(String label, String url, String notice) => OutlinedButton.icon(
        onPressed: () {
          unawaited(Clipboard.setData(ClipboardData(text: url)));
          setState(() => _copiedNotice = notice);
        },
        icon: const Icon(Icons.copy_rounded, size: 15),
        label: Text(label),
      );

  static Widget _dropdown<T>(
    String label, T value, Iterable<T> items, String Function(T) labelOf, ValueChanged<T> onChanged, {Key? key}
  ) =>
      DropdownButtonFormField<T>(
        key: key,
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: [for (final v in items) DropdownMenuItem(value: v, child: Text(labelOf(v)))],
        onChanged: (next) { if (next != null) onChanged(next); },
      );
}

class _MusicTagPicker extends StatefulWidget {
  const _MusicTagPicker({required this.selectedTags, required this.libraryTags});
  final Set<String> selectedTags, libraryTags;

  @override
  State<_MusicTagPicker> createState() => _MusicTagPickerState();
}

class _MusicTagPickerState extends State<_MusicTagPicker> {
  final _ctrl = TextEditingController();
  String _query = '';

  void _add(String value) {
    final tag = normalizeMusicDiscoveryTag(value);
    if (tag.isEmpty) return;
    setState(() { widget.selectedTags.add(tag); _ctrl.clear(); _query = ''; });
  }

  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final suggestions = ({...widget.libraryTags, ...MusicDiscoveryPreferences.commonTags}
            .where((t) => !widget.selectedTags.contains(t) && (_query.isEmpty || t.contains(_query)))
            .toList()..sort())
        .take(18);
    final selected = widget.selectedTags.toList()..sort();
    final entered = normalizeMusicDiscoveryTag(_ctrl.text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        TextField(
          controller: _ctrl,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            labelText: 'Search or add any Last.fm tag',
            hintText: 'For example: fusion',
            suffixIcon: IconButton(
              tooltip: 'Add tag',
              onPressed: entered.isEmpty ? null : () => _add(entered),
              icon: const Icon(Icons.add_rounded),
            ),
          ),
          onChanged: (v) => setState(() => _query = normalizeMusicDiscoveryTag(v)),
          onSubmitted: _add,
        ),
        if (selected.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final tag in selected)
              InputChip(label: Text(musicDiscoveryTagLabel(tag)), onDeleted: () => setState(() => widget.selectedTags.remove(tag))),
          ]),
        if (suggestions.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final tag in suggestions)
              ActionChip(
                avatar: widget.libraryTags.contains(tag) ? const Icon(Icons.library_music_rounded, size: 16) : null,
                label: Text(musicDiscoveryTagLabel(tag)),
                tooltip: widget.libraryTags.contains(tag) ? 'Found in your library metadata' : 'Common Last.fm tag',
                onPressed: () => _add(tag),
              ),
          ])
        else if (_query.isNotEmpty && !widget.selectedTags.contains(_query))
          Text('Tap + or press Done to add "$_query"', style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

String _mixChipLabel(MusicDiscoveryMix mix) => const {
      MusicDiscoveryMix.balanced: 'Balanced', MusicDiscoveryMix.tracks: 'Tracks',
      MusicDiscoveryMix.artists: 'Artists', MusicDiscoveryMix.albums: 'Albums',
    }[mix]!;

String _mixLabel(MusicDiscoveryMix mix) => const {
      MusicDiscoveryMix.balanced: 'Balanced · tracks and artists', MusicDiscoveryMix.tracks: 'Tracks only',
      MusicDiscoveryMix.artists: 'Artists only', MusicDiscoveryMix.albums: 'Albums only',
    }[mix]!;

String _limitLabel(int limit) =>
    limit == 12 ? 'Compact · up to 12' : (limit == 24 ? 'Standard · up to 24' : 'More · up to $limit');

String _depthLabel(int depth) =>
    depth == 3 ? 'Focused · top 3 artists and tracks' : (depth == 6 ? 'Wider · top 6 artists and tracks' : 'Deepest · top $depth artists and tracks');

String discoveryPreferenceSummary(MusicDiscoveryPreferences prefs) {
  final tags = prefs.preferredTags.toList()..sort();
  final refinement = [
    if (prefs.instrumentalOnly) 'Instrumental',
    if (tags.isNotEmpty)
      tags.length <= 2
          ? tags.map(musicDiscoveryTagLabel).join(', ')
          : '${tags.take(2).map(musicDiscoveryTagLabel).join(', ')} +${tags.length - 2}',
  ];
  return '${_mixChipLabel(prefs.mix)}${refinement.isEmpty ? '' : ' · ${refinement.join(' · ')}'} · '
      '${prefs.resultLimit} max · ${MusicDiscoveryPreferences.tasteRangeLabel(prefs.tasteRange)} · depth ${prefs.seedDepth}';
}
