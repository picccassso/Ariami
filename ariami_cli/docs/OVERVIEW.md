# What Is Ariami CLI?

Ariami CLI is the **headless server variant** of Ariami: a self-hosted music streaming server built to run on a Raspberry Pi, NAS, Proxmox LXC, Linux/macOS/Windows server, or Docker host. It ships as a native executable (`ariami_cli`) backed by the shared `ariami_core` server engine, sets up through a browser wizard, and runs in the background as a daemon or in the foreground under systemd or Docker.

This document covers what `ariami_cli` does, who it is for, and how it fits with `ariami_core` and Ariami client apps. See [`README.md`](README.md) for the full documentation set.

## Who it is for

Ariami CLI fits any machine that runs headless (SSH-only servers, Raspberry Pi, NAS boxes, Proxmox/LXC containers) or any host where a background service or Docker container works better than a foreground desktop window.

For a GUI server app on a personal computer, the public monorepo also includes `ariami_desktop`, which is documented separately in its own package.

## What it does

- **First-run web setup wizard**: served directly by the CLI, guiding you through optional Tailscale detection, choosing your music folder, running the initial library scan, creating the owner account, and pairing devices via QR code.
- **Four-tab web admin dashboard**:
  - **Overview**: server status card (online/scanning/music unavailable, LAN and Tailscale addresses), library counts, manual library rescan, owner-only **Upload music** (drag-and-drop or file/folder chooser preserving album folder structure), suggested folder-playlist approval (import/ignore), and Spotify Extended Streaming History import/removal.
  - **Activity**: connected devices table (kick devices, change passwords) and live user activity (auto-refreshed every 5 seconds for owners).
  - **Accounts**: registered users list (add accounts, change passwords, curate per-user library visibility, delete users) and the sign-in privacy toggle for the pre-auth account picker.
  - **Server**: LAN and Tailscale connection URLs with editable display aliases, music folder picker, start-at-boot toggle, transcode slot override, QR device pairing, library rescan, Ariami TV licence activation storage, and setup/factory reset.
- **Bundled Ariami Web player (`/play/`)**: when `web_player/` (built from `ariami_web`) is present, as in all release zips and Docker images, the server hosts the browser music player at `http://<host>:<port>/play/` and adds an **Open Web Player** button in the dashboard header.
- **Persistent SQLite library catalogue**: scans your music folder for tags and artwork into `catalog.db` so restarts skip full rescans (`lib/services/server_media_services_configurator.dart`, `ariami_core/lib/services/catalog/`).
- **Multi-user authentication**: per-account credentials hashed with `bcrypt`, persistent sessions, and IP rate-limited login/registration.
- **On-the-fly transcoding and artwork thumbnails**: bundles the native Sonic library for low/medium quality audio tiers and uses FFmpeg when available for resized artwork thumbnails.
- **LAN and Tailscale networking**: advertises LAN and Tailscale endpoints, supports custom host/port overrides for containers and reverse proxies, and runs a best-effort LAN discovery beacon (UDP `45420` + mDNS `5353`).
- **Daemon and supervisor modes**: daemonizes into the background (`start`, `stop`, `status`), supports native no-sudo `autostart`, and provides foreground `--server-mode` for systemd and Docker.

See [`CLI_REFERENCE.md`](CLI_REFERENCE.md) for every command and flag, and [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md) for verified failure modes and fixes.

## How it relates to `ariami_core`

`ariami_cli` depends on `ariami_core` via a local path dependency (`../ariami_core`). `ariami_core` provides the shared engine: `AriamiHttpServer` (`shelf`/`shelf_router`/`shelf_web_socket`), the library scanner and SQLite catalogue, multi-user auth, transcoding and artwork services, Ariami Connect, listening stats, and LAN/Tailscale discovery.

`ariami_cli` stays thin on top of that engine: CLI argument parsing (`bin/ariami_cli.dart`), daemon and autostart process management (`lib/services/daemon_service.dart`, `autostart_service.dart`), CLI config/state (`lib/services/cli_state_service.dart`), hardware/storage runtime tuning (`lib/services/server_runtime_policy.dart`), and the Flutter web dashboard (`lib/web/`). `lib/server_runner.dart` wires those pieces into `AriamiHttpServer` and runs the server loop.

## How it relates to client apps

Any Ariami client can pair with an Ariami CLI server over LAN, Tailscale, or a reverse-proxied HTTPS origin by scanning the dashboard QR code or entering the server address manually:

- **Ariami Web** (bundled at `/play/`): listen right in a browser with no separate install; see [`ariami_web/docs/README.md`](../../ariami_web/docs/README.md).
- **Ariami Mobile**: Android APK on [GitHub releases](https://github.com/picccassso/Ariami/releases) and iOS on the App Store.

## Target platforms

Verified from `.github/workflows/cli-artifacts.yml`, `.github/workflows/docker-image.yml`, `build-pi-release-mac.sh`, and [`../HEADLESS.md`](../HEADLESS.md):

| Target | Notes |
| --- | --- |
| Linux x64 | Generic x86-64 Linux servers, NAS, Proxmox LXC. Needs glibc 2.35+ (Ubuntu 22.04, Debian 12, or newer). |
| Linux arm64 | Raspberry Pi 3/4/5 and any ARM64 Linux box. Same glibc 2.35+ requirement (Raspberry Pi OS Bookworm or newer). |
| macOS arm64 | Apple Silicon Macs. |
| Windows x64 | Runs via the bundled `ariami_cli.bat` launcher. |
| Docker (`linux/amd64`, `linux/arm64`) | Multi-stage image built from `docker/Dockerfile`, published to `ghcr.io/picccassso/ariami-cli`, and buildable locally per [`../docker/DOCKER.md`](../docker/DOCKER.md). |

Release zips bundle the native Sonic transcoding library (`libsonic_transcoder.so` on Linux), SQLite (`libsqlite3.so`), the dashboard (`web/`), and the Ariami Web player (`web_player/`).

At runtime, the server detects Raspberry Pi hardware and underlying storage type to tune concurrency and cache sizes automatically. See [`CONFIGURATION.md`](CONFIGURATION.md#runtime-tuning-raspberry-pi--storage-detection) and [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md#memory--performance-on-low-end-hardware).

## Under the hood

- **Language/runtime**: Dart + Flutter (`environment: sdk: ^3.5.0` in `pubspec.yaml`), version `5.5.0`.
  - The CLI binary is compiled Dart (`bin/ariami_cli.dart`).
  - The admin dashboard (`lib/web/`) is a Flutter web app built with `flutter build web -t lib/web/main.dart` and served from `web/` (or `build/web/` in dev).
  - The optional bundled web player (`ariami_web`) is built with `flutter build web --release --base-href /play/` and served from `web_player/`.
- **HTTP/WebSocket server**: `shelf`, `shelf_router`, `shelf_static`, and `shelf_web_socket`.
- **Databases**: SQLite via Dart FFI (`catalog.db`, `user_library_curation.db`, `listening_stats.db`, and account-scoped playlist/pin/image databases).
- **Tags & auth**: `dart_tags` for audio metadata extraction; `bcrypt` for password hashing.
- **Transcoding & thumbnails**: bundled Rust Sonic library (`sonic/`) for low/medium audio transcoding (falling back to original files if unavailable); host `ffmpeg` for resized artwork thumbnails (serving original artwork if unavailable).

## See also

- [`README.md`](README.md): index of this documentation set.
- [`CLI_REFERENCE.md`](CLI_REFERENCE.md): every command, flag, and exit code.
- [`CONFIGURATION.md`](CONFIGURATION.md): data directory layout, config keys, and environment variables.
- [`INSTALLATION.md`](INSTALLATION.md): install and deployment paths.
- [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md): symptom -> cause -> fix.
- [`FAQ.md`](FAQ.md): quick answers to common questions.
- Package guides: [`../HEADLESS.md`](../HEADLESS.md), [`../README.md`](../README.md), [`../REBUILD.md`](../REBUILD.md), [`../SETUP.txt`](../SETUP.txt), and [`../docker/DOCKER.md`](../docker/DOCKER.md).
