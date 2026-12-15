# Client architecture and browser integration

A technical guide to how `ariami_web` is structured, how an Ariami server hosts it at `/play/`, and how the Dart layer bridges to browser APIs (Web Audio, IndexedDB, Media Session, and Service Workers).

## Shared core and host abstraction

`ariami_web` depends on `ariami_core` via a relative path (`path: ../ariami_core` in `pubspec.yaml`), reusing the shared protocol models, search engine (`LibrarySearchEngine`), Ariami Connect client (`AriamiConnectClient`), equalizer preset curves (`equalizer_presets.dart`), voice detector (`VoiceDetector`), listening-event tracker (`ListeningEventTracker`), and Wrapped models.

Inside `ariami_web/lib/`, platform integration is isolated behind the `PlayerHost` contract (`lib/player/services/player_host.dart`). `lib/main.dart` creates the host by calling `createWebPlayerHost()` (`lib/web_host/web_player_host.dart`), which uses conditional `dart.library.js_interop` imports to plug in browser implementations (and safe no-op stubs when compiled outside JS interop):

- **Audio player factory**: `_createWebAudioPlayer()` constructs a `just_audio` `AudioPlayer` and sets `WebCrossOrigin.anonymous` so the Web Audio API graph can read audio samples cleanly.
- **Equalizer and level meter**: `WebAudioEqualizerBackend` and `WebAudioLevelMeterBackend` (`lib/web_host/web_audio_backends.dart`) call `window.ariamiWebAudio` (`web/ariami_web_audio.js`).
- **Media controls**: `WebMediaControlsBackend` (`lib/web_host/web_media_controls_backend.dart`) binds `navigator.mediaSession`.
- **Storage**: `WebLibrarySnapshotStore` and `WebArtworkCacheStore` (`lib/web_host/web_storage.dart`) talk to `window.ariamiStore` (`web/ariami_web_store.js`, backed by IndexedDB), while `PrefsSessionTokenStore` and `PrefsListeningOutboxStore` use `SharedPreferences` (`localStorage`).
- **Platform actions**: `WebStatsShareHandler` (PNG download + secure-context clipboard copy), `WebSpotifyExportPicker` (`file_picker` JSON reader), `detectWebDeviceName()`, `resolveWebSameOriginUri()`, and `updateWebDocumentTitle()` (`lib/web_host/web_platform_actions.dart`).
- **Identity metadata**: `clientType: 'web'`, `deviceIdPrefix: 'web_client_'`, `platformLabel: 'web'`, `statsClientKind: 'web'`.

`PlayerRoot` (`lib/player/screens/player_root.dart`) owns all long-lived controllers (`ConnectionController`, `LibraryController`, `AudioController`, `EqualizerService`, `GaplessPlaybackService`, `AriamiConnectController`, `ThemeController`, `PlayerNavigator`, `MediaControlsService`, `ListeningStatsController`, `LyricsController`, and `MusicDiscoveryController`) and exposes them to the widget tree via `MultiProvider`.

## Server hosting and asset resolution

Ariami servers locate and serve the compiled `ariami_web` bundle through `ariami_core`:

1. **Asset lookup (`WebPlayerAssetsResolver` in `ariami_core/lib/services/server/web_player_assets_resolver.dart`)**: Searches for the first directory containing `index.html` in this order:
   - `ARIAMI_WEB_PLAYER_DIR` environment variable override
   - `<executableDir>/web_player`
   - `<executableDir>/../web_player`
   - `<executableDir>/../Resources/web_player`
   - `<cwd>/web_player`
   - `<cwd>/../ariami_web/build/web`
   - `<cwd>/ariami_web/build/web`
   - Relative to the running `.dart` script (`../ariami_web/build/web` and `web_player`)
2. **Static serving (`_createWebPlayerStaticHandler` in `ariami_core/lib/services/server/http_server_parts/websocket_and_static_part.dart`)**:
   - Wraps `createStaticHandler` with gzip compression (`gzipStaticFiles`) and sets `cache-control: no-cache` on responses so browsers pick up updated builds cleanly.
   - Redirects `/play` to `/play/` (keeping any query string).
   - Serves `/play/<rest>` from the resolved directory; if an extensionless GET/HEAD path misses on disk, it falls back to `index.html` for client-side routing. Missing files with a file extension return `404`.
   - When the server does not mount a separate CLI admin dashboard at `/`, `/` redirects to `/play/` (`_createRootToWebPlayerRedirectHandler`).
3. **Auth middleware exemption (`_authMiddleware` in `ariami_core/lib/services/server/http_server_parts/middleware_and_metrics_part.dart`)**: Requests to `/play`, `/play/*`, and `/` (when no CLI dashboard owns `/`) bypass API token checks so the web player shell can load and prompt for sign-in.
4. **CORS policy (`_corsMiddleware` in `middleware_and_metrics_part.dart`)**: Cross-origin API requests are allowed only for origins matching the server's own `Host` header (same host and port) and for loopback origins (`localhost`, `127.0.0.1`, `::1`), which supports local `flutter run -d chrome` development without opening wildcard CORS.

## HTTP API and real-time WebSocket

All HTTP requests go through `PlayerApiClient` (`lib/player/services/player_api_client.dart`) against `<baseUrl>/api` with a default 12-second timeout, attaching `Authorization: Bearer <sessionToken>` plus `deviceId` and `deviceName` query parameters:

- **Connection and auth**: `/server-info`, `/ping` (also updates `MusicAvailability`), `/connect`, `/auth/login`, `/auth/register`, `/auth/logout`, `/me`, `/me/avatar`
- **Catalog and incremental sync**: `/v2/bootstrap` (cursor-resumable full refresh returning a `syncToken`), `/v2/changes` (delta replay on reload or live update), with fallback to `/v2/albums`, `/v2/songs`, and `/v2/playlists`
- **Playback and lyrics**: `/stream-ticket`, `/stream/{songId}`, and `/lyrics/{songId}`
- **Personal library data**: `/pins`, `/hidden`, `/v2/curation`, `/playlists/edits`, `/playlists/{id}/edit`, `/playlists/{id}/image`, `/v2/artists/images`, `/artists/{name}/image`
- **Listening stats and Wrapped**: `/v2/listening/events`, `/v2/listening/summary`, `/v2/listening/daily`, `/v2/listening/recent`, `/v2/listening/day`, `/v2/listening/period`, `/v2/listening/artists`, `/v2/listening/albums`, `/v2/listening/import-status`, `/v2/listening/wrapped/years`, `/v2/listening/wrapped`, `/v2/listening/reset`
- **Music Discovery**: `/music-discovery/config`, `/music-discovery/wishlist`, `/music-discovery/wishlist/feed`

Real-time updates and Ariami Connect share the WebSocket managed by `AriamiConnectController` (`lib/player/services/ariami_connect_controller.dart`) and `ariami_core`'s `AriamiConnectClient` (`/api/ws`). In addition to Connect playback state, device lists, transfers, and remote commands, the server pushes live notifications that trigger targeted refreshes:

- `sync_token_advanced` -> incremental `/v2/changes` sync in `LibraryController`
- `pins_changed`, `hidden_changed`, `curation_changed`, `playlist_edits_changed`, `artist_images_changed` -> account data refreshes in `LibraryController`
- `listening_stats_updated` -> stats refresh in `ListeningStatsController`

## Web Audio API and JavaScript audio bridge

`web/index.html` loads `web/ariami_web_audio.js` before `flutter_bootstrap.js`. That script patches `document.createElement` for `<audio>` elements so every audio element created by `just_audio_web` gets wired cleanly into a shared Web Audio API graph:

1. Sets `el.crossOrigin = 'anonymous'` on creation so `createMediaElementSource(el)` has CORS permission to process and analyze samples.
2. On `play`, builds (once) a single `AudioContext` feeding a chain of five peaking `BiquadFilterNode` filters (`60, 230, 910, 3600, 14000 Hz`, `Q = 1.4`) connected to `audioCtx.destination`.
3. Taps the post-EQ output into a stereo `ChannelSplitterNode` and two 1024-sample `AnalyserNode` instances (left and right).
4. Listens for `pointerdown` and `keydown` window events (plus `playing`) to resume a suspended `AudioContext` once the user interacts with the page.
5. Disconnects released `<audio>` nodes on `emptied` when `src` is cleared so elements can be garbage collected.

When the moving backdrop or music visualizer is visible, `AudioLevelMeter` (`lib/player/services/audio/audio_level_meter.dart`) enables metering and polls `window.ariamiWebAudio.sampleBands()`. Inside `ariami_web_audio.js`, the `Bands` biquad filter bank splits time-domain left/right samples into 11 RMS energy bands (kick, bass, snare, hi-hats, mid/side, and stereo highs/mids). `AudioLevelMeter` passes those bands into `ariami_core`'s `VoiceDetector`, and `MusicVisualizer` (`lib/player/widgets/music_visualizer.dart`) uploads the resulting uniforms each frame to `shaders/music_visualizer.frag`.

Two web-specific details in `AudioController` (`lib/player/services/audio_controller/audio_controller_local_playback.dart` and `audio_controller_sources.dart`) keep browser playback reliable:

- **Web playlist reset (`_resetWebPlaylist`)**: `just_audio_web` caches playlists under a fixed internal ID; calling `_player.stop()` before loading a new source disposes the previous web player cleanly so old tracks never replay.
- **Format negotiation**: Medium and Low quality requests always pass `format=m4a` on web. At High quality, if decoding fails on a non-API error, `_loadCurrent` retries once with `formatOverride: 'm4a'` so unsupported codecs transcode automatically.

## Browser persistence and caching

Ariami Web splits browser storage across two mechanisms:

- **`SharedPreferences` (`localStorage` on web)**:
  - Session tokens via `PrefsSessionTokenStore` (`player_session_token_<serverKey>`). Plain-HTTP LAN origins do not expose WebCrypto or native keychains, so session tokens live in origin-scoped `localStorage`.
  - Persistent browser device ID (`player_device_id`, prefixed `web_client_`), last username, equalizer settings and custom presets, gapless toggle, theme/appearance choices, sidebar filters, search/quick-jump settings, queue restore state, Wrapped seen flags, and the listening-event outbox (`ariami_listening_events_outbox_v1`).
- **IndexedDB (`web/ariami_web_store.js`, database `ariami` v2)**:
  - `kv` object store: Stores serialized library snapshots (`library:<scope>` and `library:last`) so reloading the page paints the library immediately and replays only `/v2/changes` deltas.
  - `artwork` object store: Caches resized artwork thumbnails (`Uint8List` + timestamp `ts` index) and prunes the oldest entries every 100 writes to stay under **2,500 entries**.
  - IndexedDB works over plain-HTTP LAN and Tailscale origins (where the Cache Storage API is unavailable) and holds far more data than `localStorage`.

## Media Session and PWA service worker

- **Media Session (`lib/web_host/web_media_controls_backend.dart`)**: Binds `play`, `pause`, `stop`, `previoustrack`, `nexttrack`, and `seekto` on `navigator.mediaSession`, updates `playbackState` and `MediaPositionState`, sniffs image MIME types to publish artwork via temporary `Blob` URLs, and revokes old object URLs on track change or disposal.
- **PWA shell (`web/manifest.json`, `web/index.html`, `web/sw.js`)**: `manifest.json` defines standalone display mode scoped to `/play/`. `web/index.html` registers `sw.js` only when `window.isSecureContext` is true. `web/sw.js` intentionally skips non-GET requests, `Range` requests, audio/video destinations, `/api/*` paths, and cross-origin URLs so media streaming and API traffic bypass the service worker completely.
