import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../utils/image_decode.dart';

class ProfileImageService extends ChangeNotifier {
  static final ProfileImageService _instance = ProfileImageService._internal();
  factory ProfileImageService() => _instance;
  ProfileImageService._internal();

  static const String _profileImageFileName = 'profile_image';

  String? _imagePath;
  bool _initialized = false;
  ImageProvider? _cachedProvider;

  String? get imagePath => _imagePath;
  bool get hasImage => _imagePath != null && File(_imagePath!).existsSync();

  ImageProvider? get imageProvider {
    if (_imagePath == null) return null;
    final file = File(_imagePath!);
    if (!file.existsSync()) {
      _imagePath = null;
      _cachedProvider = null;
      return null;
    }
    return _cachedProvider ??= avatarImage(FileImage(file));
  }

  void _setImagePath(String? imagePath) {
    _cachedProvider?.evict();
    _imagePath = imagePath;
    _cachedProvider =
        imagePath != null ? avatarImage(FileImage(File(imagePath))) : null;
    if (_cachedProvider != null) {
      _cachedProvider!.evict();
      _precache(_cachedProvider!);
    }
  }

  void _precache(ImageProvider provider) {
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (_, __) => stream.removeListener(listener),
      onError: (_, __) => stream.removeListener(listener),
    );
    stream.addListener(listener);
  }

  Future<Directory> _profileDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    return Directory('${appDir.path}/profile');
  }

  Future<List<File>> _profileFiles(Directory dir) async {
    if (!await dir.exists()) return const [];
    final entries = await dir.list().toList();
    return [
      for (final entity in entries)
        if (entity is File &&
            path.basenameWithoutExtension(entity.path) == _profileImageFileName)
          entity,
    ];
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    final files = await _profileFiles(await _profileDir());
    if (files.isNotEmpty) {
      _setImagePath(files.first.path);
      notifyListeners();
    }
  }

  Future<void> setImageBytes(List<int> bytes, {required String extension}) async {
    final dir = await _profileDir();
    if (!await dir.exists()) await dir.create(recursive: true);
    for (final file in await _profileFiles(dir)) {
      await file.delete();
    }

    final destPath = '${dir.path}/$_profileImageFileName.$extension';
    await File(destPath).writeAsBytes(bytes, flush: true);
    _setImagePath(destPath);
    notifyListeners();
  }

  Future<void> removeImage() async {
    if (_imagePath == null) return;
    final file = File(_imagePath!);
    if (await file.exists()) await file.delete();
    _setImagePath(null);
    notifyListeners();
  }

  Future<void> clear() async {
    final dir = await _profileDir();
    if (await dir.exists()) await dir.delete(recursive: true);
    _imagePath = null;
    _cachedProvider = null;
    _initialized = false;
    notifyListeners();
  }
}
