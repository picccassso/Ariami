# What is Ariami Web?

Ariami Web is the browser streaming player for a self-hosted Ariami music server. It is a Flutter Web app (`ariami_web`) bundled alongside Ariami CLI, Docker, and Desktop servers and served directly from the server at `/play/`. Any device with a modern web browser on your LAN, Tailscale network, or HTTPS reverse proxy can open `/play/`, sign in, and stream your library without installing a native client.

Every claim in this guide points to its source file under `ariami_web/` (or `ariami_core/` where server hosting lives) so you can verify it against the code.

## Who it's for

Ariami Web is built for anyone running an Ariami server who wants quick browser access to their library: on a work laptop where you cannot install apps, on a shared computer, or as a lightweight installable web app. Accounts, playlists, library metadata, and listening history stay on your Ariami server, while the browser caches catalog snapshots and artwork thumbnails locally in IndexedDB for fast reloads.

## How it is hosted and how it connects

An Ariami server looks for compiled web player files on startup using `WebPlayerAssetsResolver` (`ariami_core/lib/services/server/web_player_assets_resolver.dart`). When it finds a directory containing `index.html`, it mounts the player at `/play/` (`ariami_core/lib/services/server/http_server_parts/websocket_and_static_part.dart`):

- Visiting `/play` redirects to `/play/` (preserving query parameters).
- Navigating directly to nested paths under `/play/` falls back to `index.html` for single-page routing, while missing files with extensions return `404`.
- On servers without a separate CLI admin dashboard at `/`, visiting `/` redirects straight to `/play/`.
- Static web player routes bypass the API auth middleware so the login screen can always load (`ariami_core/lib/services/server/http_server_parts/middleware_and_metrics_part.dart`).

When the page loads in the browser, `createWebPlayerHost()` (`lib/web_host/web_player_host.dart`) resolves the server origin automatically through `resolveWebSameOriginUri()` (`lib/web_host/web_platform_actions.dart`):

1. If built with `--dart-define=ARIAMI_DEV_API_ORIGIN=<url>` (for local development), it connects to that origin.
2. Otherwise, it uses the browser's current `scheme://host:port` (same origin).

`PlayerRoot` (`lib/player/screens/player_root.dart`) then calls `ConnectionController.connectSameOrigin()` (`lib/player/services/connection_controller.dart`), which:

1. Probes `/api/server-info` to read the server name, version, and whether authentication is required.
2. Checks `SharedPreferences` (`localStorage` on web, via `PrefsSessionTokenStore` in `lib/player/services/player_host.dart`) for an existing session token keyed by the server's stable ID.
3. Validates that token against `/api/v2/playlists?limit=1` and registers the browser via `/api/connect` using a persistent `web_client_<uuid>` device ID and an auto-detected name such as `Chrome on macOS` (`detectWebDeviceName()` in `lib/web_host/web_platform_actions.dart`).
4. If no valid session exists and auth is enabled, it shows `SignInView` (`lib/player/screens/sign_in_view.dart`). If the account is active on another device with single-session enforcement, `SignInView` offers a one-click **"Sign in here anyway (take over)"** confirmation.

Because hosted web sessions are bound to their serving origin (`isSameOriginWeb == true`), signing out returns to `SignInView` for that same server and hides the remote server switcher (`canChooseDifferentServer == false`). The package also includes `ConnectView` (`lib/player/screens/connect_view.dart`) and `RegisterView` (`lib/player/screens/register_view.dart`) for standalone non-same-origin flows with manual server entry and 8-character invite codes.

## What it does

- **Streams music directly in the browser** via `just_audio` over authenticated short-lived stream tickets (`/api/stream-ticket` -> `/api/stream/{id}`), with High (original), Medium, and Low quality options and automatic M4A transcode fallback when the browser cannot decode the original format (`lib/player/services/audio_controller/audio_controller_local_playback.dart`).
- **Shapes and visualizes audio in real time** using a Web Audio API graph (`web/ariami_web_audio.js`) that provides a 5-band peaking equalizer and an 11-band stereo level meter driving a GLSL fragment-shader visualizer (`shaders/music_visualizer.frag`, `lib/player/widgets/music_visualizer.dart`).
- **Joins Ariami Connect** over `/api/ws` (`lib/player/services/ariami_connect_controller.dart`) so you can hand off playback between your browser, phone, desktop, or TV, mirror another device's active playback, and control its queue remotely.
- **Keeps the library fast and live** by persisting catalog snapshots and up to 2,500 resized artwork thumbnails in IndexedDB (`web/ariami_web_store.js`, `lib/web_host/web_storage.dart`) and applying incremental `/api/v2/changes` deltas whenever the server pushes `sync_token_advanced`.
- **Manages your personal library view** with playlists, non-destructive server-synced playlist edits, pins, artist photo uploads, hidden items, and Curated Mode (`lib/player/services/library_controller.dart`).
- **Tracks stats and runs Ariami Wrapped** using the shared `ListeningEventTracker` outbox (`lib/player/services/listening_stats_controller.dart`), interactive Wrapped story/dossier screens, shareable PNG cards, and browser file upload for Spotify Extended Streaming History JSON exports (`WebSpotifyExportPicker`).
- **Integrates with the browser and OS** via the Media Session API (`lib/web_host/web_media_controls_backend.dart`), dynamic browser-tab titles (`updateWebDocumentTitle`), and a PWA manifest (`web/manifest.json`) + service worker (`web/sw.js`).

## Browser capabilities and constraints

Ariami Web runs entirely inside the browser sandbox, which shapes a few behaviours compared to native apps:

- **Online streaming client**: `createWebPlayerHost()` leaves `downloads` and `cast` unset, so Ariami Web focuses on live streaming, queue playback, and Ariami Connect remote control. Local audio downloads and offline file playback live in the native apps.
- **Autoplay policies**: Browsers block unprompted audio playback until a user gesture occurs. If playback starts from a restored session or a remote Connect handoff and the browser throws `NotAllowedError`, `AudioController` pauses cleanly and displays an inline **"Browser blocked autoplay"** banner with a Play button (`lib/player/widgets/player_bar.dart`).
- **Secure-context features**: Over plain-HTTP LAN or Tailscale URLs, streaming, authentication, Web Audio EQ/visualizer, IndexedDB caching, and saving PNG share cards all work normally. Installing the PWA service worker (`web/index.html` checks `window.isSecureContext`) and copying PNG share cards directly to the clipboard (`WebStatsShareHandler.supportsCopy` checks `isSecureContext` and `ClipboardItem`) require HTTPS or `localhost`.
- **Browser audio codecs**: Browsers vary in native support for formats like FLAC, ALAC, AIFF, or WMA. When High quality fails to decode in the browser, `AudioController` automatically retries the track with `format=m4a` so the server transcodes it on the fly.
