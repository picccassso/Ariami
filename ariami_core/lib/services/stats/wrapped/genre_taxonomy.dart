library;

import '../../recommendations/music_recommendation_models.dart';

class ResolvedGenre {
  const ResolvedGenre({
    required this.family,
    required this.subGenre,
    required this.paletteId,
  });

  final String family;
  final String subGenre;
  final String paletteId;
}

class GenreTaxonomy {
  GenreTaxonomy._();

  static const Map<String, String> _familyPalettes = {
    'Electronic': 'ultraviolet',
    'Rock': 'vermilion',
    'Hip-Hop': 'cobalt',
    'Pop': 'magenta',
    'R&B & Soul': 'emerald',
    'Jazz': 'cobalt',
    'Metal': 'obsidian',
    'Folk & Acoustic': 'emerald',
    'Classical & Score': 'cobalt',
    'Indie & Alternative': 'magenta',
    'Funk & Disco': 'vermilion',
    'World & Latin': 'vermilion',
  };

  static const Map<String, String> _exactMap = {
    // Electronic
    'electronic': 'Electronic',
    'electronica': 'Electronic',
    'edm': 'Electronic',
    'house': 'Electronic',
    'deep house': 'Electronic',
    'tech house': 'Electronic',
    'progressive house': 'Electronic',
    'french house': 'Electronic',
    'techno': 'Electronic',
    'minimal techno': 'Electronic',
    'trance': 'Electronic',
    'psytrance': 'Electronic',
    'dubstep': 'Electronic',
    'drum & bass': 'Electronic',
    'drum and bass': 'Electronic',
    'dnb': 'Electronic',
    'jungle': 'Electronic',
    'uk garage': 'Electronic',
    'garage': 'Electronic',
    'ambient': 'Electronic',
    'dark ambient': 'Electronic',
    'downtempo': 'Electronic',
    'trip hop': 'Electronic',
    'trip-hop': 'Electronic',
    'idm': 'Electronic',
    'synthwave': 'Electronic',
    'retrowave': 'Electronic',
    'vaporwave': 'Electronic',
    'chillwave': 'Electronic',
    'breakbeat': 'Electronic',
    'electro': 'Electronic',
    'hyperpop': 'Electronic',
    'lo-fi': 'Electronic',
    'lofi': 'Electronic',
    'lo-fi beats': 'Electronic',
    'chiptune': 'Electronic',
    'industrial': 'Electronic',
    'club': 'Electronic',
    'dance': 'Electronic',

    // Rock
    'rock': 'Rock',
    'classic rock': 'Rock',
    'hard rock': 'Rock',
    'soft rock': 'Rock',
    'punk': 'Rock',
    'punk rock': 'Rock',
    'pop punk': 'Rock',
    'post-punk': 'Rock',
    'post punk': 'Rock',
    'post-rock': 'Rock',
    'post rock': 'Rock',
    'progressive rock': 'Rock',
    'prog rock': 'Rock',
    'psychedelic rock': 'Rock',
    'psych rock': 'Rock',
    'garage rock': 'Rock',
    'blues rock': 'Rock',
    'southern rock': 'Rock',
    'folk rock': 'Rock',
    'glam rock': 'Rock',
    'art rock': 'Rock',
    'krautrock': 'Rock',
    'math rock': 'Rock',
    'noise rock': 'Rock',
    'stoner rock': 'Rock',
    'surf rock': 'Rock',
    'rock & roll': 'Rock',
    'grunge': 'Rock',
    'emo': 'Rock',
    'midwest emo': 'Rock',
    'shoegaze': 'Rock',
    'britpop': 'Rock',
    'new wave': 'Rock',
    'gothic rock': 'Rock',
    'hardcore': 'Rock',
    'post-hardcore': 'Rock',

    // Indie & Alternative
    'indie': 'Indie & Alternative',
    'indie rock': 'Indie & Alternative',
    'indie pop': 'Indie & Alternative',
    'indie folk': 'Indie & Alternative',
    'alternative': 'Indie & Alternative',
    'alternative rock': 'Indie & Alternative',
    'alt rock': 'Indie & Alternative',
    'alt-rock': 'Indie & Alternative',
    'dream pop': 'Indie & Alternative',
    'chamber pop': 'Indie & Alternative',
    'bedroom pop': 'Indie & Alternative',
    'art pop': 'Indie & Alternative',
    'slacker rock': 'Indie & Alternative',

    // Hip-Hop
    'hip-hop': 'Hip-Hop',
    'hip hop': 'Hip-Hop',
    'rap': 'Hip-Hop',
    'trap': 'Hip-Hop',
    'boom bap': 'Hip-Hop',
    'drill': 'Hip-Hop',
    'grime': 'Hip-Hop',
    'conscious hip hop': 'Hip-Hop',
    'jazz rap': 'Hip-Hop',
    'alternative hip hop': 'Hip-Hop',
    'experimental hip hop': 'Hip-Hop',
    'cloud rap': 'Hip-Hop',
    'gangsta rap': 'Hip-Hop',
    'old school hip hop': 'Hip-Hop',
    'instrumental hip hop': 'Hip-Hop',
    'phonk': 'Hip-Hop',

    // Pop
    'pop': 'Pop',
    'synthpop': 'Pop',
    'synth-pop': 'Pop',
    'electropop': 'Pop',
    'dance-pop': 'Pop',
    'dance pop': 'Pop',
    'k-pop': 'Pop',
    'kpop': 'Pop',
    'j-pop': 'Pop',
    'jpop': 'Pop',
    'city pop': 'Pop',
    'baroque pop': 'Pop',
    'power pop': 'Pop',
    'europop': 'Pop',
    'teen pop': 'Pop',
    'singer-songwriter': 'Pop',

    // R&B & Soul
    'r&b': 'R&B & Soul',
    'rnb': 'R&B & Soul',
    'rhythm & blues': 'R&B & Soul',
    'contemporary r&b': 'R&B & Soul',
    'alternative r&b': 'R&B & Soul',
    'soul': 'R&B & Soul',
    'neo-soul': 'R&B & Soul',
    'neo soul': 'R&B & Soul',
    'motown': 'R&B & Soul',
    'gospel': 'R&B & Soul',
    'quiet storm': 'R&B & Soul',
    'blues': 'R&B & Soul',

    // Funk & Disco
    'funk': 'Funk & Disco',
    'disco': 'Funk & Disco',
    'nu-disco': 'Funk & Disco',
    'boogie': 'Funk & Disco',
    'p-funk': 'Funk & Disco',

    // Jazz
    'jazz': 'Jazz',
    'bebop': 'Jazz',
    'hard bop': 'Jazz',
    'cool jazz': 'Jazz',
    'modal jazz': 'Jazz',
    'free jazz': 'Jazz',
    'jazz fusion': 'Jazz',
    'fusion': 'Jazz',
    'smooth jazz': 'Jazz',
    'acid jazz': 'Jazz',
    'nu jazz': 'Jazz',
    'swing': 'Jazz',
    'big band': 'Jazz',
    'vocal jazz': 'Jazz',
    'bossa nova': 'Jazz',

    // Metal
    'metal': 'Metal',
    'heavy metal': 'Metal',
    'thrash metal': 'Metal',
    'death metal': 'Metal',
    'black metal': 'Metal',
    'doom metal': 'Metal',
    'sludge metal': 'Metal',
    'stoner metal': 'Metal',
    'progressive metal': 'Metal',
    'prog metal': 'Metal',
    'power metal': 'Metal',
    'nu metal': 'Metal',
    'nu-metal': 'Metal',
    'metalcore': 'Metal',
    'deathcore': 'Metal',
    'djent': 'Metal',
    'symphonic metal': 'Metal',
    'post-metal': 'Metal',

    // Folk & Acoustic
    'folk': 'Folk & Acoustic',
    'acoustic': 'Folk & Acoustic',
    'country': 'Folk & Acoustic',
    'country & western': 'Folk & Acoustic',
    'alt-country': 'Folk & Acoustic',
    'americana': 'Folk & Acoustic',
    'bluegrass': 'Folk & Acoustic',
    'celtic': 'Folk & Acoustic',
    'contemporary folk': 'Folk & Acoustic',
    'neofolk': 'Folk & Acoustic',

    // Classical & Score
    'classical': 'Classical & Score',
    'baroque': 'Classical & Score',
    'romantic': 'Classical & Score',
    'orchestral': 'Classical & Score',
    'chamber': 'Classical & Score',
    'opera': 'Classical & Score',
    'piano': 'Classical & Score',
    'modern classical': 'Classical & Score',
    'contemporary classical': 'Classical & Score',
    'neoclassical': 'Classical & Score',
    'minimalism': 'Classical & Score',
    'soundtrack': 'Classical & Score',
    'score': 'Classical & Score',
    'film score': 'Classical & Score',
    'video game': 'Classical & Score',
    'vgm': 'Classical & Score',
    'ost': 'Classical & Score',

    // World & Latin
    'latin': 'World & Latin',
    'reggaeton': 'World & Latin',
    'salsa': 'World & Latin',
    'samba': 'World & Latin',
    'mpb': 'World & Latin',
    'cumbia': 'World & Latin',
    'flamenco': 'World & Latin',
    'reggae': 'World & Latin',
    'dub': 'World & Latin',
    'ska': 'World & Latin',
    'dancehall': 'World & Latin',
    'afrobeat': 'World & Latin',
    'afrobeats': 'World & Latin',
    'amapiano': 'World & Latin',
    'world': 'World & Latin',
    'bollywood': 'World & Latin',
  };

  static const List<(String, String)> _keywordRules = [
    ('metal', 'Metal'),
    ('core', 'Metal'),
    ('hip hop', 'Hip-Hop'),
    ('hip-hop', 'Hip-Hop'),
    ('rap', 'Hip-Hop'),
    ('jazz', 'Jazz'),
    ('house', 'Electronic'),
    ('techno', 'Electronic'),
    ('trance', 'Electronic'),
    ('synth', 'Electronic'),
    ('ambient', 'Electronic'),
    ('electro', 'Electronic'),
    ('step', 'Electronic'),
    ('wave', 'Electronic'),
    ('indie', 'Indie & Alternative'),
    ('alternative', 'Indie & Alternative'),
    ('punk', 'Rock'),
    ('rock', 'Rock'),
    ('soul', 'R&B & Soul'),
    ('r&b', 'R&B & Soul'),
    ('blues', 'R&B & Soul'),
    ('funk', 'Funk & Disco'),
    ('disco', 'Funk & Disco'),
    ('folk', 'Folk & Acoustic'),
    ('country', 'Folk & Acoustic'),
    ('acoustic', 'Folk & Acoustic'),
    ('classical', 'Classical & Score'),
    ('soundtrack', 'Classical & Score'),
    ('orchestra', 'Classical & Score'),
    ('latin', 'World & Latin'),
    ('reggae', 'World & Latin'),
    ('afro', 'World & Latin'),
    ('pop', 'Pop'),
  ];

  static const Map<String, String> _specialLabels = {
    'r&b': 'R&B',
    'rnb': 'R&B',
    'edm': 'EDM',
    'dnb': 'Drum & Bass',
    'drum & bass': 'Drum & Bass',
    'idm': 'IDM',
    'uk garage': 'UK Garage',
    'k-pop': 'K-Pop',
    'kpop': 'K-Pop',
    'j-pop': 'J-Pop',
    'jpop': 'J-Pop',
    'lo-fi': 'Lo-Fi',
    'lofi': 'Lo-Fi',
    'vgm': 'VGM',
    'ost': 'OST',
    'mpb': 'MPB',
    'hip-hop': 'Hip-Hop',
    'hip hop': 'Hip-Hop',
    'post-punk': 'Post-Punk',
    'post-rock': 'Post-Rock',
    'neo-soul': 'Neo-Soul',
    'nu-disco': 'Nu-Disco',
    'nu-metal': 'Nu-Metal',
    'synth-pop': 'Synth-Pop',
  };

  static List<ResolvedGenre> resolveAll(String? rawGenre) {
    final tags = musicGenreTags(rawGenre);
    if (tags.isEmpty) return const [];
    return [for (final tag in tags) resolveTag(tag)];
  }

  static ResolvedGenre resolveTag(String normalizedTag) {
    final tag = normalizeMusicDiscoveryTag(normalizedTag);
    final subLabel = _specialLabels[tag] ?? musicDiscoveryTagLabel(tag);
    final family = _familyFor(tag) ?? subLabel;
    return ResolvedGenre(
      family: family,
      subGenre: subLabel,
      paletteId: paletteForFamily(family),
    );
  }

  static String paletteForFamily(String family) =>
      _familyPalettes[family] ?? 'vermilion';

  static String? _familyFor(String tag) {
    final exact = _exactMap[tag];
    if (exact != null) return exact;
    for (final (keyword, family) in _keywordRules) {
      if (tag.contains(keyword)) return family;
    }
    return null;
  }
}
