# Ariami CLI Headless Guide

This guide covers SSH, Raspberry Pi, NAS, and homelab installs, reflecting the CLI's current behaviour in v5.5.0.

## Downloads

Pick the zip for your server from the [GitHub releases page](https://github.com/picccassso/Ariami/releases):

| Zip | For |
| --- | --- |
| `ariami-cli-raspberry-pi-arm64-v<version>.zip` | Raspberry Pi 3/4/5 and any ARM64 Linux box |
| `ariami-cli-linux-x64-v<version>.zip` | Proxmox LXC, NAS, generic x86-64 Linux servers |
| `ariami-cli-macos-arm64-v<version>.zip` | Apple Silicon Macs |
| `ariami-cli-windows-x64-v<version>.zip` | Windows x64 (run `ariami_cli.bat` instead of `./ariami_cli`) |

Linux zips need glibc 2.35+ (Ubuntu 22.04 / Debian 12 / Raspberry Pi OS Bookworm or newer). Each release zip bundles the CLI binary, web dashboard (`web/`), Ariami Web player (`web_player/`), SQLite native library, and Sonic transcoding library.

On macOS, if the zip came through a browser, clear the quarantine flag once:

```bash
xattr -dr com.apple.quarantine <extracted dir>
```

## Quick Start Over SSH

```bash
unzip ariami-cli-raspberry-pi-arm64-v5.5.0.zip   # or the linux-x64 zip
cd ariami-cli-raspberry-pi-arm64-v5.5.0
chmod +x ariami_cli
./ariami_cli start --no-browser
```

On first run, keep the terminal open. Ariami prints setup URLs:

- `This machine`: use this only on the same machine.
- `Same network`: open this from another device on the LAN.
- `Tailscale`: open this from a device signed in to the same tailnet, when Tailscale is detected.

Complete setup in the browser, create the owner account immediately, then use the dashboard QR code to connect mobile clients or open `/play/` to listen in the bundled web player.

## Flags And Environment

| Name | Type | Use |
| --- | --- | --- |
| `--port <port>`, `-p <port>` | flag | Preferred HTTP port before a port is saved. Defaults to `ARIAMI_PORT` when set, otherwise `8080`. During setup, Ariami falls back through `8080` to `8099` when the port was not explicitly requested. An explicit port disables fallback. Normal `start` uses the saved port after setup. |
| `ARIAMI_PORT` | environment | Port the server binds. Used when `--port` is absent; it counts as explicit, so Ariami never falls back to another port. The Docker healthcheck follows it. |
| `--host <address>` | flag | HTTP bind address. Default is `0.0.0.0`. Use `127.0.0.1` or `localhost` only for local-only access. An explicit value is saved for future starts. |
| `--no-browser` | flag | During setup, print URLs and never try to auto-open a browser. This is the normal SSH option. |
| `--verbose` | flag | Show stack traces and extra debug output for startup failures. |
| `ARIAMI_DATA_DIR` | environment | Overrides the default data directory (`~/.ariami_cli`) for that process. Set it consistently for `start`, `stop`, `status`, `reset`, and backups. |
| `ARIAMI_ADVERTISED_HOST` | environment | Overrides the primary host Ariami advertises in setup URLs, server info, and QR codes. Accepts an IP address or DNS hostname. Non-overridden LAN/Tailscale endpoints continue to refresh. |
| `ARIAMI_ADVERTISED_LAN_HOST` | environment | Overrides only the advertised LAN host. Accepts an IP address or DNS hostname; detected Tailscale changes continue to refresh independently. |
| `ARIAMI_ADVERTISED_TAILSCALE_HOST` | environment | Overrides only the advertised Tailscale host. Detected LAN changes continue to refresh independently. |
| `ARIAMI_ADVERTISED_PORT` | environment | Port clients should use when Docker maps a different host port to the bound port, for example `2000:8080`. It leaves the container's bound port unchanged. |
| `ARIAMI_PUBLIC_ORIGIN` | environment | Optional HTTPS origin exposed by a trusted reverse proxy, for example `https://review.ariami.xyz`. Must contain only the origin (no credentials, path, query, or fragment). Secure-origin-aware clients use it for HTTPS API/media traffic and WSS WebSockets. Invalid or non-HTTPS values fail startup. |
| `ARIAMI_CONTAINER` | environment | Set to `1` or `true` to mark the process as running in a container. Docker images set this automatically. |
| `ARIAMI_TRUST_PROXY_HEADERS` | environment | Set to `1` only when a reverse proxy you control fronts Ariami: the server then uses `X-Forwarded-For` for login rate limiting. Leave unset otherwise, since direct clients can forge the header. |
| `ARIAMI_WEB_PLAYER_DIR` | environment | Optional override for the built Ariami Web player directory served at `/play/`. Useful when running from a custom layout. |

Until an owner account exists, the server prints a one-time **setup code** on its console at startup. Creating the owner account from the web dashboard on another device requires that code; a browser on the server machine itself (`http://localhost:<port>`) skips it.

The CLI also has an internal `--server-mode` flag. It runs the server in the foreground for a supervisor. Use it only for service managers such as systemd.

For every flag, config key, and environment variable, see [docs/CLI_REFERENCE.md](docs/CLI_REFERENCE.md) and [docs/CONFIGURATION.md](docs/CONFIGURATION.md).

## Data And Backup

Ariami data lives in `ARIAMI_DATA_DIR` when set, otherwise in `~/.ariami_cli`. Your music files live in the music folder you choose during setup. Ariami stores that folder path in `config.json` without copying your music into the data directory.

Expected data directory contents:

| Path | Purpose |
| --- | --- |
| `config.json` | Setup state, music folder path, server port, bind host, transcode slot override, public account-picker setting, and endpoint aliases. |
| `users.json` | User account records (bcrypt-hashed passwords). |
| `sessions.json` | Active web/mobile sessions. |
| `catalog.db` | Persistent library catalogue database (+ SQLite `-wal`, `-shm`, `-journal` sidecars). |
| `user_library_curation.db` | Per-user library curation rules configured from the dashboard's Accounts tab (+ SQLite sidecars). |
| `metadata_cache.json` | Library metadata cache. |
| `playlist_decisions.json` | Import/ignore choices for suggested playlist folders. |
| `music_discovery.json` | Household music discovery configuration fetched by signed-in clients. |
| `device_names.json` | User-chosen display names for connected devices. |
| `listening_stats.db` | Per-account listening history and stats. |
| `pinned_items.db` | Account-scoped pinned albums and playlists. |
| `hidden_items.db` | Legacy hidden-item database (migrated into `user_library_curation.db`). |
| `playlist_edits.db` | Account-scoped playlist edits. |
| `playlist_images.db` | Custom playlist cover images. |
| `artist_images.db` | Custom artist photos. |
| `user_avatars/` | Uploaded profile pictures. |
| `client_license.txt` | Licence file stored via the dashboard's Ariami TV section. |
| `artwork_cache/` | Generated artwork thumbnails/cache. |
| `transcoded_cache/` | Generated audio transcode cache. |
| `ariami.pid` | Runtime process ID for `status` and `stop`. |
| `server.json` | Runtime server state such as port, PID, and start time. |
| `server.log` | Reserved runtime log path, when present. |
| `autostart.log` | Boot log file created by built-in autostart, when present. |

Back up the whole data directory before upgrades or migrations. At minimum, preserve `config.json`, `users.json`, `sessions.json`, `catalog.db`, `user_library_curation.db`, `metadata_cache.json`, `listening_stats.db`, the account-scoped playlist, pin, and image databases, `user_avatars/`, `artwork_cache/`, and `transcoded_cache/`. `ariami.pid`, `server.json`, `server.log`, and `autostart.log` are runtime state and can be recreated.

Use `./ariami_cli status` to confirm the active data directory before backing it up.

## Update Procedure

1. Stop the server:

   ```bash
   ./ariami_cli stop
   ```

2. Back up the data directory shown by `./ariami_cli status`.
3. Replace the extracted release files with the new release. Keep the data directory intact.
4. Start Ariami again:

   ```bash
   ./ariami_cli start
   ```

5. Verify it:

   ```bash
   ./ariami_cli status
   ```

The `Reachable` line should say the dashboard is responding on the active port.

## Autostart On Boot

The built-in commands are:

```bash
./ariami_cli autostart enable
./ariami_cli autostart status
./ariami_cli autostart disable
```

On Linux and Raspberry Pi OS, this writes an `@reboot` crontab entry for the current user and logs boot output to `autostart.log` in the Ariami data directory. It requires no sudo. macOS uses a LaunchAgent. Windows uses the current user's Run registry key.

The built-in autostart command invokes Ariami with its normal `start` command and omits `ARIAMI_DATA_DIR` from the generated boot entry. If you need a custom data directory at boot, make sure the boot environment sets `ARIAMI_DATA_DIR`, or use a supervisor such as systemd where the environment is explicit.

First-time setup asks whether to enable start-on-boot when stdin is interactive. In non-interactive sessions, Ariami skips the prompt and prints the `ariami_cli autostart enable` command instead.

## systemd Alternative

`autostart` is the built-in path. On servers that already use systemd, you can run Ariami under systemd instead. Pass the hidden `--server-mode` flag so Ariami stays in the foreground and systemd supervises the process directly.

Example unit:

```ini
[Unit]
Description=Ariami CLI
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=ariami
WorkingDirectory=/opt/ariami
Environment=ARIAMI_DATA_DIR=/var/lib/ariami
ExecStart=/opt/ariami/ariami_cli --server-mode --port 8080 --host 0.0.0.0
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

Notes:

- `--server-mode` writes Ariami's PID file and runs the HTTP server in the foreground until it receives a shutdown signal.
- `--port` defaults to `8080` (or `ARIAMI_PORT` when set). In `--server-mode`, port fallback is disabled.
- `--host` is optional. When passed, Ariami saves it in `config.json`.
- `User=` must be able to read the music folder and write `ARIAMI_DATA_DIR`.
- Set `ARIAMI_DATA_DIR` explicitly for service installs so upgrades stay independent of a home directory.
- Pick either the built-in `autostart enable` or a systemd unit, never both at once.

## Security Posture

- Keep Ariami on LAN, Tailscale, or another VPN.
- Avoid port-forwarding Ariami directly to the public internet.
- A deliberately public deployment must sit behind a maintained HTTPS reverse proxy. Set `ARIAMI_PUBLIC_ORIGIN` to its externally reachable origin, bind or publish Ariami's HTTP port only on loopback, and expose only HTTPS publicly. Set `ARIAMI_TRUST_PROXY_HEADERS=1` only when direct access to Ariami's port is blocked and the proxy overwrites (rather than appends to) any incoming `X-Forwarded-For` header. This preserves per-client authentication rate limiting without trusting a client-supplied forwarding header.
- Create the owner account immediately during first setup. The first account is the server admin.
- Authentication is always enabled. If no owner account exists, `status` and the startup banner warn you to create one.
- Startup and status output print URLs, state, and paths only, omitting account passwords, session tokens, and QR registration secrets.
- When bound to `0.0.0.0`, any device that can reach the host and port can load the dashboard login page. Keep the network boundary private.

## Manual Test Checklist

- Fresh first run: start with an empty data directory, run `./ariami_cli start --no-browser`, open the printed URL, choose the music folder, scan, create the owner account, and confirm transition to background.
- Configured restart: run `./ariami_cli stop`, then `./ariami_cli start`, then `./ariami_cli status`.
- SSH/no-GUI run: confirm `--no-browser` prints URLs without trying to open a browser.
- Port in use: occupy port `8080`, run setup without an explicit port, and confirm fallback to another port in `8080` to `8099`.
- Invalid music directory: configure a missing music path and confirm the startup summary marks it `(folder missing!)`.
- No owner account: start with setup incomplete or no users and confirm the auth warning appears.
- LAN and Tailscale access: confirm dashboard URLs and `/play/` work from a LAN browser and, when Tailscale is installed, from a tailnet device.
- Mobile browser dashboard: open the dashboard from a phone browser and sign in.
- Client connect: scan the dashboard QR code with Ariami Mobile and register or log in.
- Graceful shutdown: use Ctrl+C during foreground setup and `./ariami_cli stop` for a background server.
