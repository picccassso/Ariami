class AlbumKeyRemapResult {
  final Set<String> pins;
  final Map<String, DateTime> recents;
  final bool pinsChanged;
  final bool recentsChanged;

  const AlbumKeyRemapResult({
    required this.pins,
    required this.recents,
    required this.pinsChanged,
    required this.recentsChanged,
  });

  bool get hasChanges => pinsChanged || recentsChanged;
}

String? _remapKey(String key, Map<String, String> oldToNew) {
  if (!key.startsWith('album:')) return null;
  final newId = oldToNew[key.substring(6)];
  return newId == null ? null : 'album:$newId';
}

AlbumKeyRemapResult remapAlbumKeys({
  required Set<String> pins,
  required Map<String, DateTime> recents,
  required Map<String, String> oldToNew,
}) {
  if (oldToNew.isEmpty) {
    return AlbumKeyRemapResult(
      pins: pins,
      recents: recents,
      pinsChanged: false,
      recentsChanged: false,
    );
  }

  var pinsChanged = false;
  final updatedPins = <String>{};
  for (final key in pins) {
    final remapped = _remapKey(key, oldToNew);
    if (remapped != null) pinsChanged = true;
    updatedPins.add(remapped ?? key);
  }

  var recentsChanged = false;
  final updatedRecents = <String, DateTime>{};
  recents.forEach((key, value) {
    final remapped = _remapKey(key, oldToNew);
    if (remapped != null) recentsChanged = true;
    final targetKey = remapped ?? key;
    final existing = updatedRecents[targetKey];
    if (existing == null || value.isAfter(existing)) {
      updatedRecents[targetKey] = value;
    }
  });

  return AlbumKeyRemapResult(
    pins: updatedPins,
    recents: updatedRecents,
    pinsChanged: pinsChanged,
    recentsChanged: recentsChanged,
  );
}
