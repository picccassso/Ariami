import 'dart:async';
import 'dart:math' as math;

import 'package:ariami_core/models/wrapped_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../models/song.dart';
import '../../../../utils/artwork_url.dart';
import '../../../../widgets/common/cached_artwork.dart';
import 'wrapped_charts.dart';
import 'wrapped_palettes.dart';

Widget wrappedAppIcon({double size = 16, double radius = 4}) => ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.asset('assets/Ariami_icon.png', width: size, height: size),
    );

Widget wrappedTrackArtwork(WrappedTrackRef track, {double size = 42, double radius = 4}) {
  final hasAlbum = track.albumId != null && track.albumId!.isNotEmpty;
  final art = resolveSongArtwork(songId: track.songId, albumId: track.albumId);
  final songFallback = hasAlbum && track.songId.isNotEmpty
      ? () {
          final fallbackArt = resolveSongArtwork(songId: track.songId);
          return CachedArtwork(
            albumId: fallbackArt.cacheId,
            artworkUrl: fallbackArt.url,
            width: size,
            height: size,
            borderRadius: BorderRadius.circular(radius),
            sizeHint: ArtworkSizeHint.thumbnail,
            fallbackIcon: Icons.music_note_rounded,
            fallbackIconSize: size * 0.5,
          );
        }()
      : null;
  return CachedArtwork(
    albumId: art.cacheId,
    artworkUrl: art.url,
    width: size,
    height: size,
    borderRadius: BorderRadius.circular(radius),
    sizeHint: ArtworkSizeHint.thumbnail,
    fallback: songFallback,
    fallbackIcon: Icons.music_note_rounded,
    fallbackIconSize: size * 0.5,
  );
}

List<Color> wrappedAuraColors(WrappedReport report, WrappedPalette palette) {
  final families = report.genreDna?.families;
  if (families != null && families.isNotEmpty) {
    return [for (final f in families.take(3)) WrappedPalettes.genreColor(f.name)];
  }
  return [palette.accent, palette.secondary, palette.bgEnd];
}

Song wrappedTrackToSong(WrappedTrackRef ref) => Song(
      id: ref.songId,
      title: ref.title,
      artist: ref.artist,
      album: ref.album,
      albumId: ref.albumId,
      genre: ref.genre,
      year: ref.year,
      duration: Duration.zero,
      filePath: '',
      fileSize: 0,
      modifiedTime: DateTime.now(),
    );

void drawRadialOrb(Canvas canvas, Offset center, double radius, Color color, double alpha) {
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..shader = RadialGradient(colors: [color.withValues(alpha: alpha), Colors.transparent])
          .createShader(Rect.fromCircle(center: center, radius: radius)),
  );
}

void syncReducedMotion(BuildContext context, AnimationController controller) {
  if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
    controller.stop();
  } else if (!controller.isAnimating) {
    unawaited(controller.repeat());
  }
}

Widget wrappedEllipsis(String text, TextStyle style, {int maxLines = 1, TextAlign? align}) =>
    Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis, textAlign: align, style: style);

Widget wrappedCol(List<Widget> children, {MainAxisSize size = MainAxisSize.max}) =>
    Column(mainAxisSize: size, crossAxisAlignment: CrossAxisAlignment.start, children: children);

Widget wrappedSlide(Widget child, {double vPad = 8}) =>
    Center(child: SingleChildScrollView(padding: EdgeInsets.symmetric(vertical: vPad), child: child));

Widget wrappedDot(Color color, {double size = 8}) =>
    Container(width: size, height: size, decoration: BoxDecoration(color: color, shape: BoxShape.circle));

Widget wrappedProgressBar(double value, {required Color fill, required Color track, double height = 3}) =>
    ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: LinearProgressIndicator(
        minHeight: height,
        value: value,
        backgroundColor: track,
        valueColor: AlwaysStoppedAnimation(fill),
      ),
    );

Widget wrappedBox({
  Key? key,
  required Color color,
  required Widget child,
  EdgeInsets padding = const EdgeInsets.all(12),
  double radius = 10,
  Color? borderColor,
  double borderWidth = 1,
  bool fullWidth = true,
}) =>
    Container(
      key: key,
      width: fullWidth ? double.infinity : null,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: borderColor != null ? Border.all(color: borderColor, width: borderWidth) : null,
      ),
      child: child,
    );

Widget wrappedPill(
  String label, {
  required Color bg,
  required Color fg,
  double fontSize = 11,
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  Color? borderColor,
}) =>
    Container(
      padding: padding,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: borderColor != null ? Border.all(color: borderColor) : null,
      ),
      child: Text(label, style: WrappedType.heading(fontSize, color: fg)),
    );

Widget wrappedChoicePill({
  required String label,
  required bool selected,
  required WrappedPalette p,
  required VoidCallback onTap,
  double fontSize = 12,
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
  Color? unselectedColor,
  bool showBorder = false,
}) =>
    GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: padding,
        decoration: BoxDecoration(
          color: selected ? p.accent : (unselectedColor ?? p.cardSurface),
          borderRadius: BorderRadius.circular(999),
          border: showBorder
              ? Border.all(color: selected ? p.accent : p.ink.withValues(alpha: 0.22))
              : null,
        ),
        child: Text(label, style: WrappedType.heading(fontSize, color: selected ? p.onAccent : p.ink)),
      ),
    );

Widget wrappedSelectableCard({
  required bool selected,
  required WrappedPalette p,
  required Widget child,
  VoidCallback? onTap,
  EdgeInsets padding = const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
  double radius = 10,
}) =>
    GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: padding,
        decoration: BoxDecoration(
          color: selected ? p.accent.withValues(alpha: 0.2) : p.cardSurface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: selected ? p.accent : p.ink.withValues(alpha: 0.12)),
        ),
        child: child,
      ),
    );

Widget wrappedTraitWrap(List<String> traits, WrappedPalette p,
        {double fontSize = 11.5, bool showBorder = true}) =>
    Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final trait in traits)
          wrappedPill(trait,
              bg: p.cardSurface,
              fg: p.ink,
              fontSize: fontSize,
              borderColor: showBorder ? p.ink.withValues(alpha: 0.16) : null),
      ],
    );

Widget wrappedPaletteDots({
  required WrappedPalette selected,
  required ValueChanged<WrappedPalette> onSelect,
  required Color selectedBorder,
  required Color unselectedBorder,
  double baseSize = 22,
  double? selectedSize,
}) =>
    Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final p in WrappedPalettes.all)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                onSelect(p);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: selected.id == p.id ? (selectedSize ?? baseSize) : baseSize,
                height: selected.id == p.id ? (selectedSize ?? baseSize) : baseSize,
                decoration: BoxDecoration(
                  gradient: p.gradient,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected.id == p.id ? selectedBorder : unselectedBorder,
                    width: selected.id == p.id ? 2.5 : 1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );

Widget wrappedTrackRow(
  WrappedTrackRef track, {
  required Color titleColor,
  required Color subtitleColor,
  double artSize = 40,
  double artRadius = 5,
  double titleSize = 14,
  double subtitleSize = 11.5,
  int titleMaxLines = 1,
  String? subtitleOverride,
  String? tag,
  Color? tagColor,
  Widget? leading,
  Widget? trailing,
  double gap = 10,
}) =>
    Row(
      children: [
        if (leading != null) leading,
        wrappedTrackArtwork(track, size: artSize, radius: artRadius),
        SizedBox(width: gap),
        Expanded(
          child: wrappedCol([
            if (tag != null) Text(tag, style: WrappedType.heading(10.5, color: tagColor ?? titleColor)),
            wrappedEllipsis(track.title, WrappedType.heading(titleSize, color: titleColor),
                maxLines: titleMaxLines),
            wrappedEllipsis(subtitleOverride ?? track.artist,
                WrappedType.body(subtitleSize, color: subtitleColor)),
          ]),
        ),
        if (trailing != null) trailing,
      ],
    );

Widget wrappedBrandTag(String label, WrappedPalette p, {double fontSize = 10.5}) => Container(
      padding: const EdgeInsets.fromLTRB(4, 3, 8, 3),
      decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(6)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          wrappedAppIcon(size: 16),
          const SizedBox(width: 5),
          Text(label, style: WrappedType.heading(fontSize, color: p.onAccent)),
        ],
      ),
    );

Widget wrappedCircadianRows(
  List<WrappedDaypart> windows, {
  required Color labelColor,
  required Color valueColor,
  required Color pctColor,
  bool showDot = false,
  bool bodyValueStyle = false,
}) =>
    Column(
      children: [
        for (final w in windows)
          Padding(
            padding: EdgeInsets.only(bottom: showDot ? 7 : 5),
            child: Row(
              children: [
                if (showDot) ...[wrappedDot(WrappedPalettes.genreColor(w.topFamily)), const SizedBox(width: 8)],
                SizedBox(
                  width: 78,
                  child: Text(w.label, style: WrappedType.heading(showDot ? 13 : 12.5, color: labelColor)),
                ),
                Expanded(
                  child: wrappedEllipsis(
                    w.topGenre ?? w.topArtist ?? '—',
                    bodyValueStyle
                        ? WrappedType.body(12.5, color: valueColor)
                        : WrappedType.heading(13.5, color: valueColor),
                  ),
                ),
                Text('${(w.share * 100).round()}%',
                    style: WrappedType.heading(showDot ? 13 : 12.5, color: pctColor)),
              ],
            ),
          ),
      ],
    );

Widget wrappedTimeMachineBlock(
  WrappedTimeMachine tm, {
  required Color yearColor,
  required Color eraColor,
  required Color accent,
  required Color ink,
  required Color mutedInk,
  double yearSize = 48,
  double eraSize = 16,
  double barHeight = 118,
}) =>
    wrappedCol([
      Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text('${tm.medianYear}', style: WrappedType.poster(yearSize, color: yearColor)),
          const SizedBox(width: 10),
          Expanded(child: Text(tm.eraLabel, style: WrappedType.heading(eraSize, color: eraColor))),
        ],
      ),
      const SizedBox(height: 12),
      WrappedDecadeBars(decades: tm.decades, accent: accent, ink: ink, mutedInk: mutedInk, height: barHeight),
    ]);

Widget wrappedArchetypeHeader(
  WrappedArchetype arch,
  WrappedPalette p, {
  required Widget kicker,
  required double titleSize,
  double bodySize = 13.5,
  double traitFontSize = 11.5,
  bool traitBorder = true,
  double titleGap = 4,
  double bodyGap = 6,
}) =>
    wrappedCol([
      kicker,
      SizedBox(height: titleGap),
      Text(arch.title.toUpperCase(), style: WrappedType.poster(titleSize, color: p.ink)),
      SizedBox(height: bodyGap),
      Text(arch.tagline, style: WrappedType.body(bodySize, color: p.mutedInk)),
      const SizedBox(height: 12),
      wrappedTraitWrap(arch.traits, p, fontSize: traitFontSize, showBorder: traitBorder),
    ]);

Widget wrappedGenreRangeHeader(
  WrappedGenreDna dna,
  WrappedPalette p, {
  required String label,
  double labelSize = 12.5,
  double titleSize = 42,
  double scoreSize = 24,
  double rangeLabelSize = 9,
  double titleGap = 4,
}) =>
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: wrappedCol([
            Text(label, style: WrappedType.heading(labelSize, color: p.accent)),
            if (titleGap > 0) SizedBox(height: titleGap),
            Text(dna.families.first.name.toUpperCase(),
                style: WrappedType.poster(titleSize, color: p.ink)),
          ]),
        ),
        wrappedBox(
          color: p.cardSurface,
          fullWidth: false,
          radius: 9,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Column(
            children: [
              Text('${dna.diversityScore}', style: WrappedType.poster(scoreSize, color: p.accent)),
              Text('RANGE', style: WrappedType.heading(rangeLabelSize, color: p.mutedInk)),
            ],
          ),
        ),
      ],
    );

Widget wrappedIconBtn(IconData icon, VoidCallback? onPressed,
        {Color? color, double? size, bool tight = false}) =>
    IconButton(
      onPressed: onPressed,
      visualDensity: VisualDensity.compact,
      padding: tight ? EdgeInsets.zero : null,
      constraints: tight ? const BoxConstraints(minWidth: 30, minHeight: 30) : null,
      icon: Icon(icon, size: size, color: color),
    );

class WrappedLocalState<T> extends StatefulWidget {
  const WrappedLocalState({super.key, required this.initial, required this.builder});

  final T initial;
  final Widget Function(BuildContext context, T value, ValueChanged<T> setValue) builder;

  @override
  State<WrappedLocalState<T>> createState() => _WrappedLocalStateState<T>();
}

class _WrappedLocalStateState<T> extends State<WrappedLocalState<T>> {
  late T _value = widget.initial;

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _value, (next) => setState(() => _value = next));
}

class WrappedAmbientBackdrop extends StatefulWidget {
  const WrappedAmbientBackdrop({
    super.key,
    required this.palette,
    required this.child,
    this.auraColors,
    this.celebrationMode = false,
  });

  final WrappedPalette palette;
  final Widget child;
  final List<Color>? auraColors;
  final bool celebrationMode;

  @override
  State<WrappedAmbientBackdrop> createState() => _WrappedAmbientBackdropState();
}

class _WrappedAmbientBackdropState extends State<WrappedAmbientBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: Duration(seconds: widget.celebrationMode ? 16 : 14),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncReducedMotion(context, _ctrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final gradient = widget.celebrationMode
        ? LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [p.bgStart, Color.lerp(p.bgStart, p.bgEnd, 0.52)!, p.bgStart],
          )
        : p.gradient;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(gradient: gradient),
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (_, child) => CustomPaint(
          painter: _AmbientOrbsPainter(
            palette: p,
            auraColors: widget.auraColors,
            celebrationMode: widget.celebrationMode,
            t: _ctrl.value,
          ),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

class _AmbientOrbsPainter extends CustomPainter {
  _AmbientOrbsPainter({
    required this.palette,
    required this.auraColors,
    required this.celebrationMode,
    required this.t,
  });

  final WrappedPalette palette;
  final List<Color>? auraColors;
  final bool celebrationMode;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = t * math.pi * 2;
    if (celebrationMode) {
      final aura = auraColors ?? const [];
      final c1 = aura.isNotEmpty ? aura[0] : palette.accent;
      final c2 = aura.length > 1 ? aura[1] : palette.secondary;
      final c3 = aura.length > 2 ? aura[2] : palette.bgEnd;
      drawRadialOrb(canvas,
          Offset(size.width * (0.14 + 0.06 * math.cos(phase)), size.height * (0.28 + 0.05 * math.sin(phase))),
          size.shortestSide * 0.65, c1, 0.22);
      drawRadialOrb(canvas,
          Offset(size.width * (0.86 + 0.05 * math.sin(phase)), size.height * (0.58 + 0.06 * math.cos(phase))),
          size.shortestSide * 0.65, c2, 0.2);
      drawRadialOrb(canvas,
          Offset(size.width * (0.45 + 0.07 * math.cos(phase + 1.5)), size.height * (0.88 + 0.04 * math.sin(phase))),
          size.shortestSide * 0.6, c3, 0.2);
      return;
    }

    drawRadialOrb(canvas,
        Offset(size.width * (0.84 + 0.08 * math.cos(phase)), size.height * (0.16 + 0.07 * math.sin(phase))),
        size.shortestSide * 0.52, palette.accent, 0.14);
    drawRadialOrb(canvas,
        Offset(size.width * (0.14 + 0.07 * math.sin(phase)), size.height * (0.84 + 0.06 * math.cos(phase))),
        size.shortestSide * 0.48, palette.secondary, 0.14);
    final groove = Paint()
      ..color = palette.ink.withValues(alpha: 0.045)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final center = Offset(size.width * 0.94, size.height * 0.1);
    for (var r = 64.0; r <= 280.0; r += 30.0) {
      canvas.drawCircle(center, r, groove);
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientOrbsPainter old) =>
      old.t != t || old.palette.id != palette.id || old.celebrationMode != celebrationMode;
}
