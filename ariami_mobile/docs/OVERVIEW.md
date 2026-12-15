# What is Ariami Mobile?

Ariami Mobile is the iOS and Android streaming client for a self-hosted Ariami music server. It is a Flutter app (`ariami_mobile`) that connects over your local network, over [Tailscale](https://tailscale.com) when you're away from home, or through your own HTTPS public origin to an **Ariami Desktop server** (macOS/Windows/Linux) or an **Ariami CLI / Docker server**. The server owns your music files, and the phone streams, caches, and downloads from it.

Every claim below points to a source file under `lib/` so you can verify it directly.

## Who it's for

Anyone running their own Ariami server who wants to listen on a phone or tablet at home over Wi-Fi or remotely over Tailscale. Accounts, playlists, library curation, and listening history live on the server you run. Connection state, credentials, and caches stay on your device and your server, with zero telemetry sent elsewhere.

The mobile client and the shared core library (`ariami_core`) are free and open source.

## How it discovers and connects to a server

Setup starts at `lib/screens/welcome_screen.dart`, which routes to `/setup/tailscale` (`lib/screens/setup/tailscale_check_screen.dart`). That screen explains the two ways to reach a server (same Wi-Fi network, or Tailscale for remote access) and offers a store link to install Tailscale if no active VPN tunnel is detected (`lib/services/mobile_tailscale_service.dart`). Tailscale is optional, so you can continue straight to pairing either way.

From there, the app learns about a server in two ways:

1. **QR code scan** (`lib/screens/setup/qr_scanner_screen.dart`, via `mobile_scanner`). Your Ariami server displays a QR code containing a JSON payload (host, port, optional LAN/Tailscale addresses, auth state, and optionally a short-lived registration token). `lib/utils/qr_payload_parser.dart` validates every field's type and range before constructing a `ServerInfo`, and error messages keep the scanned payload private since it can carry a token.
2. **Manual entry** (`lib/screens/setup/manual_server_entry_screen.dart`), for when scanning isn't convenient. You enter `host[:port]` or a full `http://` / `https://` origin (for example `192.168.1.50:8080` or `https://music.example.com`), parsed by `lib/utils/server_address_parser.dart`. The app calls the server's public `/api/server-info` endpoint to discover its name, version, and auth mode, and optionally accepts an invite code for account creation.

Both flows converge on `lib/screens/setup/server_connection_router.dart`, which routes based on the server's auth state:

- Server has registered users (`authRequired && !legacyMode`): sign in at `LoginScreen`.
- Server has no users yet (`legacyMode`): create the first (owner) account at `RegisterScreen`.
- Auth disabled: connect immediately and continue to the permissions screen.

Once connected, the app can track up to three addresses for the same server (`server` primary, `lanServer`, and `tailscaleServer` in `lib/models/server_info.dart`). On reconnect, `ConnectionService._findReachableAriamiEndpoint` probes the candidate addresses in parallel (with a 200ms grace window to favour the preferred LAN route). While connected in the foreground, `EndpointResolver` (`lib/services/api/endpoint_resolver.dart`) re-probes the LAN address every 60 seconds and on network-type changes, switching automatically when LAN becomes reachable and pausing polling in the background to save battery. A server configured with an explicit HTTPS `publicOrigin` keeps that origin and is never switched to a cleartext LAN or Tailscale address.

Saved server info, device ID, and session tokens persist across restarts (`lib/services/api/connection/connection_persistence_manager.dart`, with `flutter_secure_storage` for the session token), so the app reconnects automatically on launch.

## What it does

- **Streams music** over HTTP with independent quality presets for Wi-Fi and mobile data (`lib/models/quality_settings.dart`, `lib/services/quality/quality_settings_service.dart`).
- **Downloads songs and lyrics for offline playback**, using server-coordinated v2 download jobs, HTTP range resume, retries, and an Android WorkManager background transfer backend (`lib/services/download/`).
- **Plays audio in the background** with lock-screen and notification controls, gapless transitions, synced/plain lyrics, and a native 5-band equalizer on both Android and iOS (`lib/services/audio/audio_handler.dart`, `lib/services/audio/equalizer_service.dart`, `lib/services/lyrics/lyrics_service.dart`).
- **Adapts to tablets** with a floating slide-over Now Playing pane on wide screens and a landscape Turntable Deck with full-height lyrics and queue drawers (`lib/screens/main_navigation_screen.dart`, `lib/widgets/player/tablet_now_playing_pane.dart`, `lib/widgets/player/tablet_turntable_deck.dart`).
- **Casts and remote-controls playback** via Google Cast (`lib/services/cast/chrome_cast_service.dart`) and **Ariami Connect** (`lib/services/ariami_connect_controller.dart`), supporting handoff, mirroring, remote volume control, real OS device names, and disconnect failover.
- **Keeps the library in sync** over WebSocket (`lib/services/api/websocket_service.dart`) and cursor-based v2 delta sync (`lib/services/sync/library_sync_engine.dart`), plus pull-to-refresh (`lib/screens/main/library/library_controller_sync.dart`).
- **Curates and organises your library** with per-user library curation (`lib/screens/curation/curate_library_screen.dart`), artist pages with synced photos, genre filters, pins, Liked Songs, and playlists with synced edits and custom cover art (`lib/services/playlist_service*.dart`).
- **Tracks listening stats and Ariami Wrapped**, storing local plays in SQLite and syncing to the server for cross-device stats, shareable stat cards, and the interactive year-in-review Wrapped experience (`lib/services/stats/`, `lib/screens/settings/stats/wrapped/`).
- **Discovers new music** through optional Last.fm recommendations with wishlist feeds and webhook integration (`lib/screens/settings/music_discovery_screen.dart`).

## What it needs from the server

Ariami Mobile is a client app. It calls the Ariami server's HTTP API (`/api/...`, see `lib/services/api/api_client.dart`) for auth, library sync, streaming, downloads, lyrics, curation, playlists, stats, and Wrapped, and connects to `/api/ws` for live updates (plus Ariami Connect's WebSocket session). The server scans your music directory, maintains the library index, and handles any on-the-fly transcoding; the mobile device streams, caches, or downloads the output.
