# Ariami CLI

Headless music server for Ariami, built for Linux servers, Raspberry Pi, NAS boxes, macOS, Windows, and Docker.

## Features

- Background daemon operation (`start`, `stop`, `status`) plus foreground `--server-mode` for systemd and Docker
- Web-based first-run setup wizard and four-tab admin dashboard (Overview, Activity, Accounts, Server)
- Bundled Ariami Web player served at `/play/` with a direct launch button in the dashboard header
- Streaming, library scanning, artwork thumbnails, and Sonic transcoding powered by `ariami_core`
- Multi-user authentication with owner controls: add or delete accounts, change passwords, kick devices, curate per-user library visibility, and monitor live user activity
- Library tools in the dashboard: rescan, drag-and-drop music upload, suggested playlist approval, and Spotify Extended Streaming History import/removal
- Server controls in the dashboard: music folder picker, transcode slots, LAN/Tailscale display aliases, start-at-boot toggle, QR device pairing, Ariami TV licence storage, and reset

## Building

```bash
cd ariami_cli
flutter pub get
flutter build web -t lib/web/main.dart
dart build cli -o build/cli-release
./build/cli-release/bundle/bin/ariami_cli start
```

To also serve the bundled Ariami Web player at `/play/` from a local build:

```bash
cd ../ariami_web
flutter pub get
flutter build web --release --base-href /play/
```

The CLI automatically finds `../ariami_web/build/web` during development, or `web_player/` next to the executable in release packages.

For Linux release archives built from a Mac (bundling the CLI binary, web dashboard, `web_player/`, SQLite, and Sonic transcoding native libraries), run `./build-pi-release-mac.sh` from `ariami_cli/`. It builds the Raspberry Pi/ARM64 zip by default and accepts `--arch amd64` for Linux x64. Each archive includes a root `./ariami_cli` launcher.

## Usage

```bash
./ariami_cli start                  # Start server
./ariami_cli start --no-browser     # Print setup URLs without opening a browser
./ariami_cli start --port 8081      # Preferred setup port
./ariami_cli start --host 127.0.0.1 # Bind to localhost only
./ariami_cli start --verbose        # Show stack traces and extra debug output
./ariami_cli status                 # Show server, reachability, auth, data, and backup status
./ariami_cli help music-folder      # Explain a setup step in plain language
./ariami_cli stop                   # Stop server
./ariami_cli --version              # Print the CLI version

./ariami_cli configure --music-folder /home/user/Music  # Set the library path
./ariami_cli music-folder set /home/user/Music          # Same command, alternate spelling

./ariami_cli autostart enable   # Start the server automatically on boot
./ariami_cli autostart disable  # Stop starting on boot
./ariami_cli autostart status   # Show the current setting

./ariami_cli reset              # Interactive reset menu
./ariami_cli reset --setup      # Reset setup/config only (keep library + accounts)
./ariami_cli reset --factory -y # Factory reset all Ariami data, no prompts
```

By default the server binds to `0.0.0.0`. Normal `start` uses the saved port after setup; before a port is saved, `--port` sets the preferred setup port. When a requested port is busy during setup, Ariami falls back through `8080` to `8099` unless you explicitly passed `--port` or set `ARIAMI_PORT`. Use `--host 127.0.0.1` or `--host localhost` only when other devices should stay blocked.

Set `ARIAMI_DATA_DIR` to move Ariami's data directory from the default `~/.ariami_cli` location:

```bash
ARIAMI_DATA_DIR=/srv/ariami-data ./ariami_cli start --no-browser
```

`status` prints process state, local dashboard reachability, LAN and Tailscale URLs when available, setup state, music folder state, authentication summary, data directory, database/cache names, and a backup reminder.

For SSH, Raspberry Pi, NAS, and homelab installs, see [HEADLESS.md](HEADLESS.md).
For Docker and Compose, see [docker/DOCKER.md](docker/DOCKER.md).

`reset` clears Ariami's local state so you can start over. **Setup/config only** removes setup progress, server configuration, and runtime state (`config.json`, `server.json`, `server.log`, `ariami.pid`) while keeping the catalogue database, accounts, sessions, and caches. **Factory reset** also removes accounts, sessions, the catalogue and curation databases, metadata and music discovery caches, cached artwork, and cached transcodes, and disables start-on-boot. Both stop a running server first, require typing `RESET` to confirm (unless `-y` is passed), and **never touch your music folder**. The dashboard's Server tab offers the same two scopes behind the same typed confirmation; resetting from there stops the server once it finishes, so start it again from the host machine.

`autostart` uses the platform's native mechanism (an `@reboot` crontab entry on Linux/Raspberry Pi, a LaunchAgent on macOS, a `Run` registry key on Windows) and needs no sudo. First-time setup also asks this as a y/N prompt when stdin is interactive. You can change it later from the CLI or the dashboard's Server tab.

## First Run

1. Run `./ariami_cli start` (or `./ariami_cli start --no-browser` over SSH).
2. On an interactive terminal, choose whether Ariami should **start on boot** (y/N).
3. Complete the web wizard: Tailscale (optional) -> music folder -> library scan.
4. **Create the owner account** (the first account is the server admin) and sign in as owner. If you open setup from another device, enter the one-time setup code printed in the server terminal.
5. On native installs, the server transitions to the background automatically and marks setup complete.
6. Scan the QR code with Ariami Mobile to register or log in, or click **Open Web Player** to listen in your browser at `/play/`.

Use `./ariami_cli help` for a short overview, or add `tailscale`, `music-folder`, `scan`, `owner`, or `connect` for help on a specific step. The browser wizard shows the same guidance under its info buttons.

If the browser does not open, use one of the URLs printed by the server. On a headless machine, open the LAN or Tailscale URL from another device that can reach the server.

See [REBUILD.md](REBUILD.md) for rebuild workflows and Linux cross-compilation.

## Documentation

The full documentation set lives in [docs/](docs/README.md):

- [OVERVIEW.md](docs/OVERVIEW.md): what Ariami CLI is and how it fits together
- [INSTALLATION.md](docs/INSTALLATION.md): picking an install path
- [CLI_REFERENCE.md](docs/CLI_REFERENCE.md): every command, flag, and exit code
- [CONFIGURATION.md](docs/CONFIGURATION.md): data directory, `config.json`, environment variables, and Pi tuning
- [TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md): symptom -> cause -> fix
- [FAQ.md](docs/FAQ.md): short answers to common questions
