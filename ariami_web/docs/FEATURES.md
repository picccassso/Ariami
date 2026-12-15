# Feature walkthrough

A walkthrough of what Ariami Web offers, mapped to the actual screens, widgets, and services under `ariami_web/lib/` and `ariami_web/web/`.

Jump to a section:

- [Layout and navigation](#layout-and-navigation)
- [Keyboard shortcuts and queue modifiers](#keyboard-shortcuts-and-queue-modifiers)
- [Browsing, playlists, and library curation](#browsing-playlists-and-library-curation)
- [Search and Spotlight](#search-and-spotlight)
- [Playback, streaming quality, and gapless audio](#playback-streaming-quality-and-gapless-audio)
- [Equalizer, lyrics, and music visualizer](#equalizer-lyrics-and-music-visualizer)
- [Ariami Connect and browser media integration](#ariami-connect-and-browser-media-integration)
- [Listening stats, Ariami Wrapped, and Spotify import](#listening-stats-ariami-wrapped-and-spotify-import)
- [Private Music Discovery](#private-music-discovery)
- [Settings, themes, and diagnostics](#settings-themes-and-diagnostics)

---

## Layout and navigation

`PlayerShell` (`lib/player/screens/player_shell.dart`) arranges the player into three columns over a persistent bottom transport bar:

- **Left column (`LibrarySidebar`, `lib/player/widgets/library_sidebar.dart`)**: A 256 px scrollable library index that collapses to a 76 px cover-only rail (manually via its header toggle, or automatically when viewport width drops below 820 px). It includes an inline filter box, independent kind toggles (**All**, **Playlists**, **Albums**, **Artists**), the **All Songs** entry at the top of the unfiltered list, and multi-select support (`SidebarSelectionController` + `SidebarSelectionBar`).
- **Centre column (`TopBar` + active view)**: Back, Forward, and Home navigation buttons, the global search bar, icon buttons for **Discover music** and **Recently played** (`TopBar`, `lib/player/widgets/top_bar.dart`), a music-folder availability warning banner when the server reports a missing library drive (`MusicAvailabilityBanner`), and the active view with smooth fade-through transitions.
- **Right column (`NowPlayingPanel`, `lib/player/widgets/now_playing_panel.dart`)**: A 300 px collapsible panel shown on viewports 980 px or wider. It switches between **Up next** (the live queue with drag/drop, reshuffle upcoming, and clear actions) and **Lyrics** whenever the current song has lyrics.
- **Bottom bar (`PlayerBar`, `lib/player/widgets/player_bar.dart`)**: A 76 px transport strip whose background fills as the track progresses, with a dedicated 12 px seek strip along its top edge so clicks on buttons never accidentally seek. It holds track info, like button, play/pause, previous/next, shuffle, repeat, volume slider, lyrics toggle, Ariami Connect button, right-panel toggle, and a fullscreen button. Below it, contextual banners appear for browser autoplay blocks or active remote Connect playback.

## Keyboard shortcuts and queue modifiers

`PlayerShell` and `FullNowPlayingView` share keyboard transport handling (`lib/player/screens/player_shell.dart`, `lib/player/widgets/playback_helpers.dart`, `lib/player/widgets/queue_intent.dart`):

| Shortcut | Action |
|---|---|
| `Space` | Play / pause (yields automatically while typing in a text field) |
| `Left` / `Right` | Seek backward / forward by 10 seconds |
| `Up` / `Down` | Increase / decrease volume by 5% |
| `F` | Open the full-screen Now Playing view (when a track is loaded) |
| `Cmd+K` / `Ctrl+K` | Open the Spotlight quick-navigation modal from anywhere |
| `Cmd+F` / `Ctrl+F` | Open the in-page track filter on Album, Playlist, or All Songs views |
| `Esc` | Exit multi-selection, clear active search, or close Spotlight / fullscreen |
| Hold trigger key + `1`-`9` | **Library Quick Jump**: badges sidebar items with numbers to open them immediately (`QuickJumpService`, configurable in Settings > General) |
| `Shift` + Click Play | Add the song, album, artist, or playlist to the end of the queue |
| `Cmd/Ctrl` + Click Play | Insert the selection as **Play next** |
| `Option/Alt` + Click track | Play the song immediately while keeping your existing queue to resume afterward |

## Browsing, playlists, and library curation

- **Home (`BrowseView`, `lib/player/widgets/browse_view.dart`)**: Combines a **Now Playing** hero card (`HomeNowPlaying`), a seasonal **Ariami Wrapped** banner when eligible, **Jump Back In** (`HomeHighlights`), your **Pinned** albums and playlists shelf, **Most Played** (`HomeMostPlayed`), playlists, and an album shelf linking to the full `AlbumsView`.
- **All Songs (`SongsView`, `lib/player/widgets/songs_view.dart`)**: A lazily built alphabetical list of every song in the library, including loose tracks outside albums, with ranked inline filtering and multi-track selection (`TrackSelectionBar`).
- **Album & Artist pages (`AlbumDetailView`, `ArtistDetailView`)**: Tracklists with disc grouping, clickable artist credits (`ArtistCreditLinks`), top songs weighted by your listening stats, albums, "Appears on" compilations, and related playlists. On any artist page you can upload or remove a custom artist photo synced to your account (`pickAndUploadArtistPhoto`).
- **Recently Played (`RecentlyPlayedView`)**: Shows your recent listening activity synced from the server.
- **Playlists (`PlaylistDetailView`, `lib/player/widgets/playlist_detail_view.dart`)**: Full playlist creation, renaming, deletion, custom cover uploads, non-destructive edits on server-imported playlists, an **Add Songs** picker (`AddSongsView`), and **Reorder via Search** (`ReorderViaSearchView`) to quickly move tracks to a target position.
- **Library Curation & Hidden Items (`HiddenItemsSection`, `CurateLibraryDialog`)**: Right-click items to hide them from your library view, or switch between **Include Everything** and **Curated Mode** to pick only the artists, albums, server playlists, and songs you want visible on your account. Curation, pins, hidden items, and playlist edits sync across devices in real time.

## Search and Spotlight

- **Global Search (`SearchView`, `lib/player/widgets/search_view.dart`)**: Typing in the top bar searches across songs, albums, and playlists using `ariami_core`'s `LibrarySearchEngine` (ranked matching with transliteration and keyboard-layout correction). Up/Down arrows highlight song results directly from the search box, Escape clears or steps back, and a **Recent searches** list keeps the last 30 played search results by default (customizable in Settings > General). In Curated Mode, a toggle lets you expand a search to the full server catalog.
- **Spotlight (`SpotlightModal`, `lib/player/widgets/spotlight_modal.dart`)**: Press `Cmd/Ctrl+K` (or click the shortcut badge in the top bar) to jump to songs, albums, artists, playlists, views, and player actions from a centered command palette.

## Playback, streaming quality, and gapless audio

`AudioController` (`lib/player/services/audio_controller.dart` and its part files under `lib/player/services/audio_controller/`) drives playback using `just_audio`:

- **Streaming quality (`PlaybackSection`)**: Choose **High** (original file), **Medium**, or **Low** (server-transcoded). On web, Medium and Low request `format=m4a` for broad browser compatibility.
- **Automatic codec fallback**: If playing an original file at High quality fails to decode in the browser (for example, WMA or an unsupported lossless container), `AudioController` automatically retries the same track with `format=m4a` (`audio_controller_local_playback.dart`) so the server transcodes it on the fly.
- **Gapless playback (`GaplessPlaybackService`)**: Enabled by default. Once the current track has buffered at least 20 seconds of headroom (or finished buffering), `AudioController` fetches a stream ticket for the next track and appends it to the active playlist so album transitions play without gaps.
- **Queue controls**: Toggle **Play button follows playback**, **Keep my queue when tapping a song**, and **Stack Play next** in Settings > Playback. Replacing a queue shows an **Undo** toast (`QueueUndo`), and tracks missing from the server (`SONG_NOT_FOUND`) or unreadable due to file corruption are skipped automatically with a notification snackbar.
- **Playback persistence**: Your queue, track position, shuffle, repeat mode, and volume persist across browser reloads (`audio_controller_persistence.dart`).

## Equalizer, lyrics, and music visualizer

- **5-band Web Audio Equalizer (`EqualizerService`, `EqualizerSettingsPanel`, `web/ariami_web_audio.js`)**: Runs five peaking `BiquadFilterNode` stages at **60 Hz, 230 Hz, 910 Hz, 3.6 kHz, and 14 kHz** (±12 dB range) directly in the browser's `AudioContext`. Includes nine built-in presets from `ariami_core` (**Flat**, **Bass Boost**, **Treble Boost**, **Rock**, **Pop**, **Jazz**, **Classical**, **Vocal**, **Electronic**) plus saving and deleting your own named curves.
- **Synchronized Lyrics (`LyricsController`, `LyricsView`)**: Available in both the right-hand panel and the full-screen player whenever a track carries embedded or sidecar lyrics on the server. Preference persists across tracks without lyrics and resumes automatically on the next track that has them.
- **Full-screen Now Playing (`FullNowPlayingView`, `lib/player/widgets/now_playing_full_view.dart`)**: Opens via the player bar or by pressing `F`. Includes an optional pinned queue drawer, lyrics view, full transport controls, and a 90-second idle mode while playing that fades out chrome to focus on artwork, title, and artist.
- **Moving background and GPU Music Visualizer (`AmbientBackdrop`, `MusicVisualizer`, `shaders/music_visualizer.frag`)**:
  - **Moving background** (Settings > Appearance): A gentle ambient glow backdrop that pulses subtly with the kick drum.
  - **Music visualizer** (Settings > Appearance, off by default with a photosensitivity and battery confirmation dialog): A custom GLSL fragment shader driven by 11 real-time frequency and stereo bands computed in `web/ariami_web_audio.js` and classified by `ariami_core`'s `VoiceDetector` (kicks launch shockwaves, bass warps the fluid, snares ripple, hi-hats sparkle, vocals weave ribbons, and stereo instruments shift colour). It automatically steps down render resolution (from `0.6x` down to `0.25x`) if frames run late and respects system reduced-motion (`MediaQuery.disableAnimations`).

## Ariami Connect and browser media integration

- **Ariami Connect (`AriamiConnectController`, `AriamiConnectSheet`)**: Click the Connect speaker icon in the player bar to view all online devices signed into your account, transfer playback to or from this browser, or rename how this browser appears across your devices (Settings > Account). While another device is active, Ariami Web mirrors its track, progress, and queue and forwards play, pause, seek, skip, volume, and queue edits to it.
- **Browser Media Session (`WebMediaControlsBackend`, `lib/web_host/web_media_controls_backend.dart`)**: Registers `play`, `pause`, `stop`, `previoustrack`, `nexttrack`, and `seekto` handlers with `navigator.mediaSession`, updates position state, and attaches current cover art as a Blob URL so hardware media keys and OS media popups work cleanly.
- **Tab title (`updateWebDocumentTitle`)**: Updates the browser tab title with the active track title, artist, and app name while playing locally, and resets to `Ariami` when paused or mirroring another device.
- **PWA installation (`web/manifest.json`, `web/sw.js`)**: When served over HTTPS or `localhost`, supported browsers offer "Install app" to run `/play/` in a standalone window.

## Listening stats, Ariami Wrapped, and Spotify import

- **Listening Stats (`ListeningStatsSection`, `lib/player/widgets/settings/stats/listening_stats_section.dart`)**: View top songs, artists, and albums across **Day** (with date picker), **Week**, **Month**, **Year**, and **All time**, stepping backward and forward through your history. Click the **PLAYTIME** metric to cycle between hours, minutes, and compact minutes. Export stats cards as PNG images (save download everywhere; copy to clipboard on HTTPS/`localhost`).
- **Ariami Wrapped (`WrappedStoryOverlay`, `WrappedDossierView`)**: Open from Settings or the seasonal Home banner. Plays an interactive multi-slide story with audio previews and mini-games, then opens the Deep-Dive Dossier with charts, auto-saves your yearly Wrapped playlist, and generates downloadable/copyable share cards.
- **Spotify Listening History Import (`SpotifyImportDialog`, `WebSpotifyExportPicker`)**: Upload `Streaming_History_Audio_*.json` files from an unzipped Spotify Extended Streaming History export directly in the browser. Tracks are matched against your server library, added to your account stats, and can be removed later without wiping native Ariami plays when the server supports source-scoped resets.

## Private Music Discovery

Accessible from the top bar (`MusicDiscoveryView`, `lib/player/widgets/music_discovery_view.dart`), Music Discovery is opt-in and uses Last.fm (plus MusicBrainz identity lookup) to suggest music not yet in your library.

- Only selected genre tags and a small set of favourite artist/track names are queried; your full library and history stay private.
- Server owners can share a household Last.fm API key across devices, or individuals can configure a personal key.
- Save suggestions to your **Wishlist**, export wishlist feeds in **Lidarr** or **text** format (`/api/music-discovery/wishlist/feed`), and optionally configure an owner-managed webhook URL.

## Settings, themes, and diagnostics

In `ariami_web`, Settings (`lib/player/widgets/settings_view.dart`) displays the web-relevant sections:

- **General**: Account privacy toggle (masks usernames and server addresses for screenshots/screen-sharing via `SensitiveInfoService`), recent searches limit (Standard 30 or custom), and Library Quick Jump trigger key.
- **Appearance**: **Dark**, **Light**, or **System** theme modes; **Neutral**, **Preset** (8 swatches), **Custom** colour picker, or **Cover art** dynamic tinting (`PaletteGenerator`); **AMOLED black** background; **Moving background**; and **Music visualizer**.
- **Playback**: Gapless playback, Play button follows playback, Keep queue on tap, Stack Play next, 5-band Equalizer, and Streaming quality.
- **Listening stats** and **Ariami Wrapped** launcher.
- **Account**: Signed-in user, server name, origin URL, server version, connection mode, Connect device rename, and Sign out.
- **My Library**: Library curation mode toggle, curation picker dialog, and excluded/hidden items manager.
- **Developer**: Opt-in **Playback debug overlay** (`DebugOverlay`, `lib/player/widgets/debug_overlay.dart`), a compact corner chip showing active stream format/bitrate, buffer headroom, equalizer state, and connection details that expands into a copyable diagnostic report.
