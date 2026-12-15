# Testing Guide

## Running tests

From the package root:

```bash
cd ariami_core
dart test
```

Static analysis:

```bash
dart analyze
```

[`analysis_options.yaml`](../analysis_options.yaml) includes
`package:lints/recommended.yaml` and additionally enables `avoid_print`,
`prefer_single_quotes`, and `always_declare_return_types`.

Test-only dependencies, from [`pubspec.yaml`](../pubspec.yaml):
`test: ^1.31.1`, `stream_channel: ^2.1.4`, plus `lints: ^6.1.0` for analysis.

## Layout

`test/` mirrors `lib/`, plus a top-level `test/integration/` for
cross-service tests:

```
test/
├── credited_artist_splitter_test.dart
├── listening_event_outbox_test.dart
├── listening_event_tracker_test.dart
├── listening_stats_models_test.dart
├── listening_stats_store_test.dart
├── period_stats_overlay_test.dart
├── integration/
│   ├── download_benchmark_test.dart
│   ├── multi_user_stream_test.dart
│   ├── phase3_scanner_change_pipeline_test.dart
│   └── v2_sync_multi_user_test.dart
├── models/
│   ├── connect_models_test.dart
│   ├── lyrics_models_test.dart
│   ├── scan_diagnostics_test.dart
│   ├── server_origin_test.dart
│   └── sync_models_test.dart
├── services/
│   ├── artists/ (artist image store)
│   ├── artwork/ (artwork cache policy, image normalizer)
│   ├── auth_service_test.dart
│   ├── session_store_test.dart
│   ├── stream_tracker_test.dart
│   ├── catalog/ (catalog DB/migrations, repository, writer, song attributes)
│   ├── connect/ (hub, client integration, clear queue, remote playback)
│   ├── curation/ (user library curation store)
│   ├── discovery/ (discovery browser, responder, DNS wire)
│   ├── hidden/ (hidden item store)
│   ├── library/ (scanner, album grouping/art detection, change processor,
│   │             duplicate detector, lyrics, M3U parser, metadata cache/extractor,
│   │             natural path order, playlist decisions/classifier, upload paths, etc.)
│   ├── license/ (license file store, license key activator)
│   ├── pins/ (pinned item store)
│   ├── playlists/ (created playlist ID, edit store, image store)
│   ├── recommendations/ (Last.fm, MusicBrainz, seeds, recommendation service)
│   ├── reset/ (reset service)
│   ├── search/ (library search engine)
│   ├── server/ (connection manager, device names, download jobs, and
│   │           `http_server_*_test.dart` covering auth/users, avatars,
│   │           CLI-web auth, curation, hidden items, host controls, artist images,
│   │           library upload, license, listening/Wrapped, music discovery,
│   │           music-folder setup, owner bootstrap, pins, playlist suggestions,
│   │           port fallback, server-info, song attributes, and v2 endpoints)
│   ├── setup/ (music folder path helper)
│   ├── stats/ (Wrapped calculator, spotify reset, spotify_import/)
│   └── transcoding/ (transcode slots policy, cache policy)
└── utils/ (format, kick detector, mojibake repair, music voices, play-next position, tempo tracker)
```

## Testing an `AriamiHttpServer` in-process

[`test/services/server/http_server_test_support.dart`](../test/services/server/http_server_test_support.dart)
provides `startHttpTestServer(server, {advertisedIp, bindAddress})`, which
binds port `0` (an OS-assigned ephemeral port) directly rather than probing a
free port and racing another process for it — the doc comment notes this
exists specifically to avoid that race — and returns the actual bound port
via `server.getServerInfo()['port']`. The many `http_server_*_test.dart`
files under `test/services/server/` use this helper to exercise real routes
end-to-end against a live `AriamiHttpServer()` singleton instance.

Because `AriamiHttpServer`, `LibraryManager`, `AuthService`, and
`StreamTracker` are singletons, tests that touch them need to reset relevant
state between cases — `AuthService.resetForTesting()`, and
`AriamiHttpServer.initializeAuth(..., forceReinitialize: true)`, are the
mechanisms visible in `lifecycle_and_config_part.dart` for this. `LibraryManager`
similarly exposes `setLibraryForTesting(...)` to inject a `LibraryStructure`
directly.

## Integration tests

`test/integration/` covers behavior that spans multiple services rather than
one unit:

- **`multi_user_stream_test.dart`** — concurrent streaming across multiple
  authenticated users (`UserStore`, `SessionStore`, `ConnectionManager`,
  `StreamTracker` together).
- **`phase3_scanner_change_pipeline_test.dart`** — the full scan →
  catalog-write → incremental-change pipeline, using a real
  `CatalogDatabase`/`CatalogRepository` with feature flags enabled.
- **`v2_sync_multi_user_test.dart`** — the `/api/v2/*` sync routes against a
  live `AriamiHttpServer`, using `http_server_test_support.dart`.
- **`download_benchmark_test.dart`** — download-path performance/behavior
  under load.

## What to check before changing shared behavior

Because every consuming app (`ariami_cli`, `ariami_desktop`, `ariami_mobile`,
`ariami_web`) depends on the exact same singleton services, a behavior change
in `ariami_core` affects every host at once. When editing:

- **Playlist detection** — read [`../PLAYLIST_DETECTION.md`](../PLAYLIST_DETECTION.md)
  first; the auto-import/suggestion thresholds it documents are covered by
  `test/services/library/library_scanner_auto_import_test.dart`,
  `library_scanner_approved_playlist_test.dart`,
  `library_scanner_playlist_test.dart`, and `playlist_folder_classifier_test.dart`.
- **Catalog schema** — any change to
  [`catalog_migrations.dart`](../lib/services/catalog/catalog_migrations.dart)
  must be additive/forward-only (see `CatalogMigrations.currentVersion`) and
  covered by `test/services/catalog/catalog_database_test.dart`.
- **Listening stats rollups** — bump
  `ListeningStatsStore.rollupSchemaVersion` when changing derivation logic so
  existing databases rebuild their rollups on next open; see
  `test/listening_stats_store_test.dart` and
  `test/credited_artist_splitter_test.dart`.
- **HTTP routes** — new routes should be added to the appropriate
  `_registerXxxRoutes` method in
  [`router_registration_part.dart`](../lib/services/server/http_server_parts/router_registration_part.dart)
  and reflected in [`API_REFERENCE.md`](API_REFERENCE.md).
