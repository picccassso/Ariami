# What Ariami Desktop Is

## In one line

Ariami Desktop is the **GUI music streaming server** for Ariami. Its package
description in `ariami_desktop/pubspec.yaml` states its role:

```yaml
name: ariami_desktop
description: "Ariami Desktop - Music streaming server with GUI"
version: 5.5.0+17
```

The app runs the Ariami server on your computer and gives you a graphical
console to set it up, monitor activity, and administer users and library
settings. Playback happens in the Ariami client apps (mobile, web, desktop
player, or TV), which connect to this server over your local network or
Tailscale.

## Who it is for

Anyone who wants to self-host a local music library and stream it to their
devices through a native desktop app. It serves the same self-hosting role as
the headless `ariami_cli` server, paired with a graphical setup wizard, a
four-tab admin dashboard, a system-tray icon
(`ariami_desktop/lib/services/system_tray_service.dart`), and background
operation when the window is hidden.

Concretely, it fits someone who:

- Keeps a folder of music files (MP3, FLAC, M4A, Opus, and similar formats)
  on a Mac, Windows PC, or Linux machine.
- Leaves that computer running while listening from a phone, browser, or other
  client.
- Prefers a native window and tray icon over running a terminal daemon.

## What it does

Reading `ariami_desktop/lib/main.dart` and the screens under
`ariami_desktop/lib/screens/`, the app handles four core responsibilities:

1. **First-run setup wizard** (shown until
   `DesktopStateService.markSetupComplete()` runs in
   `ariami_desktop/lib/services/desktop_state_service.dart`):
   - `welcome_screen.dart`: introduction.
   - `tailscale_check_screen.dart`: optional check for a local Tailscale
     install for remote access.
   - `folder_selection_screen.dart`: native folder picker (`file_picker`).
   - `scanning_screen.dart`: runs the initial library scan via
     `AriamiHttpServer.libraryManager.scanMusicFolder(...)` (from
     `ariami_core`) and reports files scanned, albums, songs, and skipped
     files.
   - `owner_setup_screen.dart`: creates the first ("owner"/admin) account.
   - `connection_screen.dart`: starts the HTTP server and shows a QR code
     (`qr_flutter`) plus a one-time manual invite code for pairing a client.
2. **Admin dashboard** (`dashboard_screen.dart`, after setup): a four-tab
   console (Overview, Activity, Users, Server) covering status, library
   statistics, playlist suggestions, Spotify history import, live download and
   transcode activity, connected devices, user management, per-user library
   curation, network aliases, and server reset. See [FEATURES.md](FEATURES.md).
3. **In-process server engine.** The app embeds `AriamiHttpServer` from
   `ariami_core` (pinned by relative path in `ariami_desktop/pubspec.yaml`:
   `ariami_core: { path: ../ariami_core }`) directly in the Flutter process, so
   the server starts and stops with the app. It also serves the bundled Ariami
   Web player at `/play/` when web assets are present.
4. **Resident background operation.** Closing the window prompts you to either
   minimise to the system tray (keeping the server running) or quit completely
   (`ariami_desktop/lib/main.dart` and
   `ariami_desktop/lib/services/system_tray_service.dart`). On macOS, the app
   also prevents App Nap while the server is running
   (`ariami_desktop/macos/Runner/AppDelegate.swift`).

## How it relates to `ariami_core`

`ariami_desktop` is a thin GUI shell around `ariami_core`. The HTTP server
(`AriamiHttpServer`), library scanning and playlist detection, authentication
(`AuthService`), per-user library curation (`UserLibraryCurationStore`),
transcoding (`TranscodingService`), artwork processing (`ArtworkService`),
web player asset resolution (`WebPlayerAssetsResolver`), port fallback
(`ServerPortPolicy`), and reset logic (`ResetService`) live once in
`ariami_core`. Desktop-specific services under `ariami_desktop/lib/services/`
wire them up and expose them in the UI:

- `server_initialization_service.dart` configures the library cache, feature
  flags, transcoding and artwork services, web player assets, auth callbacks,
  and port fallback listener.
- `desktop_server_lifecycle_service.dart` resolves the network address (LAN
  or Tailscale) and launches the server.
- `desktop_state_service.dart` persists desktop settings via
  `shared_preferences` and resolves paths under the platform's application
  support directory.
- `desktop_download_limits_service.dart` applies per-platform download
  concurrency and queue limits (higher on macOS, and with higher per-user
  concurrency on Raspberry Pi 5).
- `desktop_transcode_slots_service.dart` persists an optional custom
  transcode-slot override.
- `desktop_tailscale_service.dart` detects a local Tailscale install and IP
  via the `tailscale` CLI or OS network interfaces.
- `dashboard_data_service.dart` and `dashboard_admin_api_service.dart` power
  the dashboard's live tables and owner-authenticated admin actions.
- `spotify_import_service.dart`, `desktop_reset_service.dart`,
  `autostart_service.dart`, `system_tray_service.dart`, and
  `update_check_service.dart` provide desktop workflows around the core server.

This mirrors `ariami_cli` for headless hosts (see the repository root
[README.md](../../README.md) and [GUIDE.md](../../GUIDE.md)): both are front
ends over the same `ariami_core` engine with different presentation layers.

## How it relates to client apps

Ariami Desktop pairs with Ariami client apps that handle playback:

- **Mobile pairing:** the connection screen
  (`ariami_desktop/lib/screens/connection_screen.dart`) renders a QR code with
  the server's addresses and a short-lived registration token
  (`AriamiHttpServer.getServerInfo(includeRegistrationToken: true)`), plus a
  manual invite code (`AriamiHttpServer.createInviteCode()`) for manual entry.
- **Browser playback:** when `ariami_web` assets are bundled (as in official
  releases) or built alongside the repo, the embedded server hosts the web
  player at `http://<host>:<port>/play/` and the Overview tab displays an
  **Open Web Player** button.
- **Account and device control:** kicking connected devices, creating or
  removing accounts, resetting passwords, and curating each user's visible
  library all happen from the desktop dashboard. See
  [FEATURES.md](FEATURES.md).

## Desktop platforms it builds for

Confirmed by the platform runner projects in this package:

| Platform | Evidence |
| --- | --- |
| **macOS** | `ariami_desktop/macos/Runner/`: `Info.plist`, `Release.entitlements`, `DebugProfile.entitlements`; bundle ID `com.example.ariamiDesktop` and app name `Ariami-Desktop` in `ariami_desktop/macos/Runner/Configs/AppInfo.xcconfig` |
| **Windows** | `ariami_desktop/windows/runner/`: `CMakeLists.txt`, `Runner.rc`, `resource.h`, `main.cpp` |
| **Linux** | `ariami_desktop/linux/runner/`: `CMakeLists.txt`, `main.cc`; top-level `ariami_desktop/linux/CMakeLists.txt` requires `gtk+-3.0` via `pkg_check_modules(GTK REQUIRED IMPORTED_TARGET gtk+-3.0)` |

Standard build commands:

```bash
cd ariami_desktop
flutter pub get
flutter run -d macos            # or linux / windows
flutter build macos --release   # or linux / windows
```

See [BUILDING.md](BUILDING.md) for prerequisites and platform details,
including the Rust-based Sonic transcoder library (required for macOS builds
and optional on Linux and Windows) and web player bundling.

## Version note

`ariami_desktop/pubspec.yaml` sets `version: 5.5.0+17`. Sibling packages
`ariami_core`, `ariami_cli`, and `ariami_web` carry `5.5.0`, and
`ariami_mobile` carries `5.5.0+17`. Every Ariami component shares one version
line.

The in-app "Update available" banner on the Overview tab
(`ariami_desktop/lib/widgets/dashboard/dashboard_overview_tab.dart`) displays
`kAriamiVersion` from `ariami_core/lib/app_version.dart` rather than the
`ariami_desktop/pubspec.yaml` version string. Both are currently `5.5.0`, and
both must be updated together on a version bump.
