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

  const WrappedPalette._(
    this.id,
    this.name,
    this.bgStart,
    this.bgEnd,
    this.accent,
    this.secondary,
    this.ink,
    this.mutedInk,
    this.cardSurface,
    this.onAccent,
  );

  final String id, name;
  final Color bgStart, bgEnd, accent, secondary, ink, mutedInk, cardSurface, onAccent;

  LinearGradient get gradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [bgStart, bgEnd],
      );
}

class WrappedPalettes {
  WrappedPalettes._();

  static const vermilion = WrappedPalette._('vermilion', 'Festival Vermilion',
      Color(0xFF1F0A0A), Color(0xFFD92B1C), Color(0xFFD6FF3F), Color(0xFFFF8A2B),
      Color(0xFFFFFAF2), Color(0xFFD7C8B8), Color(0x38000000), Color(0xFF15160E));
  static const ultraviolet = WrappedPalette._('ultraviolet', 'Ultraviolet Pulse',
      Color(0xFF130926), Color(0xFF5D21D0), Color(0xFFFF5C8A), Color(0xFF4CF4FF),
      Color(0xFFFDFBFF), Color(0xFFD2C4EB), Color(0x38090314), Color(0xFF1B0712));
  static const cobalt = WrappedPalette._('cobalt', 'Cobalt Solar',
      Color(0xFF061539), Color(0xFF1A4FE0), Color(0xFFFFD43B), Color(0xFF56F2D6),
      Color(0xFFF7FAFF), Color(0xFFB9CCF2), Color(0x38030A1F), Color(0xFF141103));
  static const obsidian = WrappedPalette._('obsidian', 'Nocturne Acid',
      Color(0xFF0A0D10), Color(0xFF1E261C), Color(0xFFC5FF2E), Color(0xFFFF4F9A),
      Color(0xFFF4F7EE), Color(0xFFAAB59F), Color(0x45000000), Color(0xFF0E1306));
  static const emerald = WrappedPalette._('emerald', 'Emerald Tangerine',
      Color(0xFF06211A), Color(0xFF0D7A5C), Color(0xFFFF9233), Color(0xFFE7FF63),
      Color(0xFFF5FFF9), Color(0xFFB8DFCE), Color(0x3803120D), Color(0xFF1F0E02));
  static const magenta = WrappedPalette._('magenta', 'Electric Poster',
      Color(0xFF240620), Color(0xFFC81D77), Color(0xFF42F5E6), Color(0xFFFFE14D),
      Color(0xFFFFF7FC), Color(0xFFE9BED6), Color(0x3812020F), Color(0xFF061C1B));
  static const paper = WrappedPalette._('paper', 'Vinyl Paper',
      Color(0xFFF4EDE2), Color(0xFFE6DCCB), Color(0xFFD92B1C), Color(0xFF1F4AE0),
      Color(0xFF151412), Color(0xFF5D564E), Color(0x14000000), Color(0xFFFFFBF5));

  static const all = [vermilion, ultraviolet, cobalt, obsidian, emerald, magenta, paper];

  static WrappedPalette byId(String? id) =>
      all.firstWhere((p) => p.id == id, orElse: () => vermilion);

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

  static const _tabular = [FontFeature.tabularFigures()];

  static TextStyle poster(double size, {Color? color}) => TextStyle(
        fontFamily: 'Archivo Extra Condensed',
        fontSize: size,
        fontWeight: FontWeight.w700,
        height: 0.9,
        letterSpacing: -0.015 * size,
        color: color,
        fontFeatures: _tabular,
      );

  static TextStyle heading(double size, {Color? color}) => TextStyle(
        fontFamily: 'Archivo Condensed',
        fontSize: size,
        fontWeight: FontWeight.w600,
        height: 1.1,
        letterSpacing: 0.2,
        color: color,
        fontFeatures: _tabular,
      );

  static TextStyle kicker(Color color) => TextStyle(
        fontFamily: 'Archivo Condensed',
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.8,
        color: color,
      );

  static TextStyle body(double size, {Color? color, FontWeight weight = FontWeight.w400}) =>
      TextStyle(
        fontFamily: 'Archivo',
        fontSize: size,
        fontWeight: weight,
        height: 1.35,
        color: color,
        fontFeatures: _tabular,
      );
}

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

String formatWrappedDuration(int ms) {
  final totalMin = (ms / 60000).round();
  if (totalMin < 60) return '${totalMin}m';
  final hours = totalMin ~/ 60;
  final mins = totalMin % 60;
  return (hours >= 100 || mins == 0) ? '${hours}h' : '${hours}h ${mins}m';
}

String formatWrappedHour(int hour) {
  final h = hour % 24;
  if (h == 0) return '12 AM';
  if (h < 12) return '$h AM';
  return h == 12 ? '12 PM' : '${h - 12} PM';
}

String formatWrappedMonth(int? month) =>
    (month == null || month < 1 || month > 12) ? '' : _monthNames[month - 1];

String formatWrappedDate(String localDay) {
  final dt = DateTime.tryParse(localDay);
  return dt == null ? localDay : '${_monthNames[dt.month - 1]} ${dt.day}, ${dt.year}';
}

String formatWrappedShortDate(String localDay) {
  final dt = DateTime.tryParse(localDay);
  return dt == null ? localDay : '${_monthNames[dt.month - 1].substring(0, 3)} ${dt.day}';
}

String formatWrappedNumber(int value) =>
    value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

bool isWrappedSeasonNow([DateTime? now]) {
  final d = now ?? DateTime.now();
  return d.month == 12 || (d.month == 1 && d.day <= 15);
}
