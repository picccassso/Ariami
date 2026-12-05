import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../services/license/tv_license_service.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import 'settings_ui_helpers.dart';

class TvLicenseScreen extends StatefulWidget {
  const TvLicenseScreen({super.key, TvLicenseService? service}) : _service = service;

  final TvLicenseService? _service;

  @override
  State<TvLicenseScreen> createState() => _TvLicenseScreenState();
}

class _TvLicenseScreenState extends State<TvLicenseScreen> {
  late final TvLicenseService _service = widget._service ?? TvLicenseService();
  final _keyController = TextEditingController();

  bool _busy = false;
  bool _activated = false;
  String? _error;

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _activate() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
      _activated = false;
    });
    final error = await _service.activateKey(_keyController.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      _activated = error == null;
      if (error == null) _keyController.clear();
    });
  }

  Widget _banner({
    required Color background,
    required Color textColor,
    required String text,
    IconData? icon,
    Color? iconColor,
    double iconSize = 18,
    double padding = 14,
  }) =>
      Container(
        padding: EdgeInsets.all(padding),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(AppTheme.tileRadius),
        ),
        child: icon == null
            ? Text(text, style: TextStyle(fontSize: 13, height: 1.4, color: textColor))
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: iconSize, color: iconColor),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(fontSize: 13, height: 1.45, color: textColor),
                    ),
                  ),
                ],
              ),
      );

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: settingsAppBar(context, 'Activate Ariami TV'),
      body: ContentWidthLimiter(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _banner(
              background: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
              textColor: colorScheme.onSurfaceVariant,
              icon: LucideIcons.tv,
              iconColor: colorScheme.primary,
              iconSize: 20,
              padding: 16,
              text: 'Paste the TV license key from your purchase email. '
                  'It\'s activated once and stored on your server; every '
                  'TV in the household unlocks automatically the next '
                  'time it connects — nothing to type on the TV.',
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _keyController,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: 'TV license key',
                hintText: 'XXXXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXXX',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                ),
              ),
              onChanged: (_) {
                if (_error != null || _activated) {
                  setState(() {
                    _error = null;
                    _activated = false;
                  });
                }
              },
              onSubmitted: (_) => _busy ? null : _activate(),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy ? null : _activate,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(LucideIcons.keyRound, size: 18),
              label: Text(_busy ? 'Activating…' : 'Activate TV license'),
            ),
            if (!_service.hasServerConnection) ...[
              const SizedBox(height: 12),
              Text(
                'You\'re not connected to your Ariami server right now — '
                'connect first so the license can be stored there.',
                style: TextStyle(fontSize: 12, height: 1.4, color: colorScheme.onSurfaceVariant),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              _banner(
                background: colorScheme.errorContainer.withValues(alpha: 0.5),
                textColor: colorScheme.onErrorContainer,
                text: _error!,
              ),
            ],
            if (_activated) ...[
              const SizedBox(height: 16),
              _banner(
                background: colorScheme.primaryContainer.withValues(alpha: 0.5),
                textColor: colorScheme.onPrimaryContainer,
                icon: LucideIcons.circleCheck,
                iconColor: colorScheme.primary,
                text: 'TV license activated and stored on your server. '
                    'Your TV will unlock the next time it connects.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}
