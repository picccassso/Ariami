import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import '../../models/auth_models.dart';
import '../../utils/atomic_file_write.dart';
import '../../utils/secure_file_permissions.dart';

/// Stores and persists user accounts to JSON file.
/// Uses in-memory maps for O(1) lookups, with atomic writes to disk.
class UserStore {
  final Map<String, User> _users = {};

  /// Map of lowercase username → userId for case-insensitive username lookups
  final Map<String, String> _usernameIndex = {};

  String? _filePath;

  bool _initialized = false;

  /// Serialize persist operations to avoid temp-file rename collisions
  Future<void> _persistQueue = Future.value();

  /// Initialize the store by loading users from the JSON file.
  Future<void> initialize(String filePath) async {
    if (_initialized) return;

    _filePath = filePath;
    final file = File(filePath);
    final backupFile = File('$filePath.bak');
    final fileExists = await file.exists();
    final backupExists = await backupFile.exists();

    if (fileExists || backupExists) {
      await SecureFilePermissions.restrictDirectory(file.parent.path);
      if (fileExists) await SecureFilePermissions.restrictFile(filePath);
      if (backupExists) {
        await SecureFilePermissions.restrictFile(backupFile.path);
      }

      final content = await readFileWithBackupFallback(
        filePath,
        validate: (raw) => _parseUsers(raw) != null,
        ownerOnly: true,
      );
      if (content == null) {
        throw CorruptUserStoreException(filePath);
      }

      for (final user in _parseUsers(content)!) {
        _users[user.userId] = user;
        _usernameIndex[user.username.toLowerCase()] = user.userId;
      }
    }

    _initialized = true;
  }

  List<User>? _parseUsers(String content) {
    if (content.trim().isEmpty) return null;
    try {
      final jsonData = jsonDecode(content);
      if (jsonData is! Map<String, dynamic>) return null;
      final usersList = jsonData['users'];
      if (usersList is! List<dynamic>) return null;
      return usersList
          .map((e) => User.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return null;
    }
  }

  /// Create a new user with the given username and password hash.
  /// Throws if username already exists.
  /// Returns the created User.
  Future<User> createUser(String username, String passwordHash) async {
    _ensureInitialized();

    if (_usernameIndex.containsKey(username.toLowerCase())) {
      throw UserExistsException(username);
    }

    final userId = _generateUserId();
    final now = DateTime.now().toUtc().toIso8601String();

    final user = User(
      userId: userId,
      username: username,
      passwordHash: passwordHash,
      createdAt: now,
    );

    _users[userId] = user;
    _usernameIndex[username.toLowerCase()] = userId;

    await _persist();
    return user;
  }

  User? getUserById(String userId) {
    _ensureInitialized();
    return _users[userId];
  }

  /// Get a user by their username (case-insensitive).
  /// Returns null if not found.
  User? getUserByUsername(String username) {
    _ensureInitialized();
    final userId = _usernameIndex[username.toLowerCase()];
    if (userId == null) return null;
    return _users[userId];
  }

  /// Check if any users exist in the store.
  /// Used to determine legacy mode vs auth-required mode.
  bool hasUsers() {
    _ensureInitialized();
    return _users.isNotEmpty;
  }

  int get userCount {
    _ensureInitialized();
    return _users.length;
  }

  List<User> getUsers() {
    _ensureInitialized();
    return _users.values.toList()
      ..sort((a, b) {
        final createdCompare = a.createdAt.compareTo(b.createdAt);
        if (createdCompare != 0) return createdCompare;
        return a.userId.compareTo(b.userId);
      });
  }

  /// Resolve the admin user as the earliest created account.
  /// This preserves backward compatibility with existing users.json data.
  String? getAdminUserId() {
    _ensureInitialized();
    final users = getUsers();
    if (users.isEmpty) return null;

    return users.first.userId;
  }

  bool isAdminUser(String userId) {
    _ensureInitialized();
    final adminUserId = getAdminUserId();
    return adminUserId != null && adminUserId == userId;
  }

  Future<User?> updatePasswordHash(String userId, String passwordHash) async {
    _ensureInitialized();

    final existingUser = _users[userId];
    if (existingUser == null) return null;

    final updatedUser = User(
      userId: existingUser.userId,
      username: existingUser.username,
      passwordHash: passwordHash,
      createdAt: existingUser.createdAt,
    );

    _users[userId] = updatedUser;
    await _persist();
    return updatedUser;
  }

  Future<User?> deleteUser(String userId) async {
    _ensureInitialized();

    final existingUser = _users.remove(userId);
    if (existingUser == null) return null;

    _usernameIndex.remove(existingUser.username.toLowerCase());
    await _persist();
    return existingUser;
  }

  Future<void> _persist() async {
    if (_filePath == null) return;

    _persistQueue = _persistQueue.catchError((_) {}).then((_) async {
      final file = File(_filePath!);

      // Ensure directory exists, readable by the owner only (auth data).
      final dir = file.parent;
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      await SecureFilePermissions.restrictDirectory(dir.path);

      final data = {
        'users': _users.values.map((u) => u.toJson()).toList(),
        'lastModified': DateTime.now().toUtc().toIso8601String(),
      };

      final jsonString = const JsonEncoder.withIndent('  ').convert(data);

      await writeFileAtomically(
        _filePath!,
        jsonString,
        flush: true,
        ownerOnly: true,
        keepBackup: true,
      );
    });

    return _persistQueue;
  }

  /// Generate a unique user ID using timestamp and random hash.
  String _generateUserId() {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final random = DateTime.now().microsecondsSinceEpoch.toString();
    final hash = sha256.convert(utf8.encode('$timestamp-$random')).toString();
    return 'user_${hash.substring(0, 16)}';
  }

  void _ensureInitialized() {
    if (!_initialized) {
      throw StateError('UserStore not initialized. Call initialize() first.');
    }
  }

  /// Testing-only helper to clear in-memory singleton state between test runs.
  void resetForTesting() {
    _users.clear();
    _usernameIndex.clear();
    _filePath = null;
    _initialized = false;
    _persistQueue = Future.value();
  }
}

class UserExistsException implements Exception {
  final String username;
  UserExistsException(this.username);

  @override
  String toString() => 'User with username "$username" already exists';
}

class CorruptUserStoreException implements Exception {
  final String filePath;
  final String message;

  CorruptUserStoreException(this.filePath, [String? message])
      : message = message ??
            'User store at "$filePath" is corrupt and no valid backup was found. '
                'Refusing to start in unauthenticated mode; restore from a backup '
                'or remove the corrupt file explicitly to reset accounts.';

  @override
  String toString() => 'CorruptUserStoreException: $message';
}
