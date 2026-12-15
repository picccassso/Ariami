# Ariami Developer Guide

Guide for building Ariami from source (v5.5.0).

## Prerequisites

- **Dart SDK**: packages declare `^3.5.0`, but compiling the CLI binary uses
  `dart build cli`, which needs **Dart 3.9+** (developed against 3.12)
- **Flutter SDK**: latest stable. The Docker image pins **3.44.0** and the
  release workflows pin **3.44.6**
- **Rust toolchain**: needed to build [Sonic](sonic/), the embedded transcoding
  library (`MP3`, `WAV`, `FLAC`, `M4A`, `AAC`, `ALAC`, `OGG`, `Opus`, `AIFF` →
  `Opus`/`AAC`/`M4A`/`MP3`). The macOS desktop build stops with an error when
  `sonic/` or `cargo` is missing; Windows and Linux warn and skip it when the
  source is absent. A server without Sonic still runs, but medium and low
  quality streaming is unavailable
- **FFmpeg**: optional. Supplies `ffmpeg` for artwork resizing and `ffprobe`
  for reading tags from non-MP3 files and for transcode decisions. Transcoding
  itself runs through Sonic
- **Docker**: optional, for the container image and Raspberry Pi ARM64 releases
- **Platform tools**:
  - Android: Android Studio
  - iOS: Xcode (macOS only)
  - Desktop: Platform-specific build tools

## Setup

```bash
# Install dependencies for all packages
cd ariami_core && dart pub get && cd ..
cd ariami_mobile && flutter pub get && cd ..
cd ariami_web && flutter pub get && cd ..
cd ariami_desktop && flutter pub get && cd ..
cd ariami_cli && flutter pub get && cd ..
```

## Running

### Desktop Server

```bash
cd ariami_desktop
flutter run -d macos    # or linux/windows
```

### CLI Server (with Admin UI and Ariami Web at `/play/`)

```bash
# Build the CLI web admin UI
cd ariami_cli
flutter build web -t lib/web/main.dart

# Optional: build Ariami Web so /play/ is served locally
cd ../ariami_web
flutter build web --release --base-href /play/

# Start the CLI server
cd ../ariami_cli
dart run bin/ariami_cli.dart start
```

### Web Player (Ariami Web)

```bash
cd ariami_web
flutter run -d chrome --dart-define=ARIAMI_DEV_API_ORIGIN=http://localhost:8080
```

### Mobile App

```bash
cd ariami_mobile
flutter run
```

## Building

### Mobile

```bash
cd ariami_mobile
flutter build apk --debug   # or see ariami_mobile/docs/BUILDING.md for signed release APKs
flutter build ios           # iOS
```

### Web Player (Ariami Web)

```bash
cd ariami_web
flutter build web --release --base-href /play/
```

When deploying alongside a server, place the built `ariami_web/build/web/`
output at `web_player/` next to the server executable (or set
`ARIAMI_WEB_PLAYER_DIR` to point to it). In a local checkout, the server checks
`../ariami_web/build/web` automatically. See
[ariami_web/docs/BUILDING.md](ariami_web/docs/BUILDING.md).

### Desktop Server

```bash
cd ariami_desktop
flutter build macos     # or linux/windows
```

### CLI

```bash
cd ariami_cli
flutter build web -t lib/web/main.dart
dart build cli -o build/cli-release
cp build/cli-release/bundle/bin/ariami_cli ./ariami_cli
chmod +x ./ariami_cli
```

Keep `bundle/bin` and `bundle/lib` together when deploying. The executable
loads native libraries (such as `libsqlite3.so`) from the adjacent bundle
library directory, so the resulting binary runs without Dart installed. See
[ariami_cli/REBUILD.md](ariami_cli/REBUILD.md) for clean rebuilds, global
installs, and the Raspberry Pi ARM64 release script
(`ariami_cli/build-pi-release-mac.sh`).

### Sonic (transcoding library)

Low/medium quality transcoding loads Sonic over FFI. Build the shared library
before starting a server if you want transcoding. If you cloned the repo
without submodules, run `git submodule update --init --recursive` first:

```bash
cd sonic
cargo build --release --features aac-fdk --lib
```

> Note: the Sonic transcoder's Rust build does not handle spaces in the repo
> path. Keep your checkout in a path without spaces when compiling Sonic.

The server looks for `libsonic_transcoder.dylib` (macOS),
`libsonic_transcoder.so` (Linux) or `sonic_transcoder.dll` (Windows) in the
loader's default paths, alongside the executable (`lib/`, `Frameworks/`), and in
`sonic/target/release/` relative to the working directory. `ARIAMI_SONIC_LIB`
sets an explicit path or library name that is tried first.

### Docker (CLI server + Ariami Web + Sonic)

Builds the CLI web admin UI, Ariami Web (`/play/`), the CLI binary, and Sonic
in one multi-stage image:

```bash
docker build -f ariami_cli/docker/Dockerfile -t ariami-cli .
```

Run instructions, volumes and security notes are in
[ariami_cli/docker/DOCKER.md](ariami_cli/docker/DOCKER.md).

### Start the CLI server on boot

```bash
./ariami_cli autostart enable    # start automatically on boot
./ariami_cli autostart disable   # stop starting on boot
./ariami_cli autostart status    # show current setting
```

First-run setup also asks this as a y/N prompt when it runs in an interactive
terminal. Each platform uses its standard no-root mechanism: an `@reboot`
crontab entry on Linux/Raspberry Pi, a LaunchAgent
(`com.ariami.cli.plist`) in `~/Library/LaunchAgents` on macOS, and a `Run`
entry (value name `AriamiCLI`) on Windows. The desktop app has an equivalent
"Start at Login" toggle on the Server tab.

### Reset Ariami

Start over without losing your music files:

```bash
./ariami_cli reset              # interactive: setup-only or factory reset
./ariami_cli reset --setup -y   # setup/config only (keeps library + accounts)
./ariami_cli reset --factory -y # factory reset all Ariami data
```

**Setup/config only** clears setup progress, server config and saved
connection details, but keeps the catalogue database and accounts. **Factory
reset** removes the catalogue database, per-user library curation, accounts,
sessions, setup state and library caches, and disables start-on-boot. Both
options stop a running server first and leave your music folder untouched.
Without `-y`, both ask you to type `RESET` to confirm. A few per-account
stores, such as listening stats, pins, hidden items, playlist edits and the TV
licence, live in separate files and survive a factory reset; see
[RESET.md](RESET.md) for the details.

The desktop app has the same two options under **Server tab → Danger Zone →
Reset Ariami**; after a successful desktop reset the app closes so you can
reopen it fresh.

## Troubleshooting

### Build issues
```bash
flutter clean && flutter pub get
```

### Port conflicts
Ariami prefers port **8080**. On a fresh start it tries the rest of the range
up to **8099** when 8080 is busy, then saves the port it settled on. The
Desktop Server runs this fallback on every start; the CLI reuses its saved port
once setup is complete. Check which port is listening with:
```bash
lsof -i :8080
./ariami_cli status
```

To pin a specific port and skip the fallback (the `ARIAMI_PORT` environment
variable does the same):
```bash
dart run bin/ariami_cli.dart start --port 8081
```

### `/play/` returns 404
Build `ariami_web` with `--base-href /play/` (`cd ariami_web && flutter build web --release --base-href /play/`), or set `ARIAMI_WEB_PLAYER_DIR` to the built web player directory.

### Desktop not building
```bash
flutter config --enable-macos-desktop   # or linux/windows
flutter doctor
```

## Raspberry Pi Performance Testing

### Test Environment Setup

**Supported Pi Models:**
- Raspberry Pi 5 (all configurations)
- Raspberry Pi 4 (2GB+ RAM recommended)
- Raspberry Pi 3 works but is transcode-bound. See
  [docs/pi-3-performance-findings.md](docs/pi-3-performance-findings.md)

**Prerequisites:**
- Raspberry Pi OS (64-bit recommended)
- Dart SDK, if you build the CLI on the Pi itself
- Compiled CLI binary (`dart build cli -o build/cli-release` then `cp build/cli-release/bundle/bin/ariami_cli ./ariami_cli`), or the prebuilt ARM64 release zip, which runs without Dart installed

### Performance Test Checklist

Run these tests to validate multi-user performance on Pi:

#### 1. Basic Functionality
- [ ] Server starts without errors
- [ ] Admin web UI and `/play/` web player load in browser
- [ ] QR code generates correctly
- [ ] Mobile app connects via QR scan

#### 2. Single User Tests
- [ ] User registration completes in <2 seconds
- [ ] User login completes in <1 second
- [ ] Library scan completes (note time for your library size)
- [ ] Single stream plays without buffering
- [ ] Transcoding works (if the Sonic library is present)

#### 3. Multi-User Concurrent Tests
- [ ] 2 users can register simultaneously
- [ ] 2 users can login simultaneously
- [ ] 2 users can stream different songs concurrently
- [ ] No audio dropouts during concurrent streaming
- [ ] Dashboard shows correct connected/streaming counts

#### 4. Load Tests
- [ ] 5 concurrent streams (same or different users)
- [ ] Server remains responsive during streaming
- [ ] Memory usage stays stable (check with `htop`)
- [ ] CPU usage acceptable (<80% sustained)

#### 5. Stress Tests
- [ ] Rapid login/logout cycles (10x)
- [ ] Multiple stream ticket requests in quick succession
- [ ] Server recovers gracefully after high load

### Expected Performance Benchmarks

| Operation | Pi 4 (4GB) | Pi 5 |
|-----------|------------|------|
| User registration (bcrypt) | <2s | <1s |
| User login (bcrypt verify) | <1s | <0.5s |
| Session creation | <50ms | <30ms |
| Stream ticket issuance | <10ms | <5ms |
| Concurrent streams (stable) | 3-5 | 5-10 |

### Performance Tips

1. **Bcrypt cost factor**: Default is 10. If registration/login is too slow, consider reducing to 8 (less secure but faster).

2. **Memory management**: the library catalogue lives in SQLite, but the user and
   session stores are JSON kept in-memory. With many users/sessions, monitor RAM usage.

3. **Transcoding**: transcoding runs through Sonic. Lower the transcode slots
   (Server tab → Transcode Slots, or the same dialog in the CLI web dashboard)
   or stick to original quality on a Pi 4 to reduce CPU load.

4. **Storage**: Use fast storage (USB SSD) for music library to improve scan times.

5. **Network**: Wired ethernet recommended for multiple concurrent streams.

### Monitoring Commands

```bash
# CPU and memory usage
htop

# Disk I/O
iotop

# Network connections
ss -tuln | grep 8080

# Server process stats
ps aux | grep ariami

# Check server logs (foreground mode)
./ariami_cli start  # First run shows logs
```

### Known Limitations

- **Pi 4 (2GB)**: May struggle with >3 concurrent transcoded streams
- **SD card storage**: Slower library scans, prefer USB SSD
- **WiFi**: Higher latency than ethernet, may affect streaming quality

### Automated Test Suite

Run the full test suite on Pi to verify implementation:

```bash
(cd ariami_core && dart test)        # pure Dart
(cd ariami_cli && flutter test)
(cd ariami_desktop && flutter test)
(cd ariami_mobile && flutter test)
(cd ariami_web && flutter analyze)
```

The core suite should pass in full. If tests fail on Pi but pass on desktop, check for:
- Timing-sensitive tests (may need tolerance adjustments)
- File system permission issues
- Memory constraints

## Package documentation

- [ariami_core/docs/README.md](ariami_core/docs/README.md)
- [ariami_cli/docs/README.md](ariami_cli/docs/README.md)
- [ariami_desktop/docs/README.md](ariami_desktop/docs/README.md)
- [ariami_mobile/docs/README.md](ariami_mobile/docs/README.md)
- [ariami_web/docs/README.md](ariami_web/docs/README.md)
- [docs/connect/README.md](docs/connect/README.md)
