# Ariami Mobile documentation

Documentation for the `ariami_mobile` package, the iOS and Android streaming client for a self-hosted Ariami server. Every page here is checked against the 5.5.0 source in `lib/`, `ios/`, `android/`, and `pubspec.yaml`, with file paths noted so you can verify details directly in code.

For a quick summary and basic commands, see the package's top-level [`../README.md`](../README.md). This folder goes deeper.

## Contents

- **[OVERVIEW.md](OVERVIEW.md)**: What Ariami Mobile is, who it's for, and how it discovers and connects to an Ariami server.
- **[SETUP.md](SETUP.md)**: Step-by-step first-run setup guide, screen by screen.
- **[FEATURES.md](FEATURES.md)**: Feature walkthrough grounded in the real screens and services under `lib/`.
- **[TROUBLESHOOTING.md](TROUBLESHOOTING.md)**: Symptom-driven troubleshooting guide covering pairing, Wi-Fi/cellular handoffs, iOS Local Network permission, Android cleartext networking, playback, lyrics, Connect, downloads, offline mode, storage, artwork, library sync, logs, and app reset.
- **[BUILDING.md](BUILDING.md)**: Building from source: prerequisites, vendored `just_audio` and `flutter_chrome_cast` forks, Android release signing, and iOS signing notes.
- **[ARCHITECTURE.md](ARCHITECTURE.md)**: How the client talks to the server: HTTP API, WebSocket real-time channel, v2 sync engine, connection management, Ariami Connect, playback pipeline, and local persistence.

## Scope

This folder documents the `ariami_mobile` client package only.
