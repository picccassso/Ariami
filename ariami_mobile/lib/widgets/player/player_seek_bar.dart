import 'package:ariami_core/utils/format.dart';
import 'package:flutter/material.dart';

import '../../utils/constants.dart';

class PlayerSeekBar extends StatefulWidget {
  final Duration position, duration;
  final ValueChanged<Duration> onSeek;
  final bool compact;

  const PlayerSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.compact = false,
  });

  @override
  State<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends State<PlayerSeekBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final compact = widget.compact;
    final max = widget.duration.inMilliseconds.toDouble();
    final raw = _dragValue ?? widget.position.inMilliseconds.toDouble();
    final clamped = max > 0 ? raw.clamp(0.0, max) : 0.0;
    final labelStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
          fontSize: compact ? 10.5 : null,
          color: compact ? context.colors.textSecondary : scheme.onSurfaceVariant,
          fontFeatures: AppTheme.tabular,
        );
    final enabled = !compact || max > 0;
    final shownPos = compact
        ? Duration(milliseconds: clamped.round())
        : (_dragValue != null ? Duration(milliseconds: _dragValue!.round()) : widget.position);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3.0,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: compact ? 5.5 : 6.0),
            overlayShape: RoundSliderOverlayShape(overlayRadius: compact ? 12.0 : 16.0),
            activeTrackColor: scheme.primary,
            inactiveTrackColor: compact
                ? context.colors.textSecondary.withValues(alpha: 0.25)
                : scheme.onSurface.withValues(alpha: 0.2),
            thumbColor: scheme.primary,
            overlayColor: scheme.primary.withValues(alpha: compact ? 0.18 : 0.2),
          ),
          child: Slider(
            min: 0.0,
            max: max > 0 ? max : 1.0,
            value: compact ? clamped : raw.clamp(0.0, max > 0 ? max : 1.0),
            onChanged: enabled ? (v) => setState(() => _dragValue = v) : null,
            onChangeEnd: enabled
                ? (v) {
                    widget.onSeek(Duration(milliseconds: v.round()));
                    setState(() => _dragValue = null);
                  }
                : null,
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: compact ? 6.0 : 24.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(formatDurationMinSec(shownPos), style: labelStyle),
              Text(formatDurationMinSec(widget.duration), style: labelStyle),
            ],
          ),
        ),
      ],
    );
  }
}
