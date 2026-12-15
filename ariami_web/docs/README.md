# Ariami Web documentation

Documentation for the `ariami_web` package: the Flutter Web browser player served at `/play/` by a self-hosted Ariami server. Everything here is verified against the source in `lib/`, `web/`, `shaders/`, `pubspec.yaml`, and the sibling `ariami_core/` server code, with file paths cited so you can check any detail directly.

For a quick summary and build commands, see [`../README.md`](../README.md). This folder goes deeper.

## Contents

- **[OVERVIEW.md](OVERVIEW.md)**: What Ariami Web is, how an Ariami server hosts it at `/play/`, how same-origin connection and sign-in work, and how it operates inside browser constraints.
- **[FEATURES.md](FEATURES.md)**: Feature walkthrough grounded in the real views, widgets, keyboard shortcuts, audio engine, visualizer, Connect controls, stats, Wrapped, and settings under `lib/`.
- **[ARCHITECTURE.md](ARCHITECTURE.md)**: How `ariami_web` is wired: `PlayerHost`, Web Audio API and IndexedDB JavaScript bridges, `ariami_core` static hosting and CORS rules, HTTP/WebSocket APIs, Media Session, and PWA support.
- **[BUILDING.md](BUILDING.md)**: Building from source, local development with `ARIAMI_DEV_API_ORIGIN`, release builds with `--base-href /play/`, server bundle discovery, and HTTPS reverse-proxy tips.
- **[TROUBLESHOOTING.md](TROUBLESHOOTING.md)**: Symptom, likely cause, how to confirm, and fix for `/play/` 404s, base-href mistakes, CORS, HTTPS/mixed content, autoplay blocks, browser audio codec fallbacks, Web Audio EQ/visualizer issues, Connect drops, and resetting browser storage.

## Scope

This documents the `ariami_web` package only.
