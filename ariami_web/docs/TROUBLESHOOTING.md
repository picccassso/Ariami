# Troubleshooting

This guide is grounded in the actual `ariami_web` client code under `lib/` and `web/` and the hosting layer in `ariami_core`. Every check points to the source file and behaviour it is based on.

Jump to a section:

- [Loading `/play/` and connecting](#loading-play-and-connecting)
  - [`/play/` returns 404 Not Found](#play-returns-404-not-found)
  - [Blank page, stuck spinner, or 404s for JS/asset files](#blank-page-stuck-spinner-or-404s-for-jsasset-files)
  - ["Could not reach Ariami server" on startup](#could-not-reach-ariami-server-on-startup)
- [Authentication and sessions](#authentication-and-sessions)
  - [Signed out unexpectedly or prompted to log in every visit](#signed-out-unexpectedly-or-prompted-to-log-in-every-visit)
  - ["Already logged in on another device"](#already-logged-in-on-another-device)
  - [No registration screen on `/play/`](#no-registration-screen-on-play)
- [Networking, CORS, HTTPS, and Tailscale](#networking-cors-https-and-tailscale)
  - [CORS errors in the browser console](#cors-errors-in-the-browser-console)
  - [HTTPS mixed-content blocks or WebSocket failures behind a reverse proxy](#https-mixed-content-blocks-or-websocket-failures-behind-a-reverse-proxy)
  - [PWA install or "Copy image" unavailable on plain HTTP](#pwa-install-or-copy-image-unavailable-on-plain-http)
  - [Can't reach `/play/` over LAN or Tailscale](#cant-reach-play-over-lan-or-tailscale)
- [Playback, autoplay, and audio formats](#playback-autoplay-and-audio-formats)
  - ["Browser blocked autoplay" banner](#browser-blocked-autoplay-banner)
  - [A song fails to play or gets skipped automatically](#a-song-fails-to-play-or-gets-skipped-automatically)
  - [Medium or Low streaming quality fails or stalls](#medium-or-low-streaming-quality-fails-or-stalls)
  - [Playback stops or stutters when the tab is in the background](#playback-stops-or-stutters-when-the-tab-is-in-the-background)
  - [Equalizer or music visualizer has no effect or stays still](#equalizer-or-music-visualizer-has-no-effect-or-stays-still)
- [Ariami Connect, library sync, stats, and imports](#ariami-connect-library-sync-stats-and-imports)
  - [Browser missing from Ariami Connect or remote controls unresponsive](#browser-missing-from-ariami-connect-or-remote-controls-unresponsive)
  - [Library looks stale or artwork is missing](#library-looks-stale-or-artwork-is-missing)
  - [Ariami Wrapped unavailable or stats look behind](#ariami-wrapped-unavailable-or-stats-look-behind)
  - [Spotify history import rejects selected files](#spotify-history-import-rejects-selected-files)
- [Diagnostics and resetting browser state](#diagnostics-and-resetting-browser-state)

---

## Loading `/play/` and connecting

### `/play/` returns 404 Not Found

**Likely causes:**

1. The server could not find a built `web_player/` (or `ariami_web/build/web/`) directory containing `index.html` when it started.
2. `ARIAMI_WEB_PLAYER_DIR` is set to a path that does not exist or points to the wrong folder.

**How to confirm:** Check your server startup log or `/api/server-info` (`webPlayerEnabled`). In `ariami_cli`, the startup summary prints a `Web Player: http://<host>:<port>/play/` line only when `WebPlayerAssetsResolver` (`ariami_core/lib/services/server/web_player_assets_resolver.dart`) found `index.html`.

**Fix:**

- Build the web bundle with `cd ariami_web && flutter build web --release --base-href /play/` and place the output in one of the resolver's search paths (such as `web_player/` beside the server binary, or `ariami_web/build/web/` in a monorepo checkout).
- Or export `ARIAMI_WEB_PLAYER_DIR=/absolute/path/to/web_player` before starting the server.
- Restart the server after adding the assets so it mounts the `/play/` handler.

### Blank page, stuck spinner, or 404s for JS/asset files

**Likely causes:**

1. `ariami_web` was built without `--base-href /play/`, so `index.html` has `<base href="/">` and tries to fetch `flutter_bootstrap.js`, `ariami_web_audio.js`, and `main.dart.js` from `/` instead of `/play/`.
2. A reverse proxy or browser cache is serving a stale `index.html` or `flutter_bootstrap.js` from an older release.

**How to confirm:** Open browser DevTools -> **Network** and reload `/play/`. Look for `404` requests to `/flutter_bootstrap.js`, `/ariami_web_audio.js`, or `/assets/...` missing the `/play/` prefix.

**Fix:**

- Rebuild with the exact base href:
  ```bash
  cd ariami_web
  flutter build web --release --base-href /play/
  ```
- Hard-reload the browser (`Cmd+Shift+R` / `Ctrl+Shift+R`) and ensure any reverse proxy preserves `cache-control: no-cache` on `/play/` entry files.

### "Could not reach Ariami server" on startup

**Likely causes:**

1. You ran `flutter run -d chrome` locally without passing `--dart-define=ARIAMI_DEV_API_ORIGIN=http://127.0.0.1:8080`, so the app is calling `/api/server-info` on Flutter's own dev server port.
2. The Ariami server stopped after the page loaded, or a reverse proxy is serving `/play/` statically without forwarding `/api/`.

**How to confirm:** `PlayerRoot` renders `_SameOriginErrorView` (`lib/player/screens/player_root.dart`) when `ConnectionController.connectSameOrigin` fails to reach `/api/server-info`. Check the failing `/api/server-info` URL and HTTP status in DevTools -> **Network**.

**Fix:**

- For local development, pass `--dart-define=ARIAMI_DEV_API_ORIGIN=http://127.0.0.1:8080` (matching your running server's URL).
- In production, confirm the Ariami server is running (`curl http://<host>:8080/api/ping`) and that your reverse proxy forwards both `/play/` and `/api/` to it.

---

## Authentication and sessions

### Signed out unexpectedly or prompted to log in every visit

**Likely causes:**

1. You opened `/play/` in a Private/Incognito window or a browser configured to clear site storage on exit (`PrefsSessionTokenStore` stores the session token in `localStorage` via `SharedPreferences`).
2. Your session was revoked from the server admin dashboard (kicked device or password reset), causing the WebSocket to close with an auth invalidation code or API requests to return `401`.
3. You switched between different origins (for example `http://192.168.1.50:8080/play/` vs `http://100.x.y.z:8080/play/` vs `https://music.example.com/play/`). Browser `localStorage` and IndexedDB are isolated per origin.

**How to confirm:** Check DevTools -> **Application** -> **Local Storage** for keys starting with `flutter.player_session_token_`. Check DevTools -> **Network** for `401` responses on `/api/v2/playlists`.

**Fix:**

- Use a normal browser profile (with site data retained) and bookmark one consistent origin URL.
- Sign in again to mint a fresh session token.

### "Already logged in on another device"

**Likely cause:** Your server enforces single-device login for that account, and another session is currently active (`PlayerApiException.isAlreadyLoggedInElsewhere`, code `ALREADY_LOGGED_IN_OTHER_DEVICE`).

**How to confirm:** `SignInView` (`lib/player/screens/sign_in_view.dart`) displays the error alongside a **"Sign in here anyway (take over)"** button.

**Fix:** Click **Sign in here anyway (take over)** to send `allowOtherDeviceTakeover: true` on `/api/auth/login` and move the session to this browser.

### No registration screen on `/play/`

**Likely cause:** When Ariami Web is served same-origin from `/play/`, `ConnectionController.connectSameOrigin()` (`lib/player/services/connection_controller.dart`) connects straight to the hosting server and shows `SignInView` when authentication is required. Account creation is handled by the server owner (via the CLI/Desktop admin dashboard or an invite code on a pairing client).

**Fix:** Create the user account from your Ariami server's admin dashboard (or pair and register on Ariami Mobile with an owner-issued invite code), then sign in with those credentials at `/play/`.

---

## Networking, CORS, HTTPS, and Tailscale

### CORS errors in the browser console

**Likely causes:**

1. You hosted the compiled `ariami_web/build/web` files on a separate static host (different hostname or port from the Ariami server) and pointed it at your Ariami server's API.
2. A reverse proxy is rewriting or stripping the `Host` header, so `_isAllowedCorsOrigin` (`ariami_core/lib/services/server/http_server_parts/middleware_and_metrics_part.dart`) sees a mismatch between `Origin` and `Host`.

**How to confirm:** DevTools -> **Console** shows `Access to fetch at '...' from origin '...' has been blocked by CORS policy`, or Web Audio logs a CORS taint warning on `<audio>` streams.

**Fix:**

- Serve Ariami Web directly from the Ariami server at `/play/` (same origin), or proxy both `/play/` and `/api/` under the exact same hostname and port.
- Configure your reverse proxy to forward the client's original `Host` header.
- During local development, always access Flutter's dev server via `localhost` or `127.0.0.1`, which `ariami_core` explicitly permits in `_isAllowedCorsOrigin`.

### HTTPS mixed-content blocks or WebSocket failures behind a reverse proxy

**Likely causes:**

1. A dev build loaded over `https://` is configured with an `http://` `ARIAMI_DEV_API_ORIGIN`, which browsers block as mixed content.
2. Your HTTPS reverse proxy forwards HTTP requests to `/api/` but does not forward WebSocket upgrade headers for `/api/ws`, causing `wss://<host>/api/ws` to fail.

**How to confirm:** DevTools -> **Console** shows `Mixed Content` warnings, or DevTools -> **Network** -> **WS** shows `/api/ws` failing with `400`, `426`, or `502`.

**Fix:**

- In production, keep `ARIAMI_DEV_API_ORIGIN` unset so Ariami Web derives both `https://` and `wss://` automatically from `Uri.base`.
- Enable WebSocket proxying (`Upgrade` and `Connection: upgrade` headers, HTTP/1.1 upstream) for `/api/ws` in Nginx, Caddy, or Traefik.

### PWA install or "Copy image" unavailable on plain HTTP

**Likely cause:** Browsers restrict Service Workers (`navigator.serviceWorker`) and the async Clipboard image API (`navigator.clipboard.write` + `ClipboardItem`) to secure contexts (`https://` or `localhost`). Both `web/index.html` and `WebStatsShareHandler.supportsCopy` (`lib/web_host/web_platform_actions.dart`) gate on `window.isSecureContext`.

**How to confirm:** Check whether the address bar starts with `http://192.168...` or `http://100...` instead of `https://` or `http://localhost`.

**Fix:**

- Over plain HTTP, use **Save** to download stats/Wrapped PNG cards directly (this always works via Blob anchor download).
- To enable PWA installation and one-click PNG clipboard copying, serve Ariami behind HTTPS (for example Tailscale Serve or a reverse proxy with TLS).

### Can't reach `/play/` over LAN or Tailscale

**Likely causes:**

1. A host firewall (macOS Firewall, Windows Defender Firewall, `ufw`) is blocking inbound TCP traffic on port `8080`.
2. The browser device and server are on different networks and Tailscale is disconnected on one side, or your Wi-Fi router has AP/client isolation enabled.
3. The server is running in Docker without publishing port `8080` (or with a mismatched `ARIAMI_PORT` mapping).

**How to confirm:** Test `http://<server-ip>:8080/api/ping` directly in the browser or with `curl`.

**Fix:** Allow inbound TCP on the server's configured port, verify both devices show connected in Tailscale if using a `100.x.y.z` IP, and confirm Docker port publishing (`-p 8080:8080`).

---

## Playback, autoplay, and audio formats

### "Browser blocked autoplay" banner

**Likely cause:** Modern browsers block unmuted `<audio>.play()` calls that are not directly triggered by a click or key press (for example, resuming playback after a page reload, or receiving a remote playback transfer from Ariami Connect while the tab has not been interacted with yet). `AudioController` (`lib/player/services/audio_controller/audio_controller_local_playback.dart`) catches `NotAllowedError` and displays the banner in `PlayerBar` (`lib/player/widgets/player_bar.dart`).

**Fix:** Click the **Play** button in the banner (or press Space after focusing the page). That user gesture unlocks both `<audio>` playback and the Web Audio `AudioContext`. If you want automatic remote handoffs to start immediately on a dedicated browser tab, add your Ariami origin to your browser's site autoplay allowlist.

### A song fails to play or gets skipped automatically

**Likely causes:**

1. The browser cannot decode the original audio codec natively (for example WMA, ALAC on non-Safari browsers, or certain lossless/exotic containers). At High quality, Ariami Web automatically retries the track once with `format=m4a` (`_shouldRetryWebM4a` in `audio_controller_local_playback.dart`); if server-side transcoding is unavailable or fails, playback errors out.
2. The track was deleted or moved on the server (`SONG_NOT_FOUND`), or the audio file is corrupted (`MEDIA_ERR_DECODE` / `MEDIA_ERR_SRC_NOT_SUPPORTED`), triggering automatic skip with a snackbar (`Skipped "<title>"`).
3. Your music folder or external drive is offline on the server (shown by `MusicAvailabilityBanner`).

**How to confirm:** Enable **Settings -> Developer -> Show playback debug info** (`DebugOverlay`) to inspect the active stream format, bitrate, and errors, and check the `/api/stream/...` status code in DevTools -> **Network**.

**Fix:**

- Verify that `ffmpeg` or the bundled `sonic` transcoder is working on your Ariami server so the automatic `m4a` fallback succeeds for browser-unsupported formats.
- If the file moved or was deleted, run a library rescan on the server.

### Medium or Low streaming quality fails or stalls

**Likely cause:** Medium and Low quality modes ask the server to transcode the stream (`format=m4a` on web). If transcoding is broken on the server (missing `sonic` library / `ffmpeg`, read-only temp/cache directory, or all server transcode slots saturated), the stream request fails or times out.

**How to confirm:** Switch **Settings -> Playback -> Streaming quality** back to **High** (original file) for an MP3 or M4A track. If High plays immediately while Medium/Low fail, the issue is server-side transcoding.

**Fix:** Check your Ariami server logs for transcode errors, ensure the server's cache/data directory is writable, or keep Streaming quality set to **High** on fast LAN connections.

### Playback stops or stutters when the tab is in the background

**Likely cause:** Mobile browsers (especially iOS Safari and Android browsers) aggressively suspend background web tabs and Web Audio contexts when the screen locks or you switch apps. Desktop browsers may also throttle background tabs under battery-saver modes.

**Fix:**

- On desktop, exempt your Ariami origin from browser "Memory Saver" / sleeping-tab features.
- On phones, use **Ariami Mobile** for reliable background playback and lock-screen listening.

### Equalizer or music visualizer has no effect or stays still

**Likely causes:**

1. The Web Audio `AudioContext` is still `suspended` before a click/keypress on the page, or `ariami_web_audio.js` failed to load (check for 404s if `--base-href /play/` was wrong).
2. A cross-origin audio stream lacked CORS headers (`Access-Control-Allow-Origin`), causing the browser to output silence or zeroed analyser samples once `crossOrigin = 'anonymous'` is set.
3. System **Reduce Motion** (`MediaQuery.disableAnimations`) is enabled, which slows the visualizer and turns off beat flashes and shake (`lib/player/widgets/music_visualizer.dart`).
4. The browser's WebGL/CanvasKit renderer cannot compile `shaders/music_visualizer.frag`, so the visualizer falls back to the static base colour.
5. You are mirroring another device via Ariami Connect: both the equalizer and the music visualizer apply only while audio is playing locally on this browser.

**How to confirm:** Open DevTools -> **Console** and run `Boolean(window.ariamiWebAudio)` to confirm the bridge loaded. Check for CORS or WebGL shader warnings, and confirm the track is playing on this browser rather than remotely.

**Fix:**

- Click anywhere on the page or toggle Play/Pause to resume the `AudioContext`.
- Make sure Ariami Web is served same-origin at `/play/` (or via `localhost` in dev) so CORS headers allow Web Audio analysis.
- Check **Settings -> Appearance -> Music visualizer** is toggled on and confirm playback is active on this browser.

---

## Ariami Connect, library sync, stats, and imports

### Browser missing from Ariami Connect or remote controls unresponsive

**Likely causes:**

1. The `/api/ws` WebSocket could not connect (often blocked by a reverse proxy missing WebSocket upgrade headers).
2. The browser tab was put to sleep by the OS or browser tab-discarding.
3. You are signed into a different account than your other devices.

**How to confirm:** Check DevTools -> **Network** -> **WS** for an active `101 Switching Protocols` connection to `/api/ws`, and verify the signed-in username under **Settings -> Account**.

**Fix:** Fix reverse-proxy WebSocket forwarding for `/api/ws`, reload the tab to reconnect, and confirm all devices are signed into the same user account.

### Library looks stale or artwork is missing

**Likely causes:**

1. A missed WebSocket update left the cached IndexedDB library snapshot (`ariami` DB -> `kv` store) behind the server's latest `syncToken`.
2. Cached thumbnails in the `artwork` IndexedDB store or an outdated browser session need a refresh.
3. The server's music folder is disconnected (`MusicAvailabilityBanner` appears below the top bar).

**How to confirm:** Reload the page (`LibraryController` replays `/api/v2/changes` on load) and check DevTools -> **Network** for `/api/v2/changes` or `/api/artwork/...` failures.

**Fix:** Reload the tab. If stale artwork or catalog data persists, clear site data for the origin (see [Diagnostics and resetting browser state](#diagnostics-and-resetting-browser-state)) and sign back in to force a clean `/v2/bootstrap` sync.

### Ariami Wrapped unavailable or stats look behind

**Likely causes:**

1. Your Ariami server is running an older version without `/api/v2/listening/wrapped` endpoints (`"Your server needs an update to support Ariami Wrapped."`).
2. You have not reached the server's minimum play threshold for the target year yet.
3. Recent plays are still sitting in the browser's `ariami_listening_events_outbox_v1` queue waiting for the next upload cycle.

**How to confirm:** Open **Settings -> Listening stats** to trigger `refreshAccountStats()` and check whether `/api/v2/listening/wrapped/years` returns `200` in DevTools -> **Network**.

**Fix:** Update your Ariami server to match `ariami_web` (v5.5.0+) and keep the tab online briefly so queued listening events upload.

### Spotify history import rejects selected files

**Likely cause:** `WebSpotifyExportPicker` (`lib/web_host/web_platform_actions.dart`) accepts only unzipped files named `Streaming_History_Audio_*.json` containing a JSON array. Selecting the original `.zip`, `Streaming_History_Video_*.json`, or unrelated JSON files raises an error.

**Fix:** Unzip your Spotify "Extended streaming history" archive first, then select one or more `Streaming_History_Audio_*.json` files in the file picker.

---

## Diagnostics and resetting browser state

### Using the built-in Playback Debug Overlay

1. Open **Settings -> Developer** and turn on **Show playback debug info**.
2. A compact readout chip appears in the bottom-right corner above the player bar showing source type, format/bitrate, buffer headroom, equalizer, and connection state.
3. Click the chip to expand the full diagnostics panel and copy a formatted report (sensitive fields stay masked unless you enable the toggle under **Settings -> General -> Account privacy**).

### Checking browser logs

Open DevTools (`F12` or `Cmd+Option+I` / `Ctrl+Shift+I`):

- **Console**: Look for `NotAllowedError`, CORS messages, WebSocket close codes, or shader errors.
- **Network**: Filter by `Fetch/XHR`, `Media`, and `WS` to inspect `/api/server-info`, `/api/stream-ticket`, `/api/stream/...`, and `/api/ws`.

### Resetting Ariami Web browser state

To wipe all local browser caches, saved preferences, and session tokens without touching anything on your Ariami server:

1. Click **Settings -> Account -> Sign out** (to revoke the session cleanly on the server).
2. Open browser DevTools -> **Application** (Chrome/Edge) or **Storage** (Firefox/Safari).
3. Clear **Local Storage** and delete the **`ariami`** IndexedDB database (or click **Clear site data** for your server's origin).
4. Reload `/play/` and sign back in.
