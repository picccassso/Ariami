# Client architecture and protocol

Technical overview of how `ariami_mobile` (v5.5.0) is structured and how it communicates with an Ariami server, grounded in `lib/services/` and `lib/database/`.

## Shared core

The mobile app depends on `ariami_core` (`path: ../ariami_core` in `pubspec.yaml`) for shared protocol models and domain logic:

- `ServerOrigin` normalisation (`package:ariami_core/models/server_origin.dart`) used by QR and manual address parsers.
- The Ariami Connect protocol client (`package:ariami_core/services/connect/connect_client.dart`) and device-name normalisation (`normalizeDeviceDisplayName`).
- Listening-event counting rules (`ListeningEventTracker`), Wrapped report models (`wrapped_models.dart`), lyrics models (`lyrics_models.dart`), library curation models (`library_curation.dart`), and Last.fm/MusicBrainz discovery clients.

The code under `ariami_mobile/lib/` builds the Flutter UI, native platform bridges (audio, background downloads, Cast, device info), and local persistence on top of `ariami_core`.

## HTTP API

All HTTP requests go through `ApiClient` (`lib/services/api/api_client.dart`), targeting `<baseUrl>/api` where `baseUrl` is `http://<host>:<port>` or an explicit HTTPS `publicOrigin` (`lib/models/server_info.dart`). The default request timeout is **10 seconds**; connection-restore probes use a **4-second** timeout inside a **12-second** overall restore watchdog (`lib/services/api/connection_service.dart`).

Endpoints called by the client:

- **Connection lifecycle**: `/ping`, `/connect`, `/disconnect`, `/server-info/aliases`
- **Discovery**: `/server-info` (public, unauthenticated, used during setup and periodic endpoint refreshes)
- **Auth and profile**: `/auth/register`, `/auth/login`, `/auth/logout`, `/me`, `/me/avatar`
- **Library (legacy fallback)**: `/albums`, `/albums/{id}`, `/songs`
- **Library sync (v2)**: `/v2/bootstrap`, `/v2/changes` (cursor-paged bootstrap plus token-based delta sync)
- **Library curation**: `/v2/curation` (`GET` / `PUT`)
- **Lyrics**: `/lyrics/{songId}`
- **Playback and downloads**: `/stream-ticket`, `/stream-warmup`, `/stream/{songId}`, `/download-ticket`, `/download/{songId}`
- **Download jobs (v2)**: `/v2/download-jobs`, `/v2/download-jobs/{id}`, `/v2/download-jobs/{id}/items`, `/v2/download-jobs/{id}/cancel`
- **Playlists and pins**: `/pins`, `/pins/{type}/{targetId}`, `/pins/import`, `/playlists/edits`, `/playlists/{id}/edit`, `/playlists/{id}/image`
- **Artist images**: `/v2/artists/images`, `/artists/{name}/image`
- **Listening stats and Wrapped**: `/v2/listening/events`, `/v2/listening/summary`, `/v2/listening/day`, `/v2/listening/period`, `/v2/listening/artists`, `/v2/listening/reset`, `/v2/listening/wrapped/years`, `/v2/listening/wrapped`
- **Discovery and misc**: `/music-discovery/config`, `/music-discovery/wishlist`, `/license`

Authenticated requests send `Authorization: Bearer <sessionToken>` (`AuthManager.authHeaders` in `lib/services/api/connection/auth_manager.dart`). Session tokens are stored in `flutter_secure_storage`.

## Real-time updates and library sync

Two complementary channels keep the client current:

- **`WebSocketService`** (`lib/services/api/websocket_service.dart`) connects to `<wsUrl>/api/ws` (`wsUrl` derived via `websocketOriginFor()` in `ariami_core`). It pushes library changes, playlist edits, pin updates, artist-image changes, and v2 sync-token advances (`lib/models/websocket_models.dart`). It pings every **30 seconds** and reconnects **5 seconds** after unexpected drops. Close codes `4001` and `4002` indicate server-side session invalidation (forced sign-out), skipping reconnect and routing directly to sign-in.
- **`LibrarySyncEngine`** (`lib/services/sync/library_sync_engine.dart`) runs cursor-paged `/v2/bootstrap` into SQLite and polls `/v2/changes` every **2 minutes** while the app is in the foreground (pausing polling in the background via `setPollingEnabled(false)` to save battery). When library changes land, it also triggers `DownloadManager().syncDownloadedLyrics()` so downloaded tracks pick up new lyrics.

## Connection management and endpoint resolution

`ConnectionService` (`lib/services/api/connection_service.dart`) coordinates connection lifecycle, heartbeat, reconnect backoff, endpoint switching, and native device identity, delegating focused state to four helper modules under `lib/services/api/connection/`:

- `AuthManager`: session token persistence and session-expiry notifications
- `ConnectionPersistenceManager`: `SharedPreferences` (server info, device ID) and `flutter_secure_storage` (session token)
- `ConnectionStateManager`: connection status streams and restore-failure tracking
- `ServerInfoManager`: server metadata hydration and LAN/Tailscale/publicOrigin resolution

Key runtime behaviours:

- **Real device names**: `ConnectionService.getCurrentDeviceName()` invokes the native `ariami/device_info` `MethodChannel` (`MainActivity.kt` on Android reads `Settings.Global.DEVICE_NAME` then `Build.MODEL`; `AppDelegate.swift` on iOS reads `UIDevice.current.name`) and normalises it via `ariami_core`.
- **Parallel reconnect probing**: `_findReachableAriamiEndpoint()` probes LAN, primary, and Tailscale candidates in parallel (4s timeout per probe) with a 200ms grace period so a slightly slower LAN response still wins over Tailscale.
- **Heartbeat and backoff**: pings every **30 seconds** while connected (tolerating 3 consecutive failures before declaring auto-offline). While offline, reconnect retries back off progressively: **5s, 5s, 10s, 15s, 30s**, resetting immediately on foreground resume or network-change events.
- **Endpoint switching**: `EndpointResolver` (`lib/services/api/endpoint_resolver.dart`) probes the configured LAN address with an **800ms** TCP connect every **60 seconds** while foregrounded and on network-type changes, preferring LAN whenever reachable and pausing polling in the background. An explicit HTTPS `publicOrigin` is exempted from switching so the TLS trust boundary stays intact (`ServerInfoManager.resolvePreferredServerInfo`).

## Ariami Connect controller

`AriamiConnectController` (`lib/services/ariami_connect_controller.dart`) wraps `AriamiConnectClient` from `ariami_core` as `clientType: 'mobile'`:

- Bridges local playback snapshots, transfer handoffs, remote playback mirroring, and remote volume commands with `PlaybackManager`.
- Advertises `AriamiConnectFeature.preserveCastHandoff` and forwards server notifications (such as `listeningStatsUpdated` and `artistImagesChanged`).
- Runs a foreground stale-socket watchdog every **15 seconds** (probing if remote playing state goes stale for **30 seconds** or the socket drops) and pauses the timer while backgrounded.
- On clean exit or disconnect, relinquishes active playback via `relinquishPlayback()` for clean failover.

## Playback pipeline

`PlaybackManager` (`lib/services/playback_manager.dart`) is split across four `part` files:

- `playback_manager_streaming_impl.dart`: source selection (stream, local download, cache), 8-second stream-start stall fallback, next-track warmup, and background caching
- `playback_manager_queue_impl.dart`: queue mutations, shuffle/repeat, Play Next stacking, and undoable queue replacement
- `playback_manager_casting_impl.dart`: Google Cast sync, media notification mode, and `CastPlaybackWatchdog` recovery
- `playback_manager_connect_impl.dart`: Connect snapshot building, applying remote snapshots, and handling remote commands

Audio URLs and local files flow into `AudioPlayerService` (`lib/services/audio/audio_player_service.dart`), which drives `AriamiAudioHandler` (`lib/services/audio/audio_handler.dart`) built on `just_audio` + `audio_service`. Concurrent media requests are coordinated by `MediaRequestScheduler` (`lib/services/media/media_request_scheduler.dart`).

## Local persistence

- **SQLite (`sqflite`)** under `lib/database/`:
  - `library_sync_database*.dart`: v2 synced albums, songs, playlists, and sync cursors
  - `download_database.dart`: download queue tasks and download preferences
  - `cache_database.dart`: LRU stream-cache index and size cap
  - `stats_database.dart`: local listening stats and play history
- **`SharedPreferences`**: non-secret preferences (quality, offline mode, theme, search mode, Wrapped seen flags) accessed via a startup-preloaded cache (`lib/utils/shared_preferences_cache.dart`).
- **`flutter_secure_storage`**: session tokens and auth secrets.
