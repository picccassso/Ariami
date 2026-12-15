# Ariami Desktop

GUI music server for Ariami. It indexes your local music library and streams it
to Ariami mobile, desktop, web, and TV clients. This package is the server and
its admin console; playback happens in the client apps.

Fuller package documentation lives in [docs/](docs/README.md) (overview,
feature walkthrough, architecture, building, and troubleshooting).

## Features

- Automatic library scanning and real-time folder monitoring for MP3, M4A,
  MP4, FLAC, WAV, AIFF, OGG, Opus, WMA, AAC, and ALAC files
- Suggested playlist review on the Overview tab to import or ignore folders
  that look like playlists
- Storage health warnings when an external drive or NAS disconnects, with
  automatic background retries
- System tray integration: closing the window can minimise Ariami to the tray
  so the server keeps running, and the tray menu restores the window or quits
- QR code and one-time manual invite code pairing for client apps
- Bundled Ariami Web player served at `/play/` when packaged or built alongside
  the desktop app, with a direct **Open Web Player** button on the Overview tab
- Multi-user authentication with an owner (admin) account
- Four-tab dashboard (Overview, Activity, Users, Server) with server status,
  library statistics, live download and transcode activity, connected devices,
  and registered users
- Admin controls: add and delete users, change passwords, kick devices, curate
  each user's visible library (Full Library or Curated Mode), and toggle the
  TV account picker
- Custom LAN and Tailscale display aliases on the Server tab
- Server-side audio transcoding powered by Sonic with quality presets
  (original, 128 kbps AAC, 64 kbps AAC) and a configurable transcode-slot limit
- Ariami TV licence activation card on the Server tab
- Spotify listening-history import (and removal) for the owner account
- Start at login, GitHub update notifications, and a two-tier Reset Ariami flow

## Building

Fetch the Rust `sonic/` submodule at the repository root first (used for
low/medium-quality server-side transcoding):

```bash
git submodule update --init --recursive
```

Then build or run the desktop server:

```bash
cd ariami_desktop
flutter pub get
flutter run -d macos            # or linux / windows
flutter build macos --release   # or linux / windows
```

Per-platform prerequisites (including Rust/Cargo, Linux GTK/AppIndicator
packages, and bundling the web player) are in [docs/BUILDING.md](docs/BUILDING.md).

## Usage

1. Launch the app and follow the first-run wizard (Tailscale is optional)
2. Select your music folder and wait for the library scan to finish
3. **Create the owner account** when prompted (the first account becomes the
   server admin)
4. Scan the QR code with Ariami Mobile, or enter the address and manual invite
   code, then **register** or sign in
5. Use the dashboard with **owner sign-in** for admin actions (users, library
   curation, kick device, passwords, and Spotify import)

The owner account is created on the desktop during setup. Once the owner
exists, new mobile accounts register using the token embedded in the server's
QR code or a manual invite code. Both are single-use and expire after
10 minutes; open **Show QR** on the Server tab to mint a fresh one.
