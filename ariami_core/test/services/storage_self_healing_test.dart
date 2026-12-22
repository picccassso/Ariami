import 'dart:convert';
import 'dart:io';

import 'package:ariami_core/models/feature_flags.dart';
import 'package:ariami_core/services/auth/session_store.dart';
import 'package:ariami_core/services/auth/user_store.dart';
import 'package:ariami_core/services/catalog/catalog_database.dart';
import 'package:ariami_core/services/common/sqlite_store.dart';
import 'package:ariami_core/services/library/metadata_cache.dart';
import 'package:ariami_core/services/server/http_server.dart';
import 'package:ariami_core/services/stats/listening_stats_store.dart';
import 'package:ariami_core/utils/atomic_file_write.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'server/http_server_test_support.dart';

class _TestSqliteStore extends SqliteStore {
  _TestSqliteStore({required super.databasePath}) : super(storeName: 'TestStore');

  @override
  void createSchema(Database database) {
    database.execute(
      'CREATE TABLE IF NOT EXISTS items (id TEXT PRIMARY KEY, value TEXT NOT NULL);',
    );
  }

  void put(String id, String value) {
    db.execute(
      'INSERT OR REPLACE INTO items (id, value) VALUES (?, ?);',
      <Object?>[id, value],
    );
  }

  String? get(String id) {
    final rows = db.select('SELECT value FROM items WHERE id = ?;', <Object?>[id]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ariami_storage_heal_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('atomic_file_write', () {
    test('writeFileAtomically keeps backup and readFileWithBackupFallback recovers',
        () async {
      final path = '${tempDir.path}/config.json';
      await writeFileAtomically(path, '{"v":1}', keepBackup: true);
      expect(await File('$path.bak').exists(), isFalse);

      await writeFileAtomically(path, '{"v":2}', keepBackup: true);
      expect(await File(path).readAsString(), '{"v":2}');
      expect(await File('$path.bak').readAsString(), '{"v":1}');

      // Corrupt primary; fallback should quarantine it and restore from .bak.
      await File(path).writeAsString('{broken');
      final recovered = await readFileWithBackupFallback(
        path,
        validate: (raw) {
          try {
            return jsonDecode(raw) is Map<String, dynamic>;
          } catch (_) {
            return false;
          }
        },
      );

      expect(recovered, '{"v":1}');
      expect(await File(path).readAsString(), '{"v":1}');
      final quarantined = tempDir
          .listSync()
          .where((e) => e.path.contains('config.json.corrupt.'))
          .toList();
      expect(quarantined, hasLength(1));
      expect(await File(quarantined.first.path).readAsString(), '{broken');
    });

    test('readFileWithBackupFallback leaves corrupt primary intact without valid backup',
        () async {
      final path = '${tempDir.path}/only_primary.json';
      await File(path).writeAsString('{broken');

      final content = await readFileWithBackupFallback(
        path,
        validate: (raw) {
          try {
            return jsonDecode(raw) is Map<String, dynamic>;
          } catch (_) {
            return false;
          }
        },
      );

      expect(content, isNull);
      expect(await File(path).exists(), isTrue);
      expect(await File(path).readAsString(), '{broken');
    });

    test('quarantineFile moves primary and existing sidecars', () async {
      final dbPath = '${tempDir.path}/sample.db';
      await File(dbPath).writeAsString('main');
      await File('$dbPath-wal').writeAsString('wal');
      await File('$dbPath-shm').writeAsString('shm');

      final quarantined = await quarantineFile(
        dbPath,
        sidecarSuffixes: const ['-wal', '-shm', '-journal'],
      );

      expect(quarantined, isNotNull);
      expect(await File(dbPath).exists(), isFalse);
      expect(await File('$dbPath-wal').exists(), isFalse);
      expect(await File('$dbPath-shm').exists(), isFalse);
      expect(await File(quarantined!).readAsString(), 'main');

      final stamp = quarantined.substring('$dbPath.'.length);
      expect(await File('$dbPath-wal.$stamp').readAsString(), 'wal');
      expect(await File('$dbPath-shm.$stamp').readAsString(), 'shm');
    });
  });

  group('UserStore self-healing', () {
    test('recovers users from .bak when users.json is corrupted', () async {
      final usersPath = '${tempDir.path}/users.json';
      final store = UserStore();
      await store.initialize(usersPath);
      await store.createUser('alice', 'hash1');
      await store.createUser('bob', 'hash2');

      // Corrupt primary after .bak was written on the second persist.
      await File(usersPath).writeAsString('truncated{{{');

      final recovered = UserStore();
      await recovered.initialize(usersPath);

      expect(recovered.hasUsers(), isTrue);
      expect(recovered.getUserByUsername('alice'), isNotNull);
      expect(
        tempDir.listSync().any((e) => e.path.contains('users.json.corrupt.')),
        isTrue,
      );
    });

    test('fails closed with CorruptUserStoreException when unrecoverable',
        () async {
      final usersPath = '${tempDir.path}/users.json';
      await File(usersPath).writeAsString('corrupt-without-backup');

      final store = UserStore();
      await expectLater(
        () => store.initialize(usersPath),
        throwsA(isA<CorruptUserStoreException>()),
      );

      expect(await File(usersPath).readAsString(), 'corrupt-without-backup');
      expect(() => store.hasUsers(), throwsStateError);
    });
  });

  group('SessionStore self-healing', () {
    test('recovers from .bak and quarantines when both primary and backup are corrupt',
        () async {
      final sessionsPath = '${tempDir.path}/sessions.json';
      final store = SessionStore();
      await store.initialize(sessionsPath);
      final s1 = await store.createSession('u1', 'd1', 'Phone');
      await store.createSession('u2', 'd2', 'Laptop');
      store.dispose();

      // Corrupt primary; should recover s1 from .bak.
      await File(sessionsPath).writeAsString('corrupt');
      final recovered = SessionStore();
      await recovered.initialize(sessionsPath);
      expect(recovered.getSession(s1.sessionToken), isNotNull);
      recovered.dispose();

      // Corrupt both primary and backup; should quarantine and start clean.
      await File(sessionsPath).writeAsString('corrupt-1');
      await File('$sessionsPath.bak').writeAsString('corrupt-2');
      final clean = SessionStore();
      await clean.initialize(sessionsPath);
      expect(clean.sessionCount, 0);
      expect(await File(sessionsPath).exists(), isFalse);
      clean.dispose();
    });
  });

  group('SQLite self-healing', () {
    test('CatalogDatabase quarantines corrupt DB and recreates clean schema',
        () async {
      final dbPath = '${tempDir.path}/catalog.db';
      await File(dbPath).writeAsBytes(utf8.encode('not-a-sqlite-file'));
      await File('$dbPath-shm').writeAsString('stale-shm');

      final catalog = CatalogDatabase(databasePath: dbPath);
      catalog.initialize();
      addTearDown(catalog.close);

      expect(catalog.isInitialized, isTrue);
      expect(catalog.wasRecoveredFromCorruption, isTrue);
      expect(
        catalog.database.select('PRAGMA quick_check(1);').first.values.first,
        'ok',
      );
      expect(
        tempDir.listSync().any((e) => e.path.contains('catalog.db.corrupt.')),
        isTrue,
      );
      final quarantinedShm = tempDir
          .listSync()
          .where((e) => e.path.contains('catalog.db-shm.corrupt.'))
          .toList();
      expect(quarantinedShm, hasLength(1));
      expect(
        await File(quarantinedShm.first.path).readAsString(),
        'stale-shm',
      );
    });

    test('SqliteStore restores from .bak on primary corruption', () async {
      final dbPath = '${tempDir.path}/durable.db';
      final store = _TestSqliteStore(databasePath: dbPath);
      store.initialize();
      store.put('k1', 'important-user-data');
      store.close();

      // Reopen cleanly once so .bak captures the committed row.
      final refresh = _TestSqliteStore(databasePath: dbPath);
      refresh.initialize();
      refresh.close();
      expect(await File('$dbPath.bak').exists(), isTrue);

      // Corrupt the primary database file.
      await File(dbPath).writeAsBytes(List<int>.filled(4096, 0xFF));

      final recovered = _TestSqliteStore(databasePath: dbPath);
      recovered.initialize();
      addTearDown(recovered.close);

      expect(recovered.get('k1'), 'important-user-data');
      expect(
        tempDir.listSync().any((e) => e.path.contains('durable.db.corrupt.')),
        isTrue,
      );
    });

    test('ListeningStatsStore recreates cleanly when corrupt with no backup',
        () async {
      final dbPath = '${tempDir.path}/listening_stats.db';
      await File(dbPath).writeAsString('corrupt-stats-db');

      final store = ListeningStatsStore(databasePath: dbPath);
      store.initialize();
      addTearDown(store.close);

      expect(store.isInitialized, isTrue);
      expect(store.getSummary('user-1').totalPlays, 0);
      expect(
        tempDir
            .listSync()
            .any((e) => e.path.contains('listening_stats.db.corrupt.')),
        isTrue,
      );
    });
  });

  group('MetadataCache self-healing', () {
    test('quarantines corrupt cache JSON on load', () async {
      final cachePath = '${tempDir.path}/metadata_cache.json';
      await File(cachePath).writeAsString('{truncated json');

      final cache = MetadataCache(cachePath);
      expect(await cache.load(), isFalse);
      expect(await File(cachePath).exists(), isFalse);
      expect(
        tempDir
            .listSync()
            .any((e) => e.path.contains('metadata_cache.json.corrupt.')),
        isTrue,
      );
    });

    test('load and SessionStore.initialize survive read-only quarantine errors',
        () async {
      final roDir = await Directory('${tempDir.path}/readonly').create();
      final cachePath = '${roDir.path}/metadata_cache.json';
      final sessionsPath = '${roDir.path}/sessions.json';
      await File(cachePath).writeAsString('{broken');
      await File(sessionsPath).writeAsString('{broken');
      addTearDown(() async {
        await Process.run('chmod', ['755', roDir.path]);
      });
      await Process.run('chmod', ['555', roDir.path]);

      final cache = MetadataCache(cachePath);
      expect(await cache.load(), isFalse);

      final sessions = SessionStore();
      await sessions.initialize(sessionsPath);
      expect(sessions.sessionCount, 0);
      sessions.dispose();
    }, onPlatform: const {'windows': Skip('POSIX chmod permissions test')});
  });

  group('/api/ping health fields', () {
    test('reports healthy, catalogReady, and degradedStores', () async {
      final server = AriamiHttpServer();
      await server.stop();
      server.libraryManager.clear();

      // Make pinned_items.db a directory so PinnedItemStore.initialize() fails
      // and gets recorded in degradedStores without blocking startup.
      await Directory('${tempDir.path}/pinned_items.db').create();

      server.libraryManager.setCachePath('${tempDir.path}/metadata_cache.json');
      server.setFeatureFlags(const AriamiFeatureFlags(enableV2Api: true));
      await server.initializeAuth(
        usersFilePath: '${tempDir.path}/users.json',
        sessionsFilePath: '${tempDir.path}/sessions.json',
        forceReinitialize: true,
      );

      final port = await startHttpTestServer(server);
      final client = HttpClient();
      addTearDown(() async {
        client.close(force: true);
        await server.stop();
        server.setFeatureFlags(const AriamiFeatureFlags());
        server.libraryManager.clear();
      });

      Future<Map<String, dynamic>> ping() async {
        final req =
            await client.getUrl(Uri.parse('http://127.0.0.1:$port/api/ping'));
        final res = await req.close();
        expect(res.statusCode, 200);
        return jsonDecode(await utf8.decoder.bind(res).join())
            as Map<String, dynamic>;
      }

      final healthy = await ping();
      expect(healthy['status'], 'ok');
      expect(healthy['healthy'], isTrue);
      expect(healthy['catalogReady'], isTrue);
      expect(healthy['degradedStores'], contains('pinned_items'));

      // Simulate catalog DB becoming unavailable while enableV2Api is true:
      server.libraryManager
          .setCachePath('/dev/null/ariami-invalid/metadata_cache.json');
      final unhealthy = await ping();
      expect(unhealthy['status'], 'ok');
      expect(unhealthy['healthy'], isFalse);
      expect(unhealthy['catalogReady'], isFalse);
      expect(unhealthy['degradedStores'], contains('pinned_items'));
    });
  });
}
