import 'package:flutter/material.dart';

class WrappedPalette {
  const WrappedPalette({
    required this.id,
    required this.name,
    required this.bgStart,
    required this.bgEnd,
    required this.accent,
    required this.secondary,
    required this.ink,
    required this.mutedInk,
    required this.cardSurface,
    required this.onAccent,
  });

  final String id;
  final String name;
  final Color bgStart;
  final Color bgEnd;
  final Color accent;
  final Color secondary;
  final Color ink;
  final Color mutedInk;
  final Color cardSurface;
  final Color onAccent;

  LinearGradient get gradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [bgStart, bgEnd],
      );
}

class WrappedPalettes {
  WrappedPalettes._();

  static const vermilion = WrappedPalette(
    id: 'vermilion',
    name: 'Festival Vermilion',
    bgStart: Color(0xFF1F0A0A),
    bgEnd: Color(0xFFD92B1C),
    accent: Color(0xFFD6FF3F),
    secondary: Color(0xFFFF8A2B),
    ink: Color(0xFFFFFAF2),
    mutedInk: Color(0xFFD7C8B8),
    cardSurface: Color(0x38000000),
    onAccent: Color(0xFF15160E),
  );

  static const ultraviolet = WrappedPalette(
    id: 'ultraviolet',
    name: 'Ultraviolet Pulse',
    bgStart: Color(0xFF130926),
    bgEnd: Color(0xFF5D21D0),
    accent: Color(0xFFFF5C8A),
    secondary: Color(0xFF4CF4FF),
    ink: Color(0xFFFDFBFF),
    mutedInk: Color(0xFFD2C4EB),
    cardSurface: Color(0x38090314),
    onAccent: Color(0xFF1B0712),
  );

  static const cobalt = WrappedPalette(
    id: 'cobalt',
    name: 'Cobalt Solar',
    bgStart: Color(0xFF061539),
    bgEnd: Color(0xFF1A4FE0),
    accent: Color(0xFFFFD43B),
    secondary: Color(0xFF56F2D6),
    ink: Color(0xFFF7FAFF),
    mutedInk: Color(0xFFB9CCF2),
    cardSurface: Color(0x38030A1F),
    onAccent: Color(0xFF141103),
  );

  static const obsidian = WrappedPalette(
    id: 'obsidian',
    name: 'Nocturne Acid',
    bgStart: Color(0xFF0A0D10),
    bgEnd: Color(0xFF1E261C),
    accent: Color(0xFFC5FF2E),
    secondary: Color(0xFFFF4F9A),
    ink: Color(0xFFF4F7EE),
    mutedInk: Color(0xFFAAB59F),
    cardSurface: Color(0x45000000),
    onAccent: Color(0xFF0E1306),
  );

  static const emerald = WrappedPalette(
    id: 'emerald',
    name: 'Emerald Tangerine',
    bgStart: Color(0xFF06211A),
    bgEnd: Color(0xFF0D7A5C),
    accent: Color(0xFFFF9233),
    secondary: Color(0xFFE7FF63),
    ink: Color(0xFFF5FFF9),
    mutedInk: Color(0xFFB8DFCE),
    cardSurface: Color(0x3803120D),
    onAccent: Color(0xFF1F0E02),
  );

  static const magenta = WrappedPalette(
    id: 'magenta',
    name: 'Electric Poster',
    bgStart: Color(0xFF240620),
    bgEnd: Color(0xFFC81D77),
    accent: Color(0xFF42F5E6),
    secondary: Color(0xFFFFE14D),
    ink: Color(0xFFFFF7FC),
    mutedInk: Color(0xFFE9BED6),
    cardSurface: Color(0x3812020F),
    onAccent: Color(0xFF061C1B),
  );

  static const paper = WrappedPalette(
    id: 'paper',
    name: 'Vinyl Paper',
    bgStart: Color(0xFFF4EDE2),
    bgEnd: Color(0xFFE6DCCB),
    accent: Color(0xFFD92B1C),
    secondary: Color(0xFF1F4AE0),
    ink: Color(0xFF151412),
    mutedInk: Color(0xFF5D564E),
    cardSurface: Color(0x14000000),
    onAccent: Color(0xFFFFFBF5),
  );

  static const List<WrappedPalette> all = [
    vermilion,
    ultraviolet,
    cobalt,
    obsidian,
    emerald,
    magenta,
    paper,
  ];

  static WrappedPalette byId(String? id) => all.firstWhere(
        (p) => p.id == id,
        orElse: () => vermilion,
      );

  static Color genreColor(String? family) => switch (family) {
        'Electronic' => const Color(0xFF4CF4FF),
        'Rock' => const Color(0xFFFF5C47),
        'Hip-Hop' => const Color(0xFFFFD43B),
        'Pop' => const Color(0xFFFF5CA8),
        'R&B & Soul' => const Color(0xFFFF9233),
        'Jazz' => const Color(0xFF7FA6FF),
        'Metal' => const Color(0xFFC5FF2E),
        'Folk & Acoustic' => const Color(0xFF6EF2A6),
        'Classical & Score' => const Color(0xFFC9A6FF),
        'Indie & Alternative' => const Color(0xFFFF75D8),
        'Funk & Disco' => const Color(0xFFFFB833),
        'World & Latin' => const Color(0xFF42F5E6),
        _ => const Color(0xFFD6FF3F),
      };
}

class WrappedType {
  WrappedType._();

  static const String _bodyFamily = 'Archivo';
  static const String _headingFamily = 'Archivo Condensed';
  static const String _displayFamily = 'Archivo Extra Condensed';
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  static TextStyle poster(double size, {Color? color}) => TextStyle(
        fontFamily: _displayFamily,
        fontSize: size,
        fontWeight: FontWeight.w700,
        height: 0.9,
        letterSpacing: -0.015 * size,
        color: color,
        fontFeatures: _tabular,
      );

  static TextStyle heading(double size, {Color? color}) => TextStyle(
        fontFamily: _headingFamily,
        fontSize: size,
        fontWeight: FontWeight.w600,
        height: 1.1,
        letterSpacing: 0.2,
        color: color,
        fontFeatures: _tabular,
      );

  static TextStyle kicker(Color color) => TextStyle(
        fontFamily: _headingFamily,
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.8,
        color: color,
      );

  static TextStyle body(double size, {Color? color, FontWeight weight = FontWeight.w400}) =>
      TextStyle(
        fontFamily: _bodyFamily,
        fontSize: size,
        fontWeight: weight,
        height: 1.35,
        color: color,
        fontFeatures: _tabular,
      );
}

String formatWrappedDuration(int ms) {
  final totalMin = (ms / 60000).round();
  if (totalMin < 60) return '${totalMin}m';
  final hours = totalMin ~/ 60;
  final mins = totalMin % 60;
  if (hours >= 100 || mins == 0) return '${hours}h';
  return '${hours}h ${mins}m';
}

String formatWrappedHour(int hour) {
  final h = hour % 24;
  if (h == 0) return '12 AM';
  if (h < 12) return '$h AM';
  if (h == 12) return '12 PM';
  return '${h - 12} PM';
}

String formatWrappedMonth(int? month) {
  if (month == null || month < 1 || month > 12) return '';
  const names = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];
  return names[month - 1];
}

String formatWrappedDate(String localDay) {
  final dt = DateTime.tryParse(localDay);
  if (dt == null) return localDay;
  return '${formatWrappedMonth(dt.month)} ${dt.day}, ${dt.year}';
}

String formatWrappedShortDate(String localDay) {
  final dt = DateTime.tryParse(localDay);
  if (dt == null) return localDay;
  const short = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${short[dt.month - 1]} ${dt.day}';
}

String formatWrappedNumber(int value) {
  final s = value.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

bool isWrappedSeasonNow([DateTime? now]) {
  final d = now ?? DateTime.now();
  return d.month == 12 || (d.month == 1 && d.day <= 15);
}
