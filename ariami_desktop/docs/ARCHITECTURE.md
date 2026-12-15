# Architecture: How the GUI Drives `ariami_core`

`ariami_desktop` is a Flutter desktop app that instantiates and controls
`AriamiHttpServer`. The HTTP server, library scanner, authentication service,
library curation store, transcoding engine, and artwork pipeline all live in
the sibling `ariami_core` package (`ariami_desktop/pubspec.yaml`:
`ariami_core: { path: ../ariami_core }`). The server runs **in the same Dart
process as the Flutter UI**, so its lifetime is tied directly to the app.

## Layering

```
┌─────────────────────────────────────────────────────────────┐
│ Flutter UI (screens/, widgets/, onboarding/)                │
│   - setup wizard, four-tab dashboard, curation picker,      │
│     dialogs                                                 │
└───────────────┬─────────────────────────────────────────────┘
                │ calls
┌───────────────▼─────────────────────────────────────────────┐
│ Desktop services (lib/services/)                            │
│   - desktop_state_service.dart           (prefs & paths)    │
│   - server_initialization_service.dart   (wires core)       │
│   - desktop_server_lifecycle_service.dart (network & start) │
│   - desktop_download_limits_service.dart (per-OS limits)    │
│   - desktop_transcode_slots_service.dart (slot override)    │
│   - desktop_tailscale_service.dart       (CLI & interfaces) │
│   - desktop_reset_service.dart           (reset plans)      │
│   - dashboard_data_service.dart          (read snapshots)   │
│   - dashboard_admin_api_service.dart     (HTTP admin calls) │
│   - spotify_import_service.dart          (export & upload)  │
│   - autostart_service.dart, system_tray_service.dart,       │
│     update_check_service.dart                               │
└───────────────┬─────────────────────────────────────────────┘
                │ uses
┌───────────────▼─────────────────────────────────────────────┐
│ ariami_core (../ariami_core)                                │
│   - AriamiHttpServer (http_server.dart + parts)             │
│   - LibraryManager / FileScanner / PlaylistDecisionStore    │
│   - AuthService / UserStore / SessionStore                  │
│   - UserLibraryCurationStore                                │
│   - TranscodingService / ArtworkService                     │
│   - WebPlayerAssetsResolver                                 │
│   - ServerPortPolicy, TranscodeSlotsPolicy, ResetService    │
└─────────────────────────────────────────────────────────────┘
```

## What the desktop layer adds

Everything under `ariami_desktop/lib/services/` handles desktop-host concerns
so `ariami_core` stays host-agnostic (the same engine backs `ariami_cli`; see
the repository root [GUIDE.md](../../GUIDE.md)):

- **Storage locations.** `DesktopStateService`
  (`lib/services/desktop_state_service.dart`) manages `shared_preferences` and
  resolves concrete paths inside `path_provider`'s application support
  directory: `users.json`, `sessions.json`, `catalog.db`,
  `user_library_curation.db` (via `ServerDataLayout`), `metadata_cache.json`,
  `artwork_cache/`, and `transcoded_cache/`. `LibraryManager` also stores
  `playlist_decisions.json` alongside `metadata_cache.json`.
- **Network address discovery.** `DesktopTailscaleService`
  (`lib/services/desktop_tailscale_service.dart`) queries the local
  `tailscale` CLI and scans OS network interfaces for LAN and Tailscale IPv4
  addresses.
- **Startup orchestration.** `ServerInitializationService`
  (`lib/services/server_initialization_service.dart`) and
  `DesktopServerLifecycleService`
  (`lib/services/desktop_server_lifecycle_service.dart`) run the core setup
  sequence in a single consistent order: feature flags, library cache path,
  transcoding service (4096 MB cache limit, bundled Sonic library path) and
  artwork service (256 MB cache limit), auth initialization (including
  persisted TV account picker and LAN/Tailscale alias callbacks), per-platform
  download limits, web player asset discovery (`WebPlayerAssetsResolver`), and
  HTTP binding with port fallback.
- **Read snapshots vs. admin writes.** `DashboardDataService`
  (`lib/services/dashboard_data_service.dart`) reads non-mutating dashboard
  views in-process (registered users and their curation summaries, connected
  clients, active download/transcode rows, owner Spotify import status, and
  pending playlist suggestions) so viewing the dashboard never prompts for
  owner credentials.
- **Desktop shell integration.** System tray behaviour
  (`lib/services/system_tray_service.dart`), window-close interception
  (`lib/main.dart`), launch-at-login (`lib/services/autostart_service.dart`),
  and GitHub release update checks (`lib/services/update_check_service.dart`).

### macOS native channels

Two Swift files under `ariami_desktop/macos/Runner/` handle macOS-specific
lifecycle integration:

- `AppDelegate.swift` exposes the `ariami_desktop/dock` method channel for
  hiding/showing the Dock icon when minimised to the menu bar, preventing
  macOS App Nap while the server is active (`preventAppNap` / `allowAppNap`),
  and routing macOS Quit events cleanly through `SystemTrayService.quitApp()`.
  It also ignores `SIGPIPE` to avoid crashes when launched from Finder.
- `MainFlutterWindow.swift` implements the `launch_at_startup` method channel
  natively using `SMAppService` on macOS 13+ with a per-user LaunchAgent
  fallback (`~/Library/LaunchAgents/com.example.ariamiDesktop.launcher.plist`)
  on macOS 12.

## The dashboard talks to its own embedded server over HTTP

Owner-authenticated mutations (kick device, create user, change password,
delete user, read/save per-user library curation, and Spotify stats upload or
removal) go through `DashboardAdminApiService`
(`lib/services/dashboard_admin_api_service.dart`). That service sends real
HTTP requests via `dart:io`'s `HttpClient` to the embedded server's REST API
at `http://<advertised-ip>:<port>`:

- `/api/auth/login` and `/api/me` (owner sign-in and 20-second session
  heartbeat)
- `/api/admin/kick-client`, `/api/admin/create-user`,
  `/api/admin/change-password`, `/api/admin/delete-user`
- `/api/admin/users/:userId/curation`, `/api/admin/curation/catalog`,
  `/api/admin/curation/songs`
- `/api/v2/listening/events`, `/api/v2/listening/reset`

The dashboard authenticates with a bearer session token from `/api/auth/login`
and registers a dedicated device identity
(`DashboardClientIds.dashboardAdminDeviceId` and `dashboardAdminDeviceName` in
`lib/models/connected_client_row.dart`) so it is clearly labelled in
connected-device lists and excluded from per-user playback device counts.

## Bundled web player assets

During server start, `ServerInitializationService._configureWebPlayerAssets()`
calls `WebPlayerAssetsResolver().resolve(...)` from `ariami_core`. It looks
for `index.html` in the `ARIAMI_WEB_PLAYER_DIR` environment override first,
then in standard bundle and development locations (`web_player/` next to the
executable or inside `Contents/Resources/web_player` on macOS, or sibling
`../ariami_web/build/web`). When found, `AriamiHttpServer` mounts the web
player at `/play/` and reports `webPlayerEnabled: true` so the Overview tab
shows **Open Web Player**.

## Feature flags

`lib/utils/feature_flags_loader.dart` reads `AriamiFeatureFlags` from process
environment variables at launch and validates startup invariants. Each flag
accepts `1`, `true`, `yes`, or `on` (case-insensitive) and falls back to its
default when unset:

| Variable | Default |
| --- | --- |
| `ARIAMI_ENABLE_V2_API` | on |
| `ARIAMI_ENABLE_CATALOG_WRITE` | off |
| `ARIAMI_ENABLE_CATALOG_READ` | off |
| `ARIAMI_ENABLE_ARTWORK_PRECOMPUTE` | off |
| `ARIAMI_ENABLE_DOWNLOAD_JOBS` | on |
| `ARIAMI_ENABLE_API_SCOPED_AUTH_FOR_CLI_WEB` | on |
| `ARIAMI_ENABLE_CONNECT_PROTOCOL_V3` | on |

`enableDownloadJobs` requires `enableV2Api`
(`validateFeatureFlagInvariantsOrThrow`); violating this causes
`ServerInitializationService.configureLibraryCacheAndFeatureFlags()` to throw
a `StateError` on startup. The same method also throws if `enableV2Api` is on
and the catalogue repository cannot be initialised.
