# Ariami Mobile

Mobile client for Ariami (iOS and Android). Streams and downloads music from an Ariami Desktop, CLI, or Docker server over your local network, Tailscale, or an HTTPS public origin.

## Features

- Stream and download music for offline playback, with HTTP range resume, manual offline mode, and automatic auto-offline on connection loss
- Background playback with lock-screen controls, gapless transitions, and a 5-band native graphic equalizer on both Android and iOS
- Synced and plain lyrics with in-player display, offline lyrics caching, lyrics search, and Instrumental (`INST`) badges
- Queue management, shuffle, repeat, swipe-to-queue, and stackable Play Next
- Google Cast (Chromecast) and **Ariami Connect** for cross-device playback transfer, mirroring, remote volume control, and automatic disconnect failover using real device names
- Adaptive tablet layout with a floating slide-over Now Playing pane and a landscape Turntable Deck with full-height lyrics and queue drawers
- Per-user library curation (**Curate My Library**) to choose specific artists, albums, playlists, and songs from a shared server catalog
- Playlist creation and management, server-synced playlists with non-destructive edits, and synced custom playlist cover art
- Search across albums, songs, playlists, and lyrics, with optional Spotify Mode (instant search focus) and configurable recent-search history
- Artist pages with synced custom artist photos, genre filters, pinned items, and a Liked Songs playlist
- Listening statistics with period breakdowns and shareable image cards, plus **Ariami Wrapped** (interactive year-in-review story, Dossier, mini-games, poster share cards, and an auto-saved playlist)
- Optional Last.fm music discovery with wishlist feeds (Lidarr and plain text) and webhook support
- QR code pairing with manual address entry and invite codes, plus multi-user login and session management
- Network-aware streaming quality (Wi-Fi vs. mobile data), separate download quality presets, and an option to prefer local/cached files when online
- Neutral dark/light/system themes, custom accent colours, cover-art-derived colours, and JSON backup/restore for playlists and stats

## Building

Build from inside a full checkout of the Ariami monorepo: this package depends on `ariami_core` by relative path (`../ariami_core`) and requires the rest of the workspace to resolve.

```bash
cd ariami_mobile
flutter pub get
flutter run                     # Development (debug build)
flutter build apk --debug       # Android debug APK
flutter build ios               # iOS (requires Xcode signing setup)
```

Android release builds (`flutter build apk --release`, `flutter build appbundle --release`) require release signing environment variables configured in Gradle so unsigned or debug-signed release binaries are never produced by accident. `flutter pub get` also pulls in the two vendored forks under `third_party/` (`just_audio` for the native iOS/macOS equalizer and `flutter_chrome_cast` for receiver compatibility). See [docs/BUILDING.md](docs/BUILDING.md) for prerequisites, signing setup, and build options.

## Usage

1. Launch the app and tap through the welcome and network-check screens
2. Scan the QR code from your Ariami server, or enter its address manually
3. If auth is required, create an account or sign in
4. Grant notification and storage permissions when prompted (both can be skipped)
5. Choose whether to include the full server catalog or curate your personal library
6. Browse, stream, and download your music library

## Documentation

Deeper docs live in [`docs/`](docs/README.md):

- [Overview](docs/OVERVIEW.md): what Ariami Mobile is and how it connects to your server
- [Setup](docs/SETUP.md): step-by-step first-run walkthrough
- [Features](docs/FEATURES.md): feature tour grounded in `lib/`
- [Architecture](docs/ARCHITECTURE.md): HTTP API, WebSocket/sync engine, Connect, playback pipeline, and local storage
- [Building](docs/BUILDING.md): prerequisites, vendored forks, and Android/iOS signing
- [Troubleshooting](docs/TROUBLESHOOTING.md): symptom-by-symptom diagnostics and app reset steps
