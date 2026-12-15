# Troubleshooting

Grounded directly in the `ariami_mobile` (v5.5.0) client code under `lib/`, `ios/`, and `android/`. Every cause and fix names the file it comes from so you can verify or grep for it.

Jump to a section:

- [Setup and pairing](#setup-and-pairing)
  - [App can't find / connect to the server](#app-cant-find--connect-to-the-server)
  - [Manual IP/port entry fails](#manual-ipport-entry-fails)
  - [QR code won't scan / "isn't an Ariami pairing code"](#qr-code-wont-scan--isnt-an-ariami-pairing-code)
  - [Login / registration / invite code failures](#login--registration--invite-code-failures)
- [Staying connected](#staying-connected)
  - [Connection drops on Wi-Fi sleep, screen lock, or cellular handoff](#connection-drops-on-wi-fi-sleep-screen-lock-or-cellular-handoff)
  - [iOS: "Local Network" permission and streaming over Wi-Fi](#ios-local-network-permission-and-streaming-over-wi-fi)
  - [Android: cleartext HTTP / network security](#android-cleartext-http--network-security)
  - [VPN or router client isolation ("AP isolation")](#vpn-or-router-client-isolation-ap-isolation)
  - [Which address is the app actually using?](#which-address-is-the-app-actually-using)
- [Playback, lyrics, and Connect](#playback-lyrics-and-connect)
  - [Playback stalls or won't start](#playback-stalls-or-wont-start)
  - [A song gets skipped automatically](#a-song-gets-skipped-automatically)
  - [No lock-screen/notification controls, or playback stops in the background](#no-lock-screennotification-controls-or-playback-stops-in-the-background)
  - [Playback is interrupted by calls, other apps, or headphone unplug](#playback-is-interrupted-by-calls-other-apps-or-headphone-unplug)
  - [Lyrics missing or outdated on downloaded songs](#lyrics-missing-or-outdated-on-downloaded-songs)
  - [Ariami Connect device missing or playback controls feel stale](#ariami-connect-device-missing-or-playback-controls-feel-stale)
- [Downloads and offline mode](#downloads-and-offline-mode)
  - [Downloads fail, pause themselves, or won't finish](#downloads-fail-pause-themselves-or-wont-finish)
  - [Downloads stop when the app is backgrounded (Android)](#downloads-stop-when-the-app-is-backgrounded-android)
  - [Storage keeps filling up](#storage-keeps-filling-up)
  - [Offline mode won't turn off / stuck showing "will auto-reconnect"](#offline-mode-wont-turn-off--stuck-showing-will-auto-reconnect)
- [Library, Wrapped, and content](#library-wrapped-and-content)
  - [Artwork missing](#artwork-missing)
  - [Library looks out of sync after a server rescan](#library-looks-out-of-sync-after-a-server-rescan)
  - [Playlists show songs that won't play](#playlists-show-songs-that-wont-play)
  - [Ariami Wrapped won't open or asks for a server update](#ariami-wrapped-wont-open-or-asks-for-a-server-update)
- [Gathering logs and resetting app state](#gathering-logs-and-resetting-app-state)

---

## Setup and pairing

### App can't find / connect to the server

**Likely causes, most common first:**

1. The phone and server are on different networks and Tailscale is not connected on both.
2. The server is stopped or listening on a different port.
3. A router setting (client/AP isolation), firewall, or non-Tailscale VPN is blocking LAN traffic.

**How to confirm:** Setup failures are mapped to specific messages in `lib/utils/setup_error_messages.dart` (`describeSetupConnectError`):

- *"Connecting to `<address>` timed out..."*: the socket connect timed out (`TimeoutException`). Check Wi-Fi/Tailscale and firewalls.
- *"Nothing is listening at `<address>`. Check the port and that the Ariami server is running."*: the OS returned `Connection refused`. The host is reachable, so verify the server is running and check the port.
- *"Couldn't reach `<address>`. Check the address and that this phone is on the same network or VPN as the server."*: a `SocketException`, "Network is unreachable", "No route to host", or DNS lookup failure.
- *"Something answered at `<address>`, but it doesn't look like an Ariami server. Double-check the address and port."*: another HTTP service answered without Ariami's JSON API.

**Fix:**

- Confirm the phone and server share the same Wi-Fi, or that Tailscale is active on **both** devices (`lib/screens/setup/tailscale_check_screen.dart`).
- Check the port: HTTP servers default to `8080` (`ParsedServerAddress.defaultPort` in `lib/utils/server_address_parser.dart`), and HTTPS origins default to `443`.
- Use the server's Tailscale (`100.x.y.z`) address when connecting away from home.
- Try once more: TCP reachability checks (`ConnectionService._isTcpReachable`) use a short 1.5s timeout, so a slow wake-up on Wi-Fi can succeed on retry.

### Manual IP/port entry fails

`lib/screens/setup/manual_server_entry_screen.dart` accepts `host[:port]` with an optional `http://` or `https://` scheme, validated by `lib/utils/server_address_parser.dart`:

- Omitting the scheme defaults to `http://`.
- Omitting the port defaults to `8080` for `http` and `443` for `https`.
- URLs with a path, query string, userinfo, or fragment are rejected (only bare `scheme://host:port` or `host:port`, with an optional trailing `/`, is accepted). Strip paths like `/dashboard` before submitting.
- An empty field shows *"Please enter the server address"*; an unparseable value shows *"Enter a valid address like 192.168.1.50:8080"*.
- After parsing, the app calls `/api/server-info` to read the server name, version, and auth mode. Any network error uses the `describeSetupConnectError` messages above.
- Toggle **Have an invite code?** only when registering on a server that already has an owner and closed public registration.

### QR code won't scan / "isn't an Ariami pairing code"

The scanner (`lib/screens/setup/qr_scanner_screen.dart`) validates every decoded QR payload in `lib/utils/qr_payload_parser.dart` before accepting it. Any malformed JSON, invalid host/port, mistyped flag, or non-Ariami QR produces the generic message:

> *"This isn't an Ariami pairing code. Scan the QR shown by your desktop server."*

The message intentionally omits the scanned text because real pairing payloads can contain a registration token. If you are scanning the right QR code:

- Keep the entire QR code inside the frame and tap the top-right torch button in dim lighting.
- Regenerate the QR code on the server.
- Note that the scanner enforces a 4-second cooldown (`_failedScanCooldown`) before reprocessing the exact same failing code.
- Tap **Manual entry** at the bottom of the scanner screen as a fallback.

If the screen shows **"Camera access needed"**, tap **Open Settings** to grant camera permission or use Manual entry. If it shows **"Camera unavailable"**, tap **Try camera again** to recreate the scanner controller and re-check permission.

### Login / registration / invite code failures

Errors from `/auth/login` and `/auth/register` are mapped in `lib/screens/login_screen.dart` and `lib/screens/register_screen.dart`:

- **"Invalid username or password"**: server returned `INVALID_CREDENTIALS`.
- **"Username already taken"**: server returned `USER_EXISTS` during registration.
- **"That invite code is invalid or expired. Ask the server owner for a fresh code (or QR) and try again."**: server rejected registration as closed/disabled (`REGISTRATION_CLOSED`, `REGISTRATION_DISABLED`, `PUBLIC_REGISTRATION_DISABLED`). Invite codes are normalised to uppercase alphanumerics, so case doesn't matter.
- **"Registration is closed for this server. Scan the owner QR code or ask the server owner for an account."**: shown when `ServerInfo.canRegister` is false (no legacy mode and no invite token).
- **"Already signed in elsewhere"** dialog: choosing **Sign in here** retries with `allowOtherDeviceTakeover: true` and signs out the other device. Local-only data on the other device stays there; export it via **Settings → Import / Export** first if you want to move it over.

---

## Staying connected

### Connection drops on Wi-Fi sleep, screen lock, or cellular handoff

Connection drops are recovered automatically in `lib/services/api/connection_service.dart` and `lib/main.dart`:

- **Connected heartbeat**: pings the server every 30 seconds and tolerates 3 consecutive failures before switching to **auto-offline** mode (up to ~90 seconds of real unreachability), so brief Wi-Fi sleep blips don't disconnect you.
- **Graduated auto-reconnect**: once in auto-offline, the reconnect loop probes all known server addresses in parallel (4s probe timeout, 12s watchdog) on a stepped schedule: **5s, 5s, 10s, 15s, 30s**.
- **Immediate triggers**: returning to the foreground (`_attemptResumeReconnect` in `lib/main.dart`) verifies an active connection within 4 seconds or triggers an immediate restore with reset backoff. OS network changes also trigger a debounced (500ms) reconnect check.
- **WebSocket**: `lib/services/api/websocket_service.dart` pings every 30 seconds and reconnects 5 seconds after unexpected drops unless manual offline mode is on. Close codes `4001` or `4002` indicate server-side session invalidation and route straight to sign-in instead of retrying.

**If it stays offline:** open **Settings → Connection Status** to see the live state and tap **Retry Connection**. If **Offline Mode** is turned on in Settings, auto-reconnect stays paused until you switch Offline Mode off.

**On cellular handoff:** a Tailscale address stays reachable across Wi-Fi and mobile data once Tailscale reconnects; a bare LAN IP only works on your home Wi-Fi.

### iOS: "Local Network" permission and streaming over Wi-Fi

`ios/Runner/Info.plist` declares `NSLocalNetworkUsageDescription` and Bonjour services (`_CC1AD845._googlecast._tcp`, `_googlecast._tcp`). iOS prompts **'"Ariami" would like to find and connect to devices on your local network'** the first time the app contacts any LAN IP or `.local` host, including your Ariami server.

If you tapped **Don't Allow**, iOS blocks LAN connections at the OS level:

- **Fix:** open the iOS **Settings** app → **Ariami** → enable **Local Network**, then retry in **Settings → Connection Status → Retry Connection** (or relaunch Ariami).

Separately, `Info.plist` sets `NSAllowsArbitraryLoads = true` because Apple's App Transport Security exempts `192.168.x.x` LAN IPs automatically, whereas Tailscale's CGNAT range (`100.64.0.0/10`) and MagicDNS hostnames would otherwise be rejected by `AVPlayer` with error `-1022` (causing browsing and login to work while songs fail to play). If you maintain a custom iOS build where Tailscale playback fails, verify that `NSAllowsArbitraryLoads` is still enabled.

### Android: cleartext HTTP / network security

`android/app/src/main/AndroidManifest.xml` sets `android:usesCleartextTraffic="true"` on `<application>` so the app can reach self-hosted plain-HTTP servers. If a custom Android build fails with a cleartext traffic error, verify that flag (or an equivalent `networkSecurityConfig`) is present.

### VPN or router client isolation ("AP isolation")

If Wi-Fi is connected and the server is running, yet Ariami reports "Couldn't reach `<address>`" or connection refused:

- **Router client/AP isolation** (common on guest networks and some mesh routers) blocks local devices from reaching each other at the IP level. Disable AP/client isolation on the Wi-Fi network shared by the phone and server.
- **General-purpose VPNs** with split-tunnelling disabled or "block LAN access" enabled can block private IP traffic while Wi-Fi is connected. Toggle the VPN off to test. Tailscale coexists with LAN access.
- Check **Settings → Connection Status** to see whether the active route is `Local Network`, `Tailscale`, or `Secure Internet`.

### Which address is the app actually using?

Open **Settings → Connection Status** (`lib/screens/settings/connection_settings_screen.dart`). While connected, **Server Information** lists:

- **Route**: `Local Network`, `Tailscale`, or `Secure Internet` (an explicit HTTPS `publicOrigin`)
- **Active Address**, plus **LAN Address** and **Tailscale Address** when known
- **Port** and server **Version**

While the app is in the foreground, `EndpointResolver` (`lib/services/api/endpoint_resolver.dart`) probes the LAN address with an 800ms TCP connect every 60 seconds and on network-type changes, automatically switching to LAN when you come home and pausing polling in the background. Servers configured with an explicit HTTPS `publicOrigin` keep that origin and never switch to a cleartext address (`ServerInfoManager.resolvePreferredServerInfo`).

---

## Playback, lyrics, and Connect

### Playback stalls or won't start

If an on-device copy (downloaded or cached) exists, `PlaybackManager` gives a network stream **8 seconds** to begin (`_streamStartStallTimeout` in `lib/services/playback_manager_streaming_impl.dart`) before falling back to the local copy automatically.

If no local copy exists and the server returns `SONG_NOT_FOUND` (for example, a song removed during a rescan), the app skips the track and displays a snack bar: *Skipped "<title>" - it is no longer on the server.* (`_showSkippedSongSnackBar` in `lib/main.dart`).

If playback stalls with no local copy available, check **Settings → Connection Status** and work through [Staying connected](#staying-connected).

### A song gets skipped automatically

This occurs when a queued or playlist song returns `SONG_NOT_FOUND` from the server and has no local copy. Run **Settings → Clean Up Playlists** (`lib/screens/main/settings_screen.dart`) while online with a synced library to remove stale entries in one step.

### No lock-screen/notification controls, or playback stops in the background

- Media controls depend on the **notification permission** requested during setup (`lib/screens/setup/permissions_screen.dart`, `lib/services/permissions_service.dart`). If you skipped or denied it, enable notifications for Ariami in your OS Settings.
- Android runs `com.ryanheise.audioservice.AudioService` as a `mediaPlayback` foreground service (`androidStopForegroundOnPause: false` in `lib/main.dart`) with a `MediaButtonReceiver` for hardware/Bluetooth buttons (`android/app/src/main/AndroidManifest.xml`). On Android phones with aggressive OEM battery managers, set Ariami's battery usage to **Unrestricted** / **Don't optimize** so the OS doesn't terminate the service.
- `lib/main.dart` configures `AudioSessionConfiguration.music()` at launch so Bluetooth/AVRCP controls route to Ariami. If logs show `[Main] Failed to configure AudioSession`, hardware headset buttons may target another media app until Ariami regains audio focus.

### Playback is interrupted by calls, other apps, or headphone unplug

Ariami uses the platform's standard `AudioSessionConfiguration.music()` audio-focus behaviour (`lib/main.dart`), pausing automatically for phone calls, other media apps, and unplugged headphones. Tap the in-app play button to reclaim audio focus if playback stays paused after an interruption.

### Lyrics missing or outdated on downloaded songs

`LyricsService` (`lib/services/lyrics/lyrics_service.dart`) checks downloaded offline lyrics first before requesting `/api/lyrics/{songId}` from the server. When you add or update `.lrc` / embedded lyrics on the server after a song was already downloaded:

- Open **Settings → Manage Downloads** while connected and tap the **Refresh lyrics** icon (top-right app bar) to pull updated lyrics for all downloaded songs (`lib/screens/settings/downloads/downloads_screen.dart`).
- Library sync also refreshes downloaded lyrics automatically whenever the server reports library changes (`ConnectionService` → `DownloadManager().syncDownloadedLyrics()`).

### Ariami Connect device missing or playback controls feel stale

`AriamiConnectController` (`lib/services/ariami_connect_controller.dart`) connects each signed-in device using its real OS device name (`ariami/device_info`) and checks for stale remote sockets every 15 seconds while the app is in the foreground (probing if a playing remote snapshot is older than 30 seconds).

- Confirm both devices are signed in to the **same user account** on the same server, and that Offline Mode is off.
- Switching apps or waking the phone from deep sleep triggers `_connect.refresh()` on resume (`lib/screens/main_navigation_screen.dart`). If the device list still looks stale, close and reopen the output picker or verify the connection in **Settings → Connection Status**.
- If another device appears under a generic name ("Android Device" / "iOS Device"), rename it under **Settings → Device Name**.

---

## Downloads and offline mode

### Downloads fail, pause themselves, or won't finish

Open **Settings → Manage Downloads** (`lib/screens/settings/downloads/downloads_screen.dart`): failed items are grouped by album with per-song error details plus **Retry** and **Retry all** actions (`lib/screens/settings/downloads/widgets/album_sections.dart`).

Key transfer behaviours:

- **Automatic retries**: transient failures retry up to 3 times (`DownloadTask.maxRetries` in `lib/models/download_task.dart`). Backoff is exponential for HTTP 429/503 (2s, 4s, 8s capped at 30s + jitter), ~3s for HTTP 500, and 5s for timeouts/other errors (`_calculateRetryDelay` in `lib/services/download/download_manager_transfer_impl.dart`). HTTP 400, 403, 404, and 410 are terminal and fail immediately (`_terminalDownloadFailureMessage`).
- **Connection-loss pausing**: network interruptions pause all in-flight downloads with *"Paused because server connection was lost"* (`lib/services/download/download_helpers.dart`). When the server comes back, a **Connection Restored** dialog offers **Resume All**, or you can turn on **Auto-Resume On Launch** in Manage Downloads.
- **Background and closure pausing**: on iOS (and on Android when nothing is actively downloading), backgrounding pauses in-progress downloads and resumes them automatically when you return to the foreground (`resumeLifecycleInterruptedDownloads` in `lib/main.dart`). Swiping the app closed pauses them with *"Paused because app was closed"* and prompts **"Continue Downloads?"** on next launch.
- **File-size mismatch**: truncated transfers that disagree with the server's reported length are rejected and retried instead of keeping a corrupt file.

If a download stays failed after retries, check free storage space, verify the track still exists on the server, and check **Settings → Connection Status**.

### Downloads stop when the app is backgrounded (Android)

On Android, backgrounding while downloads are active or pending hands transfers to a WorkManager foreground service (`lib/services/download/native_download_service.dart`, `AriamiDownloadWorker.kt`, `AriamiDownloadNotificationService.kt`, `foregroundServiceType="dataSync"`) with a single batch notification. If the connection drops while backgrounded, the service waits up to **10 minutes** (`_waitingForConnectionTimeout` in `lib/services/download/background_download_notifier.dart`) for reconnect before pausing for next-launch recovery.

If downloads stop immediately on Android when leaving the app, exclude Ariami from OEM battery optimization so the OS allows WorkManager's foreground service to run.

### Storage keeps filling up

Ariami uses three distinct on-device storage areas:

- **Explicit downloads** stay on disk until you delete them from **Settings → Manage Downloads** (delete an individual song/album, or tap the trash icon in the app bar for **Clear All Downloads**).
- **Automatic song cache** (built up from streaming) defaults to **500 MB** (`lib/database/cache_database.dart`), adjustable between 100 and 2000 MB in Manage Downloads, with automatic LRU eviction (`lib/services/cache/cache_manager.dart`). Use **Clear Song Cache** to empty it without touching explicit downloads or artwork.
- **Artwork cache** is stored separately from the song cache limit (`cache_manager.dart`). Use **Disconnect Server** if you want to wipe everything including cached artwork.

### Offline mode won't turn off / stuck showing "will auto-reconnect"

- **"Manually disconnected"**: the **Offline Mode** toggle in Settings is on, which intentionally disables auto-reconnect. Switch it off to reconnect.
- **"Connection lost - will auto-reconnect"**: `OfflineMode.autoOffline` (`lib/services/offline/offline_playback_service.dart`). The reconnect loop is actively probing your server; check [Staying connected](#staying-connected) if it persists.
- Switching Offline Mode off runs `reconnectFromManualOffline()` (`lib/services/offline/offline_manual_reconnect.dart`). If the server is unreachable, Offline Mode switches back on silently; if authentication fails, Offline Mode stays off and routes you to sign in.

---

## Library, Wrapped, and content

### Artwork missing

Failed artwork loads fall back silently to a placeholder icon (`lib/widgets/common/cached_artwork.dart`). If covers are missing for albums that have artwork on the server:

- Confirm you are online in **Settings → Connection Status**.
- Artwork URLs resolve from `coverArt` or `/api/artwork/{albumId}` (`lib/utils/artwork_url.dart`); standalone songs without an `albumId` have no album artwork to fetch.
- Artwork is excluded from the 500 MB song-cache eviction limit, so disappearing artwork points to a connection or server-side issue rather than local cache eviction.

### Library looks out of sync after a server rescan

The library stays current through three paths (`lib/screens/main/library/library_controller_sync.dart`, `lib/services/sync/library_sync_engine.dart`):

1. **WebSocket push**: live notifications for library updates, playlist edits, artist images, and pins.
2. **Delta sync & reconnect**: periodic `/v2/changes` polling (every 2 minutes while foregrounded) and automatic reload on reconnect.
3. **Pull-to-refresh**: swipe down on the Library tab to force a refresh.

If the library still looks stale, check **Settings → Connection Status** (when disconnected, Ariami displays your last synced snapshot) and pull to refresh. If you use **Curate My Library**, check **Settings → Curate My Library** to make sure new artists or albums aren't excluded by your curation mode.

### Playlists show songs that won't play

Songs removed from the server remain visible in playlists until you run **Settings → Clean Up Playlists** so a server rescan never silently deletes your playlist entries.

### Ariami Wrapped won't open or asks for a server update

`lib/screens/settings/stats/wrapped/wrapped_story_screen.dart` loads Wrapped directly from `/api/v2/listening/wrapped` on your server:

- **"Connect to your Ariami server to open Wrapped."**: Wrapped requires an active online connection (turn off Offline Mode and check Connection Status).
- **"Your server needs an update to support Ariami Wrapped."**: your server is running an older build that predates the `/api/v2/listening/wrapped` endpoint. Update your Ariami Desktop or CLI/Docker server to v5.5.0+.
- **Opens straight to the Dossier instead of the story**: once you've viewed a year's story (`WrappedSeenState`), subsequent opens go directly to the Dossier. Tap the replay button inside the Dossier to watch the animated story deck again.

---

## Gathering logs and resetting app state

**Capturing logs:** the client logs with searchable prefixes including `[Main]`, `[AriamiAudioHandler]`, `[Connect]`, `[DownloadManager]`, `[CacheManager]`, `[NetworkMonitorService]`, `[OfflinePlaybackService]`, and `[LibraryController]`.

- **Android**: run `adb logcat | grep -i ariami` (or filter for one of the tags above), or run `flutter run` from source.
- **iOS**: open Xcode → **Window → Devices and Simulators** → select device → **Open Console**, or run `flutter run` from source.

**Resetting app state:** the cleanest built-in reset is **Disconnect Server** (in **Settings → Connection Status** or on the login screen):

> *"This will forget this server, sign you out, and remove downloaded music and cached server data from this phone. You will need to scan the QR code again to reconnect."*

`clearAllLocalUserData` (`lib/utils/app_local_data_reset.dart`) disconnects and forgets the server, stops playback and clears the queue, deletes all downloads and caches, wipes the local library-sync SQLite database, clears local playlists and pending sync pushes, resets local listening stats (leaving server-side account stats for other devices untouched), clears profile/playlist image caches, wipes `SharedPreferences`, and resets theme/quality/offline settings to defaults. Each step runs independently so a single locked file won't abort the rest of the reset.

To clear storage without signing out or forgetting the server, use **Settings → Manage Downloads → Clear All Downloads** or **Clear Song Cache** instead.
