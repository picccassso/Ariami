# Ariami CLI - Rebuild & Packaging Commands

## Quick Rebuild (Web Dashboard)

```bash
cd ariami_cli
flutter build web -t lib/web/main.dart
```

Then hard refresh the browser: **Cmd+Shift+R** (macOS) or **Ctrl+Shift+R** (Windows/Linux).

If you also changed the bundled Ariami Web player (`ariami_web/`), rebuild it with the `/play/` base href:

```bash
cd ariami_web
flutter build web --release --base-href /play/
```

---

## Full Clean Rebuild

```bash
cd ariami_cli
flutter clean
flutter pub get
flutter build web -t lib/web/main.dart
```

Then in the browser:
1. Open DevTools (`Cmd+Option+I` / `F12`)
2. Right-click the refresh button and choose **"Empty Cache and Hard Reload"**

---

## Nuclear Option (Everything Fresh)

```bash
cd ariami_cli

# Stop any running server first
dart run bin/ariami_cli.dart stop  # or Ctrl+C if running in foreground

# Remove all build artifacts
flutter clean
rm -rf build/
rm -rf .dart_tool/

# Reinstall dependencies
flutter pub get

# Rebuild web UI
flutter build web -t lib/web/main.dart

# Restart the server
dart run bin/ariami_cli.dart start
```

Then open a fresh **Incognito/Private window** to bypass browser caching.

### Optional: Reset Config (Start Fresh Setup)

```bash
# Safer option: stops a running server first and protects your music folder
dart run bin/ariami_cli.dart reset --factory
```

You can also delete the data directory manually (`rm -rf ~/.ariami_cli/`, or `$ARIAMI_DATA_DIR` if set) after stopping the server. Both clear the saved music folder path, server settings, accounts, sessions, catalogue and curation databases, caches, and the PID file.

---

## One-Liner for Terminal

```bash
cd ariami_cli && flutter clean && flutter pub get && flutter build web -t lib/web/main.dart
```

---

## Compile to Standalone Executable

Build a standalone binary that runs without Dart installed:

```bash
cd ariami_cli

# Build dashboard web UI first
flutter build web -t lib/web/main.dart

# Optional: build the bundled Ariami Web player served at /play/
(cd ../ariami_web && flutter pub get && flutter build web --release --base-href /play/)

# Compile CLI to native executable
dart build cli -o build/cli-release

# Run the bundled executable
./build/cli-release/bundle/bin/ariami_cli start
```

Keep the generated `bundle/bin` and `bundle/lib` directories together when deploying. The executable loads native assets (such as `libsqlite3.so` on Linux, `libsqlite3.dylib` on macOS, and `sqlite3.dll` on Windows) from the adjacent bundle `lib/` directory.

To install globally while preserving that layout (and copying the web assets alongside it):

```bash
dart build cli -o build/cli-release
sudo mkdir -p /opt/ariami-cli
sudo cp -R build/cli-release/bundle/. /opt/ariami-cli/
sudo cp -R build/web /opt/ariami-cli/web
sudo cp -R ../ariami_web/build/web /opt/ariami-cli/web_player
sudo ln -sf /opt/ariami-cli/bin/ariami_cli /usr/local/bin/ariami_cli

# Then run from anywhere
ariami_cli start
```

---

## Build a Linux Release (ARM64 or x64)

Build Linux release zips from a Mac using Docker. The default target is ARM64 for Raspberry Pi; pass `--arch amd64` (or `amd64`) to build the `linux-x64` zip instead.

### Prerequisites

- Docker Desktop installed and running
- Flutter SDK installed on macOS
- The `sonic/` submodule checked out (used to build `libsonic_transcoder.so`)
- The sibling `ariami_web/` directory present (used to build `web_player/`)
- `SETUP.txt` present in `ariami_cli/`

### First-Time Docker Setup

Install Docker Desktop if needed:
1. Download from https://www.docker.com/products/docker-desktop
2. Install and start Docker Desktop
3. Verify with `docker --version`

### Build Release Package

```bash
cd ariami_cli

# Make build script executable (first time only)
chmod +x build-pi-release-mac.sh

# Build the ARM64 Raspberry Pi zip (default)
./build-pi-release-mac.sh

# Or build the Linux x64 zip
./build-pi-release-mac.sh --arch amd64
```

The script performs these steps:
1. Verifies matching versions across all four sources (see below)
2. Cleans previous builds
3. Runs `flutter pub get` and builds the dashboard web UI natively on macOS
4. Compiles the Linux CLI binary and `ariami_web` (`--base-href /play/`) inside Docker (`--platform linux/arm64` or `linux/amd64`)
5. Builds `libsonic_transcoder.so` for the same architecture inside a Rust Docker container
6. Packages the launcher, binary, `web/`, `web_player/`, `libsqlite3.so`, `libsonic_transcoder.so`, and `SETUP.txt` into `ariami-cli-raspberry-pi-arm64-v<version>.zip` (or `ariami-cli-linux-x64-v<version>.zip`)
7. Verifies the target architecture of the CLI binary, SQLite library, and Sonic library, plus the presence of `web_player/index.html`

### Apple Silicon vs. Intel Macs

Apple Silicon (M1/M2/M3/M4) is ARM64, the same architecture as Raspberry Pi, so Docker runs the `linux/arm64` build natively without emulation. On Intel Macs, or when building `--arch amd64` on Apple Silicon, Docker uses emulation (slower, same output).

### Output Layout

The generated zip contains:

- `ariami_cli`: launcher for the bundled Linux executable
- `bin/ariami_cli`: compiled Linux executable (ARM64 or x64)
- `web/`: built Flutter admin dashboard UI
- `web_player/`: built Ariami Web player served at `/play/`
- `lib/libsqlite3.so`: bundled SQLite native library for the catalogue
- `lib/libsonic_transcoder.so`: bundled Sonic library for low/medium transcoding
- `SETUP.txt`: condensed plain-text install instructions

### Updating Version

`build-pi-release-mac.sh` reads the version from `ariami_cli/pubspec.yaml` and refuses to build if any of these four sources disagree:

1. `ariami_cli/pubspec.yaml`
2. `ariami_core/pubspec.yaml`
3. `ariami_core/lib/app_version.dart` (`kAriamiVersion`)
4. `ariami_web/pubspec.yaml`

Update all four to the same version before running `./build-pi-release-mac.sh`.

### Troubleshooting

- **"Docker is not running"**: Open Docker Desktop and wait for the whale icon in the menu bar to settle.
- **"Cannot connect to Docker daemon"**: Restart Docker Desktop and check Docker Desktop -> Settings -> Resources.
- **First build is slow**: The initial run pulls the Flutter and Rust Docker images; subsequent runs reuse the local image cache.

---

## Why Recompilation Is Needed

Flutter web compiles Dart to static JavaScript bundles. Picking up Dart changes requires:
1. **Recompilation**: `flutter build web` produces updated JS bundles.
2. **Cache busting**: browsers aggressively cache static JS files.
3. **Server restart** (when asset directories moved): the CLI resolves `build/web/` and `web_player/` at startup.

A plain browser refresh only reloads cached bundles.
