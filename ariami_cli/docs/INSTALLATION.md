# Installation & Deployment Guide

Use this guide to pick the right install path for your server and jump straight to the matching walkthrough.

## Which guide should I follow?

| Your setup | Guide |
| --- | --- |
| Raspberry Pi, NAS, Proxmox LXC, or bare-metal/VM Linux, macOS, or Windows (native install) | [`../HEADLESS.md`](../HEADLESS.md) |
| Short plain-text cheat sheet to keep alongside a release zip | [`../SETUP.txt`](../SETUP.txt) |
| Docker or Docker Compose on any host | [`../docker/DOCKER.md`](../docker/DOCKER.md) |
| Building from source, rebuilding the dashboard or web player, or cross-compiling Linux zips on macOS | [`../REBUILD.md`](../REBUILD.md) |
| Exact flags, config keys, or environment variables | [`CLI_REFERENCE.md`](CLI_REFERENCE.md) and [`CONFIGURATION.md`](CONFIGURATION.md) |
| Fixing startup, networking, scan, or transcoding errors | [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md) |

## Getting a build

Verified from `.github/workflows/cli-artifacts.yml`, `.github/workflows/docker-image.yml`, and `ariami_cli/build-pi-release-mac.sh`:

- **Prebuilt release zips** for Linux x64, Linux arm64 (Raspberry Pi and other ARM64 Linux boxes), macOS arm64, and Windows x64 are published on the [GitHub releases page](https://github.com/picccassso/Ariami/releases). Each zip bundles the CLI binary, dashboard (`web/`), Ariami Web player (`web_player/`), SQLite, and Sonic native libraries.
- **Docker image**: `ghcr.io/picccassso/ariami-cli`, published as a multi-platform manifest (`linux/amd64` and `linux/arm64`) bundling the CLI, dashboard, web player, Sonic, and FFmpeg.
- **Build from source**: follow [`../REBUILD.md`](../REBUILD.md) for a local `dart build cli` executable or a Docker-based ARM64/x64 Linux release zip via `./build-pi-release-mac.sh`.

## The install flow

Whichever platform you choose, the first-run flow is the same:

1. Start the `ariami_cli` executable (or container).
2. Open one of the printed URLs in a browser (`This machine`, `Same network`, or `Tailscale`).
3. Complete the browser wizard: Tailscale (optional) -> choose music folder -> initial library scan -> create owner account.
4. Let native installs transition to the background daemon automatically, or leave the server running in foreground `--server-mode` under systemd or Docker.
5. Connect mobile clients via the dashboard QR code, or open `/play/` (or click **Open Web Player** in the dashboard header) to play music in a browser.

See the [First Run section of `../README.md`](../README.md#first-run) for the step-by-step sequence, and [`CLI_REFERENCE.md`](CLI_REFERENCE.md#start) for how `start` behaves on first run versus later runs.

## Keeping Ariami running

| Method | When to use it | Details |
| --- | --- | --- |
| Built-in `autostart` | Simplest native option; needs no sudo; uses crontab on Linux, LaunchAgent on macOS, or the Run registry key on Windows. | [`CLI_REFERENCE.md`](CLI_REFERENCE.md#autostart-enabledisablestatus), [`../HEADLESS.md`](../HEADLESS.md#autostart-on-boot) |
| systemd unit (`--server-mode`) | Servers already managed with systemd where you want `journalctl` logs and restart policies. Use instead of built-in `autostart`, never alongside it. | [`../HEADLESS.md`](../HEADLESS.md#systemd-alternative) |
| Docker / Docker Compose | Containerized hosts using `restart: unless-stopped` and named `/data` volumes. | [`../docker/DOCKER.md`](../docker/DOCKER.md) |

## Networking decisions up front

Decide how clients will reach your server before first run so setup URLs and QR codes advertise the right addresses:

- **Same machine only**: pass `--host 127.0.0.1`.
- **LAN + Tailscale (typical homelab)**: keep the default `--host 0.0.0.0`. Native installs detect LAN and Tailscale addresses automatically.
- **Docker on Linux**: use `--network host` for automatic IP detection and working LAN auto-discovery (UDP `45420` + mDNS `5353`). See [`../docker/DOCKER.md`](../docker/DOCKER.md).
- **Docker Desktop (macOS/Windows) or bridge-networked containers**: publish the port (`-p 8080:8080`) and set `ARIAMI_ADVERTISED_LAN_HOST` and `ARIAMI_ADVERTISED_TAILSCALE_HOST` (plus `ARIAMI_ADVERTISED_PORT` if remapped). See [`CONFIGURATION.md`](CONFIGURATION.md#networking-and-deployment).
- **Public deployment behind your own HTTPS reverse proxy**: set `ARIAMI_PUBLIC_ORIGIN`, bind or publish HTTP on loopback only, and set `ARIAMI_TRUST_PROXY_HEADERS=1` only if your proxy overwrites `X-Forwarded-For`. See the Security sections of [`../HEADLESS.md`](../HEADLESS.md#security-posture) and [`../docker/DOCKER.md`](../docker/DOCKER.md#security-notes).

If clients have trouble connecting, [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md#clients-cant-connect) walks through every case.

## Updating an existing install

For native installs (full checklist in [`../HEADLESS.md`](../HEADLESS.md#update-procedure)):

```bash
./ariami_cli stop
# Back up the data directory printed by `./ariami_cli status`
# Replace the extracted release files with the new release (keep the data directory)
./ariami_cli start
./ariami_cli status   # Confirm Reachable reports yes
```

For Docker, pull or rebuild the new image and recreate the container while keeping the `/data` volume mounted. See [`../docker/DOCKER.md`](../docker/DOCKER.md#update-without-losing-data).
