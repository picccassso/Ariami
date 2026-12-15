# Ariami Web

Browser music streaming player for Ariami. Your Ariami server hosts it at `/play/`, so you can open your library and listen from any modern desktop or mobile browser without installing a separate client.

## Features

- Streams your library straight from your Ariami CLI, Docker, or Desktop server with selectable streaming quality (High original, Medium, or Low transcoded) and automatic M4A fallback when a browser cannot decode a source codec natively
- Gapless playback with speculative next-track preloading, full queue management, shuffle, repeat, and queue undo
- 5-band Web Audio API equalizer (60 Hz to 14 kHz) with nine built-in presets and saved custom curves
- Full-screen Now Playing view with synchronized lyrics, an optional kick-reactive moving backdrop, and an opt-in GPU fragment-shader music visualizer driven by real-time 11-band audio analysis
- **Ariami Connect** support: transfer playback to or from your other signed-in Ariami devices, mirror remote playback, control remote queues, and rename your browser device
- Browser Media Session integration for OS media keys, lock-screen controls, and live browser-tab now-playing titles
- Full library browsing: Home highlights, Albums, All Songs, Artists (with custom artist photo uploads), Recently Played, and server-synced Playlists (create, edit, add songs, reorder via search, custom covers)
- Library curation ("Include Everything" or "Curated Mode"), hidden items, and synced pins
- Fuzzy search across songs, albums, and playlists, plus a `Cmd/Ctrl+K` Spotlight quick launcher, `Cmd/Ctrl+F` in-page track filtering, and `1-9` library Quick Jump shortcuts
- Listening stats (day, week, month, year, and all-time views), **Ariami Wrapped** (interactive story deck, deep-dive dossier, preview audio, and share cards), and Spotify Extended Streaming History import
- Optional Last.fm-backed Music Discovery with saved wishlists and Lidarr/text feed exports
- Dark, Light, System, Preset, Custom, and dynamic Cover-Art themes, plus AMOLED black
- IndexedDB caching for library snapshots and artwork thumbnails so reloads start fast over LAN and Tailscale
- Installable PWA manifest and service worker when served over HTTPS or `localhost`

## Usage

1. Start your Ariami server (CLI, Docker, or Desktop) with the bundled web player assets.
2. Open `http://<server-address>:8080/play/` (or your HTTPS reverse-proxy origin at `/play/`) in your browser.
3. Sign in with your Ariami account.
4. Browse, search, and stream your music library.

## Building

Build from inside a full checkout of the monorepo: `ariami_web` depends on `ariami_core` by relative path (`../ariami_core`).

```bash
cd ariami_web
flutter pub get

# Local development against a running Ariami server on port 8080
flutter run -d chrome --dart-define=ARIAMI_DEV_API_ORIGIN=http://127.0.0.1:8080

# Production bundle hosted by an Ariami server at /play/
flutter build web --release --base-href /play/
```

See [docs/BUILDING.md](docs/BUILDING.md) for SDK prerequisites, server asset resolution, and reverse-proxy deployment notes.

## Documentation

Full package docs live in [`docs/`](docs/README.md): an [overview](docs/OVERVIEW.md), a [feature walkthrough](docs/FEATURES.md), [architecture notes](docs/ARCHITECTURE.md), [build and deployment instructions](docs/BUILDING.md), and a [troubleshooting guide](docs/TROUBLESHOOTING.md).
