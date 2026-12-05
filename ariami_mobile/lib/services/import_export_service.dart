import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/stats_database.dart';
import '../models/api_models.dart';
import '../models/song_stats.dart';
import 'api/connection_service.dart';
import 'library/library_pin_storage.dart';
import 'library/library_repository.dart';
import 'playlist_service.dart';
import 'song_id_remapping_service.dart';
import 'stats/account_stats_service.dart';
import 'stats/streaming_stats_service.dart';

enum ImportMode { merge, replace }

class ExportResult {
  final bool success;
  final String? filePath;
  final String? error;
  final int playlistCount;
  final int statsCount;

  const ExportResult({
    required this.success,
    this.filePath,
    this.error,
    this.playlistCount = 0,
    this.statsCount = 0,
  });
}

class ImportResult {
  final bool success;
  final String? error;
  final int playlistsImported;
  final int statsImported;

  const ImportResult({
    required this.success,
    this.error,
    this.playlistsImported = 0,
    this.statsImported = 0,
  });
}

class ImportExportService {
  static final ImportExportService _instance = ImportExportService._internal();
  factory ImportExportService() => _instance;
  ImportExportService._internal();

  static const int _dataVersion = 4;
  static const String _lastExportKey = 'import_export_last_export';
  static const String _lastImportKey = 'import_export_last_import';
  static const MethodChannel _filePickerChannel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );

  final PlaylistService _playlistService = PlaylistService();
  final StreamingStatsService _statsService = StreamingStatsService();
  final ConnectionService _connectionService = ConnectionService();

  late StatsDatabase _statsDatabase;
  bool _initialized = false;
  DateTime? _lastExportTime;
  DateTime? _lastImportTime;

  DateTime? get lastExportTime => _lastExportTime;
  DateTime? get lastImportTime => _lastImportTime;

  Future<void> initialize() async {
    if (_initialized) return;
    _statsDatabase = await StatsDatabase.create();
    final prefs = await SharedPreferences.getInstance();
    final exportStr = prefs.getString(_lastExportKey);
    final importStr = prefs.getString(_lastImportKey);
    if (exportStr != null) _lastExportTime = DateTime.tryParse(exportStr);
    if (importStr != null) _lastImportTime = DateTime.tryParse(importStr);
    _initialized = true;
  }

  Future<ExportResult> exportData() async {
    try {
      await initialize();
      await _playlistService.loadPlaylists();
      final exportData = await buildBackupData();

      final now = DateTime.now();
      String pad(int n) => n.toString().padLeft(2, '0');
      final filename =
          'ariami_backup_${now.year}-${pad(now.month)}-${pad(now.day)}_${pad(now.hour)}-${pad(now.minute)}-${pad(now.second)}.json';

      final bytes =
          utf8.encode(const JsonEncoder.withIndent('  ').convert(exportData));
      final savedPath = await _saveBackupFile(
        filename: filename,
        bytes: Uint8List.fromList(bytes),
      );
      if (savedPath == null) {
        return const ExportResult(success: false, error: 'Save cancelled');
      }

      _lastExportTime = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastExportKey, _lastExportTime!.toIso8601String());

      return ExportResult(
        success: true,
        filePath: savedPath,
        playlistCount: (exportData['playlists'] as List).length,
        statsCount: (exportData['stats'] as List).length,
      );
    } catch (e) {
      debugPrint('[ImportExportService] Export error: $e');
      return ExportResult(success: false, error: e.toString());
    }
  }

  Future<ImportResult> importData(ImportMode mode) async {
    try {
      await initialize();
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        // ignore: deprecated_member_use
        allowMultiple: false,
        // ignore: deprecated_member_use
        withData: true,
      );
      if (result == null || result.files.isEmpty) {
        return const ImportResult(success: false, error: 'No file selected');
      }

      final jsonString = await _readPickedBackup(result.files.single);
      final Map<String, dynamic> data;
      try {
        data = json.decode(jsonString) as Map<String, dynamic>;
      } catch (_) {
        return const ImportResult(success: false, error: 'Invalid JSON format');
      }
      return importBackupData(data, mode);
    } catch (e) {
      debugPrint('[ImportExportService] Import error: $e');
      return ImportResult(success: false, error: e.toString());
    }
  }

  Future<String?> _saveBackupFile({
    required String filename,
    required Uint8List bytes,
  }) =>
      _filePickerChannel.invokeMethod<String>('save', {
        'fileName': filename,
        'fileType': FileType.custom.name,
        'initialDirectory': null,
        'allowedExtensions': ['json'],
        'bytes': bytes,
      });

  Future<String> _readPickedBackup(PlatformFile pickedFile) async {
    // ignore: deprecated_member_use
    if (pickedFile.bytes case final bytes?) return utf8.decode(bytes);
    if (pickedFile.path case final path?) return File(path).readAsString();
    throw const FileSystemException('Selected backup could not be read');
  }

  @visibleForTesting
  Future<Map<String, dynamic>> buildBackupData() async {
    await initialize();
    await _playlistService.loadPlaylists();

    final playlists = _playlistService.playlists;
    final stats = await _statsDatabase.getAllStats();
    final client = _connectionService.apiClient;
    final pinnedItems = client != null && _connectionService.isAuthenticated
        ? await client.getPins()
        : (await LibraryPinStorage.loadForUser(_connectionService.userId))
            .toList();
    final packageInfo = await PackageInfo.fromPlatform();

    return {
      'exportDate': DateTime.now().toIso8601String(),
      'appVersion': packageInfo.version,
      'dataVersion': _dataVersion,
      'schemaVersion': _dataVersion,
      'exportVersion': _dataVersion,
      'playlists': playlists.map((p) => p.toJson()).toList(),
      'stats': stats.map((s) => s.toJson()).toList(),
      'pinnedItems': pinnedItems,
      'hiddenServerPlaylistIds':
          _playlistService.hiddenServerPlaylistIds.toList(),
      'importedFromServer': _playlistService.importedFromServer,
    };
  }

  @visibleForTesting
  Future<ImportResult> importBackupData(
    Map<String, dynamic> data,
    ImportMode mode,
  ) async {
    try {
      await initialize();
      await _playlistService.loadPlaylists();

      if (!data.containsKey('playlists') || !data.containsKey('stats')) {
        return const ImportResult(
          success: false,
          error: 'Invalid backup file format',
        );
      }
      if ((data['dataVersion'] as int? ?? 1) > _dataVersion) {
        return const ImportResult(
          success: false,
          error: 'Backup was created with a newer app version',
        );
      }

      final playlists = (data['playlists'] as List)
          .map((p) => PlaylistModel.fromJson(p as Map<String, dynamic>))
          .toList();
      final stats = (data['stats'] as List)
          .map((s) => SongStats.fromJson(s as Map<String, dynamic>))
          .toList();
      final (importedPinnedItems, importedPinObjects) =
          _parsePins(data['pinnedItems'] as List? ?? const []);

      final hiddenIds = (data['hiddenServerPlaylistIds'] as List?)
              ?.cast<String>()
              .toSet() ??
          <String>{};
      final importedFromServer =
          (data['importedFromServer'] as Map<String, dynamic>?)
                  ?.map((k, v) => MapEntry(k, v as String)) ??
              <String, String>{};

      final librarySongs = await _loadLibrarySongs();
      final remapping = SongIdRemappingService();
      final remappedPlaylists =
          remapping.remapPlaylists(playlists, librarySongs);
      final remappedStats = remapping.remapStats(stats, librarySongs);

      final isReplace = mode == ImportMode.replace;
      final int playlistsImported;
      if (isReplace) {
        await _playlistService.replaceAllPlaylists(remappedPlaylists);
        playlistsImported = remappedPlaylists.length;
        await _statsDatabase.resetAllStats();
        await LibraryPinStorage.saveForUser(
          _connectionService.userId,
          importedPinnedItems,
        );
      } else {
        playlistsImported =
            await _playlistService.importPlaylists(remappedPlaylists);
        if (importedPinnedItems.isNotEmpty) {
          final existing =
              await LibraryPinStorage.loadForUser(_connectionService.userId);
          await LibraryPinStorage.saveForUser(
            _connectionService.userId,
            existing.union(importedPinnedItems),
          );
        }
      }

      if (remappedStats.isNotEmpty) {
        await _statsDatabase.saveAllStats(remappedStats);
      }

      await _playlistService.applyServerImportState(
        hiddenServerPlaylistIds: hiddenIds,
        importedFromServer: importedFromServer,
        replace: isReplace,
      );

      final client = _connectionService.apiClient;
      if (client != null && _connectionService.isAuthenticated) {
        final serverPins = await client.importPins(
          importedPinObjects,
          replace: isReplace,
        );
        final serverKeys = {
          for (final pin in serverPins)
            if (pin['type'] is String && pin['targetId'] is String)
              '${pin['type']}:${pin['targetId']}',
        };
        await LibraryPinStorage.saveForUser(
          _connectionService.userId,
          serverKeys,
        );
      }

      await _statsService.reloadFromDatabase();
      if (librarySongs.isNotEmpty) {
        await _statsService.remapStaleStatIdsFromLibrary(librarySongs);
      }
      await AccountStatsService().resyncBaselineAfterImport();

      _lastImportTime = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastImportKey, _lastImportTime!.toIso8601String());

      return ImportResult(
        success: true,
        playlistsImported: playlistsImported,
        statsImported: remappedStats.length,
      );
    } catch (e) {
      debugPrint('[ImportExportService] Import error: $e');
      return ImportResult(success: false, error: e.toString());
    }
  }

  (Set<String>, List<dynamic>) _parsePins(List<dynamic> rawPins) {
    final keys = <String>{};
    final objects = <dynamic>[];
    for (final raw in rawPins) {
      if (raw is String) {
        final sep = raw.indexOf(':');
        if (sep <= 0 || sep >= raw.length - 1) continue;
        keys.add(raw);
        objects.add(raw);
      } else if (raw is Map) {
        final pin = Map<String, dynamic>.from(raw);
        if (pin['type'] is! String || pin['targetId'] is! String) continue;
        keys.add('${pin['type']}:${pin['targetId']}');
        objects.add(pin);
      }
    }
    return (keys, objects);
  }

  Future<List<SongModel>> _loadLibrarySongs() async {
    try {
      return await LibraryRepository().getSongs();
    } catch (e) {
      debugPrint(
        '[ImportExportService] Local library load failed for remapping: $e',
      );
      try {
        if (_connectionService.apiClient != null) {
          return await _connectionService.libraryReadFacade.getSongs();
        }
      } catch (e2) {
        debugPrint(
          '[ImportExportService] Server library fetch failed for remapping: $e2',
        );
      }
      return [];
    }
  }
}
