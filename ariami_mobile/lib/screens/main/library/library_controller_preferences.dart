part of 'library_controller.dart';

extension _LibraryControllerPreferences on LibraryController {
  Future<void> _loadUiPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    _updateState(_state.copyWith(
      isGridView: prefs.getBool(LibraryController._viewPreferenceKey) ?? true,
      albumsExpanded:
          prefs.getBool(LibraryController._albumsSectionKey) ?? true,
      songsExpanded: prefs.getBool(LibraryController._songsSectionKey) ?? false,
      isMixedMode: prefs.getBool(LibraryController._mixedModeKey) ?? false,
    ));
  }

  Future<void> _toggleBoolPref(
    String key,
    bool newValue,
    LibraryState Function(bool) updater,
  ) async {
    _updateState(updater(newValue));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, newValue);
  }

  Future<void> _loadPlayedHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonString = prefs.getString(LibraryController._lastPlayedKey);
    if (jsonString == null || jsonString.isEmpty) return;

    try {
      final decoded = jsonDecode(jsonString) as Map<String, dynamic>;
      final history = <String, DateTime>{};
      decoded.forEach((key, value) {
        final epochMs = value is int ? value : int.tryParse(value.toString());
        if (epochMs != null) {
          history[key] = DateTime.fromMillisecondsSinceEpoch(epochMs);
        }
      });
      _updateState(_state.copyWith(itemLastPlayedAt: history));
    } catch (_) {}
  }

  Future<void> _markItemPlayed(String key) async {
    final updated = Map<String, DateTime>.from(_state.itemLastPlayedAt)
      ..[key] = DateTime.now();
    _updateState(_state.copyWith(itemLastPlayedAt: updated));
    await _persistPlayedHistory(updated);
  }

  Future<void> _persistPlayedHistory(Map<String, DateTime> history) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = history.map((k, v) => MapEntry(k, v.millisecondsSinceEpoch));
    await prefs.setString(LibraryController._lastPlayedKey, jsonEncode(encoded));
  }

  Future<void> _remapAlbumPreferenceKeys(Map<String, String> oldToNew) async {
    final result = remapAlbumKeys(
      pins: _state.pinnedItemIds,
      recents: _state.itemLastPlayedAt,
      oldToNew: oldToNew,
    );
    if (!result.hasChanges) return;

    _updateState(_state.copyWith(
      pinnedItemIds: result.pinsChanged ? result.pins : null,
      itemLastPlayedAt: result.recentsChanged ? result.recents : null,
    ));
    if (result.pinsChanged) await _savePinnedItems();
    if (result.recentsChanged) await _persistPlayedHistory(result.recents);
  }

  Future<void> _loadPinnedItems() async {
    final client = _connectionService.apiClient;
    Set<String> pinned;
    if (client != null && _connectionService.isAuthenticated) {
      final pins = await client.getPins();
      pinned = {
        for (final p in pins)
          if (p['type'] is String && p['targetId'] is String)
            '${p['type']}:${p['targetId']}',
      };
      if (pinned.any((k) =>
          k.startsWith('playlist:') &&
          isCreatedPlaylistId(k.substring('playlist:'.length)))) {
        await _playlistService.loadServerPlaylistEdits();
      }
      await LibraryPinStorage.saveForUser(_connectionService.userId, pinned);
    } else {
      pinned = await LibraryPinStorage.loadForUser(_connectionService.userId);
    }
    for (final e in _playlistService.importedFromServer.entries) {
      if (pinned.contains('playlist:${e.value}')) {
        pinned.add('playlist:${e.key}');
      }
    }
    _updateState(_state.copyWith(pinnedItemIds: pinned));
  }

  Future<void> _savePinnedItems() async {
    final canonical = {
      for (final key in _state.pinnedItemIds)
        if (!key.startsWith('playlist:'))
          key
        else
          'playlist:${_playlistService.getServerPlaylistId(key.substring(9)) ?? key.substring(9)}',
    };
    await LibraryPinStorage.saveForUser(_connectionService.userId, canonical);
  }

  Future<void> _togglePin(String key) async {
    final sep = key.indexOf(':');
    if (sep <= 0 || sep >= key.length - 1) return;
    final client = _connectionService.apiClient;
    if (client != null && _connectionService.isAuthenticated) {
      final type = key.substring(0, sep);
      final targetId = key.substring(sep + 1);
      if (_state.pinnedItemIds.contains(key)) {
        await client.unpinItem(type, targetId);
      } else {
        await client.pinItem(type, targetId);
      }
      await _loadPinnedItems();
      return;
    }

    final updated = Set<String>.from(_state.pinnedItemIds);
    if (!updated.remove(key)) updated.add(key);
    _updateState(_state.copyWith(pinnedItemIds: updated));
    await _savePinnedItems();
  }

  void _onPlaylistsChanged() => _notifyListeners();
}
