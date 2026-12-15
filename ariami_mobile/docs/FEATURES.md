# Feature walkthrough

A tour of what is implemented in `ariami_mobile` (v5.5.0), grouped by area, with the source file under `lib/` for each feature so you can check the implementation directly.

## Setup and connection

| Feature | Where |
|---|---|
| Tailscale detection (VPN interface check: `tun`/`tailscale` on Android, `utun` on iOS) with store install links | `lib/services/mobile_tailscale_service.dart`, `lib/screens/setup/tailscale_check_screen.dart` |
| QR pairing scanner with torch toggle and camera-permission recovery UI | `lib/screens/setup/qr_scanner_screen.dart` |
| Manual server address entry with optional invite code | `lib/screens/setup/manual_server_entry_screen.dart` |
| Login and first-account registration matching the server's auth mode | `lib/screens/login_screen.dart`, `lib/screens/register_screen.dart` |
| "Already signed in elsewhere" takeover confirmation before signing the other device out | `lib/screens/login_screen.dart` (`_confirmOtherDeviceTakeover`) |
| Post-setup permission requests (notifications, and storage/media on Android) with skip paths | `lib/screens/setup/permissions_screen.dart`, `lib/services/permissions_service.dart` |
| Real OS device name reporting (Android `DEVICE_NAME`/`Build.MODEL`, iOS `UIDevice.current.name`) | `android/app/src/main/kotlin/app/ariami/mobile/MainActivity.kt`, `ios/Runner/AppDelegate.swift`, `lib/services/api/connection_service.dart` |
| Parallel LAN/Tailscale probing on reconnect and automatic LAN preference in foreground | `lib/services/api/connection_service.dart`, `lib/services/api/endpoint_resolver.dart` |
| Connection diagnostics: route label, active address, LAN/Tailscale addresses, port, version, retry button | `lib/screens/settings/connection_settings_screen.dart` |
| "Disconnect Server" action (with confirmation) that forgets the server, signs out, and deletes local downloads and caches | `lib/utils/server_disconnect.dart` |
| Server music-health banner when the server's music folder is unavailable, empty, or failed its scan | `lib/widgets/music_availability_banner.dart`, `MusicAvailability` in `ariami_core` |

## Library, curation, and playlists

- **Library browsing**: sections for Albums, Songs, and Playlists, with grid/list toggle, a combined mixed view, a downloaded-only filter, and multi-select actions (`lib/screens/main/library/`, `lib/screens/main/library/modals/library_options_sheet.dart`).
- **Per-user library curation (Curate My Library)**: choose between showing the full server catalog (with optional exclusions) or hand-picking specific artists, albums, server playlists, and individual songs for your account. Selections sync via `/api/v2/curation` across devices (`lib/screens/curation/curate_library_screen.dart`, `lib/services/curation/library_curation_service.dart`).
- **Genre filter bar**: filters the library by track metadata genres (`lib/services/library/library_genre_index.dart`, `lib/screens/main/library/widgets/genre_filter_bar.dart`).
- **Artist pages**: top songs and albums per artist, plus custom artist photos that sync to your account (`lib/screens/artist_detail_screen.dart`, `lib/services/artist_image_service.dart`).
- **Pins and Liked Songs**: pin favourite albums and playlists to the top of your library, and heart songs into a Liked Songs playlist (`lib/services/library/library_pin_storage.dart`, `lib/services/playlist_service.dart`).
- **Search and lyrics search**: search across albums, songs, playlists, and song lyrics (`lib/screens/main/search_screen.dart`, `lib/services/search_service.dart`). When library curation is active, a toggle lets you expand a search to the full server catalog. Under **Settings → General**, you can pick **Spotify Mode** (auto-focuses the search bar when opening Search) or **Standard**, and configure the recent searches limit between 5 and 500 (`lib/screens/settings/general_settings_screen.dart`, `lib/services/settings/search_settings_service.dart`).
- **Playlists and synced cover art**: create device-local or account playlists, edit server-synced playlists non-destructively (rename, reorder, add/remove tracks) so edits survive server rescans (`lib/services/playlist_service_server_impl.dart`), and upload custom playlist cover images that sync across your devices (`lib/services/playlist_service_image_sync_impl.dart`).
- **Live library sync**: receives library updates, playlist edits, artist-image changes, and v2 sync-token advances over WebSocket, backed by periodic delta sync and pull-to-refresh (`lib/screens/main/library/library_controller_sync.dart`, `lib/services/sync/library_sync_engine.dart`).
- **Clean Up Playlists**: finds and removes playlist entries for songs that are no longer on the server (`lib/screens/main/settings_screen.dart`, `_cleanUpUnavailableSongs`).
- **JSON backup and restore**: export playlists and stats to a JSON file and restore them in **Merge** or **Replace** mode (`lib/services/import_export_service.dart`, `lib/screens/settings/import_export_screen.dart`).

## Playback, lyrics, and tablet layout

- **Background playback**: lock-screen and notification controls via `audio_service` and `just_audio`, configured with `androidStopForegroundOnPause: false` so background playback and Cast stay alive across pauses and track transitions (`lib/main.dart`, `lib/services/audio/audio_handler.dart`).
- **Gapless playback**: toggleable in **Settings → Playback**; preloads the next track into the native player queue to remove gaps between tracks (`lib/services/audio/gapless_playback_service.dart`, `lib/screens/settings/playback_settings_screen.dart`).
- **Synced and plain lyrics**: view time-synced scrolling lyrics or plain lyrics directly inside the full player (or the tablet full-height lyrics drawer). Tracks tagged as instrumental display an `INST` badge (`lib/services/lyrics/lyrics_service.dart`, `lib/widgets/player/player_lyrics_view.dart`, `lib/widgets/common/track_badge.dart`).
- **Queue management**: reorderable queue screen with remove, clear, and undo (`lib/screens/queue_screen.dart`), swipe-to-queue gestures (`lib/widgets/common/swipe_to_queue.dart`), undoable queue toasts, shuffle, and repeat modes (`lib/services/audio/shuffle_service.dart`, `lib/models/repeat_mode.dart`).
- **Queue-shaping options**: toggle **Play Button Follows Playback**, **Keep My Queue When Tapping a Song**, and **Stack Play Next** in **Settings → Playback** (`lib/screens/settings/playback_settings_screen.dart`).
- **5-band graphic equalizer**: nine built-in presets (Flat, Bass Boost, Treble Boost, Rock, Pop, Jazz, Classical, Vocal, Electronic) plus saved custom presets, implemented natively with `AndroidEqualizer` on Android and the vendored `DarwinEqualizer` fork of `just_audio` on iOS (`lib/services/audio/equalizer_service.dart`, `lib/screens/settings/equalizer_screen.dart`, `third_party/just_audio`).
- **Stream-start stall fallback**: automatically falls back to a downloaded or cached local copy if a network stream takes more than 8 seconds to start (`lib/services/playback_manager_streaming_impl.dart`, `_streamStartStallTimeout`).
- **Google Cast and Ariami Connect v2**: unified behind a single output picker button (`lib/widgets/player/player_output_button.dart`). Google Cast includes a playback watchdog for receiver recovery (`lib/services/cast/chrome_cast_service.dart`, `lib/services/cast/cast_playback_watchdog.dart`). Ariami Connect supports playback transfer, live remote mirroring, remote volume control when the active device supports it, real OS device names, stale-socket recovery, and clean disconnect failover (`lib/services/ariami_connect_controller.dart`).
- **Adaptive tablet layout**: screens at least 600dp wide switch to a tablet navigation rail (`lib/utils/responsive.dart`). Screens 720dp and wider show a floating slide-over **Now Playing** pane with swipe-to-dismiss and auto-hide on scroll (`lib/screens/main_navigation_screen.dart`, `lib/widgets/player/tablet_now_playing_pane.dart`). Landscape full-player layouts switch to the **Turntable Deck**, complete with a remote volume slider, idle mode after 25 seconds, and a full-height right drawer for synced lyrics or the queue (`lib/screens/full_player_screen.dart`, `lib/widgets/player/tablet_turntable_deck.dart`).

## Streaming quality and network awareness

- **Per-network streaming presets**: choose independent quality presets for Wi-Fi and mobile data: High (original source file), Medium (128 kbps), and Low (64 kbps) (`lib/models/quality_settings.dart`, `lib/screens/settings/quality_settings_screen.dart`).
- **Automatic network switching**: monitors Wi-Fi, mobile data, and offline transitions to select the active quality preset (`lib/services/quality/network_monitor_service.dart`).
- **Separate download quality**: choose Original, High (192 kbps), Medium (128 kbps), or Low (64 kbps) for downloads. Transcoded downloads use Opus on Android and M4A on iOS (`lib/services/download/download_manager.dart`).
- **Prefer local/cached files when online**: plays downloaded or cached copies instead of re-streaming when connected (`QualitySettings.preferLocalWhenOnline`, `lib/services/offline/offline_playback_service.dart`).

## Downloads and offline mode

- **Server-coordinated v2 download jobs**: bulk album, playlist, and full-library downloads enqueue through `/api/v2/download-jobs` and stream into a persistent local queue with HTTP byte-range resume (`lib/services/download/download_manager.dart`, `lib/services/download/download_manager_transfer_impl.dart`).
- **Automatic retries and backoff**: retries transient failures up to 3 times with tailored backoff (exponential 2s/4s/8s capped at 30s + jitter for HTTP 429/503, ~3s for HTTP 500, 5s for timeouts/other errors). Terminal errors (400, 403, 404, 410) fail immediately with a clear message (`lib/models/download_task.dart`, `lib/services/download/download_manager_transfer_impl.dart`).
- **Background transfers and interruption recovery**: on Android, backgrounding with active downloads hands transfers to a WorkManager foreground service (`AriamiDownloadWorker.kt`, `AriamiDownloadNotificationService.kt`, `lib/services/download/native_download_service.dart`). Interrupted transfers pause cleanly on connection loss and offer recovery prompts or automatic resume (**Auto-Resume On Launch**) on reconnect/launch (`lib/screens/settings/downloads/downloads_screen.dart`).
- **Cooler Downloads**: paces bulk downloads (capping concurrency at 2 with a 1.5-second slot refill pause) to keep the phone cooler and save battery (`lib/screens/settings/downloads/downloads_screen.dart`, `lib/services/download/download_manager.dart`).
- **Offline lyrics sync**: downloaded songs automatically fetch and store lyrics locally; the Downloads screen app bar also includes a **Refresh lyrics** button to pull newly added lyrics for existing downloads (`lib/screens/settings/downloads/downloads_screen.dart`).
- **Separate song cache and downloads**: automatic stream caching uses an LRU store capped at 500 MB by default (adjustable from 100 to 2000 MB). Explicit downloads live separately and are never auto-evicted (`lib/database/cache_database.dart`, `lib/services/cache/cache_manager.dart`).
- **Manual offline and auto-offline**: toggle **Offline Mode** manually in Settings, or let the app fall back to auto-offline automatically when the server becomes unreachable (`lib/services/offline/offline_playback_service.dart`).

## Stats, Ariami Wrapped, and discovery

- **Listening statistics**: records per-song, per-artist, and per-album plays in local SQLite using `ariami_core`'s counting rule (30 seconds or half the track, whichever is shorter; tracks under 30 seconds count on natural completion) and mirrors them to your server account (`lib/services/stats/streaming_stats_service.dart`, `lib/services/stats/account_stats_service.dart`).
- **Period breakdowns and image export**: browse Day, Week, Month, Year, and All-time stats across songs, artists, and albums, and export a formatted PNG stats card to share (`lib/screens/settings/stats/streaming_stats_screen.dart`, `lib/screens/settings/stats/widgets/stats_share_sheet.dart`).
- **Ariami Wrapped**: interactive year-in-review powered by `/api/v2/listening/wrapped` (including imported history when available on the server). Features an animated story deck with mini-games (song quiz, artist scratch-off foil, track showdown bracket, vinyl spin wheel), Genre DNA, Era DNA, seasonal breakdown, and a 24-hour circadian clock (`lib/screens/settings/stats/wrapped/wrapped_story_screen.dart`, `wrapped_interactive_slides.dart`, `wrapped_extra_games.dart`). Finishing the story opens the **Wrapped Dossier** with an ambient Top-10 soundtrack (which seamlessly hands off into your main playback queue on exit), 8 shareable poster cards (Top 5, Festival, Receipt, Archetype, Genre DNA, Seasons, 24h Clock, Era DNA in card or 9:16 story format), and an auto-saved Wrapped playlist with custom cover art (`wrapped_dossier_screen.dart`, `wrapped_share_cards.dart`, `lib/widgets/library/wrapped_playlist_cover.dart`). During December and January, Wrapped targets the current/just-ended year automatically; you can revisit or preview it anytime from **Settings → Ariami Wrapped**.
- **Recently Played**: chronological listening history grouped by day with quick play and queue actions (`lib/screens/settings/recently_played_screen.dart`).
- **Last.fm music discovery and wishlist**: optional recommendations tuned to your Ariami listening history (`lib/screens/settings/music_discovery_screen.dart`). Supports a server-shared household Last.fm API key, a local key, or a build-time `ARIAMI_LASTFM_API_KEY` dart-define. Save discoveries to a **Wishlist** that auto-prunes items once they appear in your library, exposes token-authenticated Lidarr and plain-text feed URLs (`/api/music-discovery/wishlist/feed`), and supports webhook notifications.

## Account, appearance, and device

- **Profile and Appearance**: view your account, upload or change your synced profile picture (`lib/screens/settings/profile_screen.dart`, `lib/services/profile_image_service.dart`), and open **Appearance** (`Settings → Profile → Appearance`, `lib/screens/settings/appearance_settings_screen.dart`). Defaults to a neutral dark theme, with options for System, Light, Dark, preset or custom accent colours, dynamic or static cover-art colours, and an optional moving backdrop (`lib/services/theme_service.dart`).
- **Device naming**: rename how your phone or tablet appears in Ariami Connect under **Settings → Device Name** (`lib/screens/main/settings_screen.dart`, `_showRenameDeviceDialog`).
- **TV licence relay (Android only)**: relay a TV licence key from the phone to your server without typing on a TV remote (`lib/screens/settings/tv_license_screen.dart`, hidden on iOS).
- **Full local-data reset**: **Disconnect Server** clears downloads, cache, playlists, stats, tokens, and preferences in one step (`lib/utils/app_local_data_reset.dart`). See [TROUBLESHOOTING.md](TROUBLESHOOTING.md#gathering-logs-and-resetting-app-state).
