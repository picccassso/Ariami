import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

@immutable
class PlayerColors extends ThemeExtension<PlayerColors> {
  const PlayerColors({
    required this.base,
    required this.baseB,
    required this.panel,
    required this.surface,
    required this.surfaceHigh,
    required this.surfaceHover,
    required this.popover,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.band,
    required this.fill,
    required this.glowA,
    required this.glowB,
    required this.glowC,
  });

  final Color base;
  final Color baseB;
  final Color panel;
  final Color surface;
  final Color surfaceHigh;
  final Color surfaceHover;
  final Color popover;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color band;
  final Color fill;
  final Color glowA;
  final Color glowB;
  final Color glowC;

  static const PlayerColors dark = PlayerColors(
    base: Color(0xFF1C1D20),
    baseB: Color(0xFF1C1D20),
    panel: Color(0x00000000),
    surface: Color(0xFF1C1D20),
    surfaceHigh: Color(0xFF27292D),
    surfaceHover: Color(0x10E8E8E4),
    popover: Color(0xFF2A2C30),
    border: Color(0xFF34363B),
    textPrimary: Color(0xFFE8E8E4),
    textSecondary: Color(0xFF8D8F95),
    band: Color(0xFF222327),
    fill: Color(0xFF3A3C41),
    glowA: Color(0xFF3A3A42),
    glowB: Color(0xFF2A2A30),
    glowC: Color(0xFF1F1F24),
  );

  static const PlayerColors light = PlayerColors(
    base: Color(0xFFEBECE8),
    baseB: Color(0xFFEBECE8),
    panel: Color(0x00000000),
    surface: Color(0xFFEBECE8),
    surfaceHigh: Color(0xFFDFE0DB),
    surfaceHover: Color(0x0D1B1C1F),
    popover: Color(0xFFF6F6F3),
    border: Color(0xFFCDCEC9),
    textPrimary: Color(0xFF1B1C1F),
    textSecondary: Color(0xFF5D5F64),
    band: Color(0xFFE2E3DE),
    fill: Color(0xFFC6C7C1),
    glowA: Color(0xFFFFFFFF),
    glowB: Color(0xFFD6D6DE),
    glowC: Color(0xFFF4F4F7),
  );

  factory PlayerColors.fromSeed(Color seed, {List<Color>? ambient}) {
    final glows = ambientGlows(seed, ambient);
    final hsl = HSLColor.fromColor(seed);
    if (hsl.saturation < 0.1) {
      return dark.copyWith(glowA: glows[0], glowB: glows[1], glowC: glows[2]);
    }
    final inks = [
      for (final c in ambient ?? const <Color>[]) HSLColor.fromColor(c),
    ];
    HSLColor ink(int i, HSLColor fallback) =>
        i < inks.length && inks[i].saturation >= 0.1 ? inks[i] : fallback;
    final second = ink(1, hsl.withHue((hsl.hue + 38) % 360));
    final third = ink(2, hsl);

    Color deep(HSLColor c, double l) => c
        .withSaturation(c.saturation.clamp(0.0, 0.65) * 0.85)
        .withLightness(l)
        .toColor();
    const ink0 = Color(0xFFF0F1F4);

    return PlayerColors(
      base: deep(hsl, 0.15),
      baseB: deep(second, 0.15),
      panel: const Color(0x00000000),
      surface: deep(hsl, 0.15),
      surfaceHigh: deep(hsl, 0.2),
      surfaceHover: ink0.withValues(alpha: 0.07),
      popover: deep(hsl, 0.21),
      border: ink0.withValues(alpha: 0.11),
      textPrimary: ink0,
      textSecondary: ink0.withValues(alpha: 0.68),
      band: deep(second, 0.18),
      fill: third
          .withSaturation(third.saturation.clamp(0.35, 0.65))
          .withLightness(0.34)
          .toColor(),
      glowA: glows[0],
      glowB: glows[1],
      glowC: glows[2],
    );
  }

  LinearGradient get groundGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [base, baseB],
      );

  static List<Color> ambientGlows(Color seed, List<Color>? ambient) {
    final seedHsl = HSLColor.fromColor(seed);
    Color glow(HSLColor c) => c
        .withSaturation(
            c.saturation < 0.1 ? c.saturation : c.saturation.clamp(0.45, 0.95))
        .withLightness(c.lightness.clamp(0.36, 0.52))
        .toColor();
    final derived = [
      seedHsl,
      seedHsl.withHue((seedHsl.hue + 38) % 360),
      seedHsl.withHue((seedHsl.hue + 322) % 360),
    ];
    final sources = [
      for (final c in ambient ?? const <Color>[]) HSLColor.fromColor(c),
    ];
    return [
      for (var i = 0; i < 3; i++)
        glow(i < sources.length ? sources[i] : derived[i]),
    ];
  }

  @override
  PlayerColors copyWith({
    Color? base,
    Color? baseB,
    Color? panel,
    Color? surface,
    Color? surfaceHigh,
    Color? surfaceHover,
    Color? popover,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? band,
    Color? fill,
    Color? glowA,
    Color? glowB,
    Color? glowC,
  }) =>
      PlayerColors(
        base: base ?? this.base,
        baseB: baseB ?? this.baseB,
        panel: panel ?? this.panel,
        surface: surface ?? this.surface,
        surfaceHigh: surfaceHigh ?? this.surfaceHigh,
        surfaceHover: surfaceHover ?? this.surfaceHover,
        popover: popover ?? this.popover,
        border: border ?? this.border,
        textPrimary: textPrimary ?? this.textPrimary,
        textSecondary: textSecondary ?? this.textSecondary,
        band: band ?? this.band,
        fill: fill ?? this.fill,
        glowA: glowA ?? this.glowA,
        glowB: glowB ?? this.glowB,
        glowC: glowC ?? this.glowC,
      );

  @override
  PlayerColors lerp(PlayerColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return PlayerColors(
      base: l(base, other.base),
      baseB: l(baseB, other.baseB),
      panel: l(panel, other.panel),
      surface: l(surface, other.surface),
      surfaceHigh: l(surfaceHigh, other.surfaceHigh),
      surfaceHover: l(surfaceHover, other.surfaceHover),
      popover: l(popover, other.popover),
      border: l(border, other.border),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      band: l(band, other.band),
      fill: l(fill, other.fill),
      glowA: l(glowA, other.glowA),
      glowB: l(glowB, other.glowB),
      glowC: l(glowC, other.glowC),
    );
  }
}

extension PlayerColorsContext on BuildContext {
  PlayerColors get colors =>
      Theme.of(this).extension<PlayerColors>() ?? PlayerColors.dark;
}

class AppTheme {
  static const String bodyFamily = 'Archivo';
  static const String headingFamily = 'Archivo Condensed';
  static const String displayFamily = 'Archivo Extra Condensed';

  static const double coverRadius = 2;
  static const double cardRadius = 4;
  static const double tileRadius = 6;
  static const double panelRadius = 10;

  static TextStyle display(double size, {Color? color}) => TextStyle(
        fontFamily: displayFamily,
        fontSize: size,
        fontWeight: FontWeight.w600,
        height: 0.9,
        letterSpacing: -0.01 * size,
        color: color,
      );

  static TextStyle heading(double size, {Color? color}) => TextStyle(
        fontFamily: headingFamily,
        fontSize: size,
        fontWeight: FontWeight.w600,
        height: 1.15,
        color: color,
      );

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static const PageTransitionsTheme nestedNavigatorPageTransitions =
      PageTransitionsTheme(
    builders: {
      TargetPlatform.android: ZoomPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
    },
  );

  static ThemeData buildNeutralTheme({required Brightness brightness}) =>
      _buildBaseTheme(
        brightness: brightness,
        colors: brightness == Brightness.dark
            ? PlayerColors.dark
            : PlayerColors.light,
      );

  static ThemeData setup() => buildNeutralTheme(brightness: Brightness.dark);

  static ThemeData buildColorSourceTheme({
    required Color seedColor,
    List<Color>? ambient,
  }) =>
      _buildBaseTheme(
        brightness: Brightness.dark,
        colors: PlayerColors.fromSeed(seedColor, ambient: ambient),
      );

  static ThemeData _buildBaseTheme({
    required Brightness brightness,
    required PlayerColors colors,
  }) {
    final isDark = brightness == Brightness.dark;
    final primary = colors.textPrimary;
    final onPrimary = colors.base;
    final overlay = (isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark)
        .copyWith(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    );

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      secondary: primary,
      onSecondary: onPrimary,
      surface: colors.base,
      onSurface: colors.textPrimary,
      surfaceContainerHighest: colors.popover,
      error: const Color(0xFFFF6B6B),
      onError: Colors.white,
    );

    RoundedRectangleBorder bordered(double radius) => RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: colors.border),
        );
    final popoverShape = bordered(8);
    const controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(tileRadius)),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tileRadius),
      borderSide: BorderSide.none,
    );
    WidgetStateProperty<Color> selectedColor(Color on, Color off) =>
        WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? on : off,
        );
    TextStyle bodyStyle({
      Color? color,
      double? size,
      FontWeight? weight,
    }) =>
        TextStyle(
          fontFamily: bodyFamily,
          color: color,
          fontSize: size,
          fontWeight: weight,
        );

    final baseTypography =
        isDark ? Typography.whiteMountainView : Typography.blackMountainView;
    TextStyle? displayStyle(TextStyle? style) => style?.copyWith(
          fontFamily: displayFamily,
          fontWeight: FontWeight.w600,
          height: 0.95,
          letterSpacing: -0.4,
        );
    TextStyle? headingStyle(TextStyle? style) => style?.copyWith(
          fontFamily: headingFamily,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: bodyFamily,
      scaffoldBackgroundColor: colors.base,
      primaryColor: primary,
      canvasColor: colors.base,
      dividerColor: colors.border,
      dividerTheme: DividerThemeData(color: colors.border, thickness: 1),
      extensions: <ThemeExtension<dynamic>>[colors],
      colorScheme: colorScheme,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: colors.surfaceHover,
      textTheme: baseTypography
          .apply(fontFamily: bodyFamily)
          .copyWith(
            displayLarge: displayStyle(baseTypography.displayLarge),
            displayMedium: displayStyle(baseTypography.displayMedium),
            displaySmall: displayStyle(baseTypography.displaySmall),
            headlineLarge: displayStyle(baseTypography.headlineLarge),
            headlineMedium: headingStyle(baseTypography.headlineMedium),
            headlineSmall: headingStyle(baseTypography.headlineSmall),
            titleLarge: headingStyle(baseTypography.titleLarge),
            bodyMedium: bodyStyle(color: colors.textSecondary, size: 13.5),
            labelLarge:
                bodyStyle(color: colors.textPrimary, weight: FontWeight.w600),
          )
          .apply(bodyColor: colors.textPrimary, displayColor: colors.textPrimary),
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) =>
            const Icon(LucideIcons.chevronLeft, size: 20),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        centerTitle: true,
        scrolledUnderElevation: 0,
        systemOverlayStyle: overlay,
        titleTextStyle: TextStyle(
          fontFamily: headingFamily,
          color: colors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.transparent,
        selectedItemColor: colors.textPrimary,
        unselectedItemColor: colors.textSecondary,
        elevation: 0,
        showSelectedLabels: false,
        showUnselectedLabels: false,
        type: BottomNavigationBarType.fixed,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.popover,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shadowColor: Colors.black.withValues(alpha: 0.4),
        shape: popoverShape,
        textStyle: bodyStyle(color: colors.textPrimary, size: 13.5),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(colors.popover),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(8),
          shape: WidgetStatePropertyAll(popoverShape),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.popover,
        surfaceTintColor: Colors.transparent,
        elevation: 16,
        shape: bordered(panelRadius),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.popover,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(panelRadius)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: colors.popover,
        contentTextStyle: bodyStyle(
          color: colors.textPrimary,
          size: 13.5,
          weight: FontWeight.w500,
        ),
        actionTextColor: primary,
        elevation: 8,
        shape: bordered(tileRadius),
      ),
      cardTheme: CardThemeData(
        color: colors.surfaceHigh,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        shape: bordered(tileRadius),
      ),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        minVerticalPadding: 8,
      ),
      iconTheme: IconThemeData(color: colors.textPrimary, size: 24),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        shape: const CircleBorder(),
        elevation: 0,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: colors.border,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 3,
        borderRadius: BorderRadius.circular(2),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: selectedColor(onPrimary, colors.textSecondary),
        trackColor: selectedColor(primary, colors.surfaceHigh),
        trackOutlineColor: selectedColor(Colors.transparent, colors.border),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.transparent,
        selectedColor: primary,
        checkmarkColor: onPrimary,
        side: BorderSide(color: colors.border),
        shape: controlShape,
        labelStyle: WidgetStateTextStyle.resolveWith(
          (states) => bodyStyle(
            color: states.contains(WidgetState.selected)
                ? onPrimary
                : colors.textPrimary,
            size: 13,
          ),
        ),
        secondaryLabelStyle: bodyStyle(color: onPrimary, size: 13),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: primary,
        inactiveTrackColor: colors.border,
        thumbColor: primary,
        overlayColor: primary.withValues(alpha: 0.08),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          elevation: 0,
          shape: controlShape,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: bodyStyle(size: 14, weight: FontWeight.w600),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          shape: controlShape,
          textStyle: bodyStyle(weight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.textPrimary,
          shape: controlShape,
          textStyle: bodyStyle(weight: FontWeight.w500),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.textPrimary,
          side: BorderSide(color: colors.border),
          shape: controlShape,
          textStyle: bodyStyle(weight: FontWeight.w500),
        ),
      ),
      segmentedButtonTheme: const SegmentedButtonThemeData(
        style: ButtonStyle(shape: WidgetStatePropertyAll(controlShape)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceHigh,
        labelStyle: TextStyle(color: colors.textSecondary),
        hintStyle: TextStyle(color: colors.textSecondary),
        prefixIconColor: colors.textSecondary,
        suffixIconColor: colors.textSecondary,
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
        errorBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: fieldBorder.copyWith(
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: primary,
        selectionColor: primary.withValues(alpha: 0.25),
        selectionHandleColor: primary,
      ),
    );
  }

  static ThemeData get lightTheme =>
      buildNeutralTheme(brightness: Brightness.light);
  static ThemeData get darkTheme =>
      buildNeutralTheme(brightness: Brightness.dark);
}
