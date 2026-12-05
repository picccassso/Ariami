import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/audio/equalizer_service.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/confirm_dialog.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import '../../widgets/common/queue_action_confirmation.dart';
import '../../widgets/settings/settings_header.dart';
import 'settings_ui_helpers.dart';

class EqualizerScreen extends StatefulWidget {
  const EqualizerScreen({super.key});

  @override
  State<EqualizerScreen> createState() => _EqualizerScreenState();
}

class _EqualizerScreenState extends State<EqualizerScreen> {
  final _eq = EqualizerService();
  final Map<int, int> _lastHapticStep = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _eq.initialize().then((_) {
      if (mounted) setState(() => _isLoading = false);
    });
  }

  Widget _panel({required Widget child}) => Material(
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.tileRadius),
          side: BorderSide(color: context.colors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );

  Widget _buildPresetsCard(ColorScheme colorScheme) {
    final userPresets = _eq.userPresetNames;
    final names = [
      ..._eq.builtInPresetNames,
      ...userPresets,
      if (_eq.selectedPresetName == EqualizerService.customPresetName)
        EqualizerService.customPresetName,
    ];
    return _panel(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final name in names)
              _presetChip(
                colorScheme,
                name,
                isUser: userPresets.contains(name),
                isSelected: _eq.selectedPresetName == name,
              ),
          ],
        ),
      ),
    );
  }

  Widget _presetChip(
    ColorScheme colorScheme,
    String name, {
    required bool isUser,
    required bool isSelected,
  }) {
    final fg = isSelected ? colorScheme.onPrimary : colorScheme.onSurface;
    return GestureDetector(
      onLongPress: isUser ? () => _confirmDeletePreset(name) : null,
      child: ChoiceChip(
        label: Text(name),
        selected: isSelected,
        showCheckmark: false,
        avatar: isUser ? Icon(Icons.person_rounded, size: 14, color: fg) : null,
        backgroundColor: Colors.transparent,
        selectedColor: colorScheme.primary,
        side: BorderSide(
          color: isSelected
              ? colorScheme.primary
              : colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.tileRadius)),
        labelStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: fg),
        onSelected: (_) {
          HapticFeedback.selectionClick();
          _eq.applyPreset(name);
        },
      ),
    );
  }

  Widget _buildBandsCard(EqParameters params, ColorScheme colorScheme) {
    final enabled = _eq.isEnabled;
    final raw = _eq.currentBandGains;
    final gains = [for (var i = 0; i < params.bandCount; i++) i < raw.length ? raw[i] : 0.0];

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: enabled ? 1 : 0.45,
      child: _panel(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
          child: Column(
            children: [
              SizedBox(
                height: 96,
                width: double.infinity,
                child: CustomPaint(
                  painter: _FrequencyResponsePainter(
                    frequencies: params.bandFrequencies,
                    gains: gains,
                    minDecibels: params.minDecibels,
                    maxDecibels: params.maxDecibels,
                    curveColor: colorScheme.primary,
                    gridColor: colorScheme.onSurface.withValues(alpha: 0.18),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              IgnorePointer(
                ignoring: !enabled,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    activeTrackColor: colorScheme.primary,
                    inactiveTrackColor: colorScheme.onSurface.withValues(alpha: 0.12),
                    thumbColor: colorScheme.primary,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < params.bandCount; i++)
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _bandLabel(
                                gains[i] > 0.05
                                    ? '+${gains[i].toStringAsFixed(1)}'
                                    : gains[i].toStringAsFixed(1),
                                FontWeight.w800,
                                gains[i].abs() < 0.05
                                    ? colorScheme.onSurfaceVariant
                                    : colorScheme.primary,
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                height: 150,
                                width: 36,
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: Slider(
                                    min: params.minDecibels,
                                    max: params.maxDecibels,
                                    value: gains[i].clamp(params.minDecibels, params.maxDecibels),
                                    onChanged: enabled
                                        ? (value) {
                                            final step = value.round();
                                            if (_lastHapticStep[i] != step) {
                                              _lastHapticStep[i] = step;
                                              HapticFeedback.selectionClick();
                                            }
                                            _eq.setBandGain(i, value);
                                          }
                                        : null,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              _bandLabel(
                                _formatFreq(params.bandFrequencies[i]),
                                FontWeight.w700,
                                colorScheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bandLabel(String text, FontWeight weight, Color color) => SizedBox(
        height: 18,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text, style: TextStyle(fontSize: 11, fontWeight: weight, color: color)),
        ),
      );

  String _formatFreq(double hz) {
    if (hz < 1000) return '${hz.round()}Hz';
    final khz = hz / 1000;
    return khz == khz.roundToDouble() ? '${khz.round()}kHz' : '${khz.toStringAsFixed(1)}kHz';
  }

  Future<void> _confirmDeletePreset(String name) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete preset',
      message: 'Delete "$name"? This action cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (confirmed == true) await _eq.deleteUserPreset(name);
  }

  Future<void> _showSavePresetDialog() async {
    final controller = TextEditingController();
    String? errorText;
    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) {
          Future<void> save() async {
            final name = controller.text.trim();
            if (name.isEmpty) {
              setDialogState(() => errorText = 'Enter a preset name');
              return;
            }
            if (_eq.isReservedPresetName(name)) {
              setDialogState(() => errorText = 'That name is reserved');
              return;
            }
            final nav = Navigator.of(context);
            await _eq.saveCurrentAsPreset(name);
            if (mounted) nav.pop();
          }

          return AlertDialog(
            title: const Text('Save preset'),
            content: TextField(
              controller: controller,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: 'Preset name', errorText: errorText),
              onChanged: (_) {
                if (errorText != null) setDialogState(() => errorText = null);
              },
              onSubmitted: (_) => save(),
            ),
            actions: [
              TextButton(onPressed: Navigator.of(context).pop, child: const Text('Cancel')),
              TextButton(onPressed: save, child: const Text('Save')),
            ],
          );
        },
      ),
    );
    controller.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: settingsAppBar(context, 'Equalizer'),
      body: ContentWidthLimiter(
        child: ListenableBuilder(
          listenable: _eq,
          builder: (context, _) {
            if (_isLoading) {
              return Center(child: CircularProgressIndicator(color: colorScheme.primary));
            }
            if (!_eq.isSupported) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.equalizer_rounded, size: 56, color: colorScheme.onSurfaceVariant),
                      const SizedBox(height: 16),
                      Text(
                        'Equalizer is not available on this device',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: colorScheme.onSurface),
                      ),
                    ],
                  ),
                ),
              );
            }

            final params = _eq.parameters;
            return ListView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, getMiniPlayerScrollBottomPadding(context) + 20),
              children: [
                _panel(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppTheme.tileRadius),
                    onTap: () => _eq.setEnabled(!_eq.isEnabled),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Row(
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(8),
                            child: Icon(Icons.tune_rounded, color: colorScheme.onSurface, size: 24),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              'Enable Equalizer',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: colorScheme.onSurface),
                            ),
                          ),
                          settingsSwitch(colorScheme, value: _eq.isEnabled, onChanged: _eq.setEnabled),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const SettingsHeader('Presets'),
                _buildPresetsCard(colorScheme),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 24, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('Bands', style: AppTheme.heading(20, color: colorScheme.onSurface)),
                      ),
                      if (params != null)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Reset to flat',
                          icon: Icon(Icons.refresh_rounded, size: 20, color: colorScheme.onSurfaceVariant),
                          onPressed: () {
                            HapticFeedback.mediumImpact();
                            final prev = _eq.selectedPresetName;
                            _eq.resetToFlat();
                            showUndoToast(
                              context,
                              'Equalizer reset to flat',
                              onUndo: () => unawaited(_eq.applyPreset(prev)),
                            );
                          },
                        ),
                    ],
                  ),
                ),
                if (params == null)
                  _panel(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Row(
                        children: [
                          Icon(Icons.play_circle_outline_rounded, size: 28, color: colorScheme.onSurfaceVariant),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Text(
                              'Band sliders become available once playback starts. '
                              'Play a song and they will appear here.',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  _buildBandsCard(params, colorScheme),
                if (params != null &&
                    _eq.selectedPresetName == EqualizerService.customPresetName) ...[
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _showSavePresetDialog,
                    icon: const Icon(Icons.save_rounded, size: 18),
                    label: const Text('Save as preset'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: colorScheme.onSurface,
                      side: BorderSide(color: colorScheme.onSurface.withValues(alpha: 0.25)),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.tileRadius)),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FrequencyResponsePainter extends CustomPainter {
  const _FrequencyResponsePainter({
    required this.frequencies,
    required this.gains,
    required this.minDecibels,
    required this.maxDecibels,
    required this.curveColor,
    required this.gridColor,
  });

  final List<double> frequencies;
  final List<double> gains;
  final double minDecibels;
  final double maxDecibels;
  final Color curveColor;
  final Color gridColor;

  static const _samples = 64;

  double _gainAt(double logHz) {
    if (logHz <= math.log(frequencies.first)) return gains.first;
    if (logHz >= math.log(frequencies.last)) return gains.last;
    for (var i = 0; i < frequencies.length - 1; i++) {
      final lo = math.log(frequencies[i]);
      final hi = math.log(frequencies[i + 1]);
      if (logHz < lo || logHz > hi) continue;
      return lo == hi ? gains[i] : gains[i] + (gains[i + 1] - gains[i]) * (logHz - lo) / (hi - lo);
    }
    return gains.last;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (frequencies.length < 2 || gains.length != frequencies.length) return;
    final logMin = math.log(frequencies.first) - math.ln2 / 2;
    final logMax = math.log(frequencies.last) + math.ln2 / 2;
    double xOf(double logHz) => (logHz - logMin) / (logMax - logMin) * size.width;
    double yOf(double gain) => (gain - maxDecibels) / (minDecibels - maxDecibels) * size.height;

    final zeroY = yOf(0);
    final gridPaint = Paint()..color = gridColor..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, zeroY), Offset(math.min(x + 4, size.width), zeroY), gridPaint);
    }

    final curve = Path();
    for (var i = 0; i <= _samples; i++) {
      final logHz = logMin + (logMax - logMin) * i / _samples;
      final pt = Offset(xOf(logHz), yOf(_gainAt(logHz)));
      i == 0 ? curve.moveTo(pt.dx, pt.dy) : curve.lineTo(pt.dx, pt.dy);
    }

    final fill = Path.from(curve)..lineTo(size.width, zeroY)..lineTo(0, zeroY)..close();
    canvas.drawPath(fill, Paint()..color = curveColor.withValues(alpha: 0.14));
    canvas.drawPath(
      curve,
      Paint()
        ..color = curveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final dot = Paint()..color = curveColor;
    for (var i = 0; i < frequencies.length; i++) {
      canvas.drawCircle(Offset(xOf(math.log(frequencies[i])), yOf(gains[i])), 3.5, dot);
    }
  }

  @override
  bool shouldRepaint(_FrequencyResponsePainter old) =>
      !listEquals(old.gains, gains) ||
      !listEquals(old.frequencies, frequencies) ||
      old.curveColor != curveColor ||
      old.gridColor != gridColor;
}
