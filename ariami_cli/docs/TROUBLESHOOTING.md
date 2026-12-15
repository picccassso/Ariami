# Troubleshooting

Every symptom below is tied to real code in v5.5.0: an error string, exit code, log line, or fallback behaviour. Paths are relative to `ariami_cli/` unless prefixed with `ariami_core/`. When hitting an issue not listed here, run the command in the foreground with `--verbose` to capture a full stack trace.

## Contents

- [First, get more detail](#first-get-more-detail)
- [Startup failures (general)](#startup-failures-general)
- [Port already in use / can't bind](#port-already-in-use--cant-bind)
- [Music library & upload problems](#music-library--upload-problems)
- [Web Player (`/play/`) unavailable](#web-player-play-unavailable)
- [Clients can't connect](#clients-cant-connect)
- [Login, pairing, and rate-limiting problems](#login-pairing-and-rate-limiting-problems)
- [Database & config corruption](#database--config-corruption)
- [Docker-specific pitfalls](#docker-specific-pitfalls)
- [Raspberry Pi / arm64 specifics](#raspberry-pi--arm64-specifics)
- [Memory & performance on low-end hardware](#memory--performance-on-low-end-hardware)
- [Transcoding & audio format problems](#transcoding--audio-format-problems)
- [Logs and verbosity](#logs-and-verbosity)
- [Reset & recovery gotchas](#reset--recovery-gotchas)
- [Windows-specific quirks](#windows-specific-quirks)

---

## First, get more detail

- Run `ariami_cli status` first. It checks process state, live HTTP reachability on `127.0.0.1:<port>/api/server-info`, setup/auth/music-folder state, and the resolved data directory (`lib/services/server_status_service.dart`).
- During first-run setup, `ariami_cli start --verbose` runs in the foreground and prints stack traces directly to your terminal. Once setup completes, `start` daemonizes without capturing output (see [Logs and verbosity](#logs-and-verbosity)). To watch a configured install start up, stop it and run `ariami_cli --server-mode --port <saved port> --verbose` in the foreground, pressing Ctrl+C when done.
- Check the `Data:` line in `ariami_cli status` to verify whether `ARIAMI_DATA_DIR` or `~/.ariami_cli` is active.

---

## Startup failures (general)

**Symptom:** startup prints:

```text
ERROR: Ariami server failed to start
<cause line>
```

and exits `1`.

**Likely cause:** `ServerRunner._formatStartupError` (`lib/server_runner.dart`) formats the failure line as follows:

| Cause line | Meaning | Fix |
| --- | --- | --- |
| `Port <n> is already in use. Choose another port with --port or free the port.` | Port fallback was disabled (explicit `--port`, `ARIAMI_PORT`, or `--server-mode`) and that port is busy. | See [Port already in use / can't bind](#port-already-in-use--cant-bind). |
| `Could not bind ports 8080-8099. Free a port or run: ariami_cli start --port 9000` | Every port in the fallback range is busy. | Same section. |
| `Web UI assets were not found. See the guidance above.` | Built dashboard assets (`web/` or `build/web/`) were not found in any candidate path. | Inspect the `Checked these locations:` list printed right above this error (`lib/services/web_assets_resolver.dart`). In dev, run `flutter build web -t lib/web/main.dart` inside `ariami_cli/`. In a release zip, run `./ariami_cli` from inside the extracted folder rather than moving the binary alone. |
| `Permission denied while accessing Ariami data. Check permissions on <dir> and the ARIAMI_DATA_DIR environment variable.` | The running user cannot read/write the data directory. | Fix ownership/permissions on that directory, or set `ARIAMI_DATA_DIR` to a writable path. |
| `Cause: Invalid startup configuration: enableV2Api=true requires catalog repository availability. Failed to initialize catalog at <path>` | `catalog.db` failed to open (corruption or permissions). | See [Database & config corruption](#database--config-corruption). |
| `Cause: Invalid feature flag configuration: enableDownloadJobs=true requires enableV2Api=true.` | `ARIAMI_ENABLE_V2_API=false` was set while `ARIAMI_ENABLE_DOWNLOAD_JOBS` remained enabled. | Unset both variables or disable download jobs too. See [`CONFIGURATION.md`](CONFIGURATION.md#feature-flags-advancedinternal). |
| `Cause: <error>` | Another unhandled startup error (for example an invalid `ARIAMI_PUBLIC_ORIGIN`). | Re-run with `--verbose` for a stack trace. |

---

## Port already in use / can't bind

**Symptom:** startup fails to bind, or `status` prints `Reachable: NO` while the process is running.

**How port selection works** (`ariami_core` `ServerPortPolicy.buildCandidates`, called from `lib/server_runner.dart`):

- When neither `--port` nor `ARIAMI_PORT` is explicitly set during setup, Ariami tries the saved port (if any), then the default port (`8080`), then `8080` through `8099` sequentially.
- Passing `--port` or setting `ARIAMI_PORT` disables fallback completely.
- `--server-mode` (background daemon, systemd, Docker) always disables fallback and retries binding with exponential backoff (100ms, 200ms, 400ms, ..., up to 10 attempts), printing `Port <n> in use, retrying in <ms>ms (attempt <k>/10)...` to ride out the foreground-to-background handoff (`bin/ariami_cli.dart`).
- When fallback moves to another port, Ariami prints `Port <attempted> was in use, so Ariami started on <actual>.` and reminds you to rescan the QR code (unless `ARIAMI_ADVERTISED_PORT` is set).

**How to confirm:** check `ariami_cli status` for the active port, or run `lsof -i :8080` (Linux/macOS) to see what holds it.

**Fix:**

- Free the port, or pick a free port on first run with `ariami_cli start --port 9000`.
- On an already-configured native install, stop the server, update `server_port` in `config.json`, and start again.
- Under `--server-mode` (systemd/Docker), if all 10 retries (~51s) fail and the process exits `1`, another service owns that port.

---

## Music library & upload problems

### Music folder not found / permission denied (setup or `configure`)

**Symptom:** `ariami_cli configure --music-folder <path>` prints `Error: <message>` (`ariami_core/lib/services/setup/music_folder_path_helper.dart`):

| Message | Meaning |
| --- | --- |
| `Path is required` | Empty path. |
| `Path does not exist on the server` | The path does not exist on the server's filesystem (common when pasting a client-side path). |
| `Permission denied: cannot read this folder` | The OS user running Ariami cannot list the directory. |
| `Path is not a directory` | The path points to a file instead of a folder. |

**How to confirm:** run `ls -la <path>` as the same OS user running Ariami. In Docker, remember the container path is `/music`, not the host path.

**Fix:** use the server-side path, fix directory permissions for the Ariami user, or fix the Docker bind mount.

### Music folder disappeared after configuration

**Symptom:** startup and `status` show `(folder missing!)`, for example `Music:     /mnt/music (folder missing!)`. The dashboard shows `Server online · Music unavailable`.

**What happens:** the server stays online, marks music availability `unavailable`, pauses folder watching, keeps the existing catalogue intact, and re-probes the path every 30 seconds, rescanning automatically once the folder becomes readable again (`ariami_core/lib/services/library/library_manager/`).

**Fix:** remount the external drive or NAS share (and ensure it mounts before Ariami starts at boot), or point Ariami at the updated path via the dashboard Server tab or `ariami_cli configure --music-folder <path>`.

### Scan finds zero tracks (or far fewer than expected)

Check these four scanner rules (`ariami_core/lib/services/library/file_scanner.dart` and `library_scanner_isolate.dart`):

1. **Supported extensions only** (case-insensitive): `.mp3`, `.m4a`, `.mp4`, `.flac`, `.wav`, `.aiff`, `.ogg`, `.opus`, `.wma`, `.aac`, `.alac`. Formats like `.dsf` or `.ape` are skipped.
2. **Hidden/dot directories are skipped**, along with all files beneath them. Any path component starting with `.` excludes that subtree.
3. **Symlinks are not followed** (`followLinks: false`). Symlinked music roots or album folders will not be scanned.
4. **Unreadable subdirectories are skipped** and recorded as scan errors while the rest of the library finishes scanning.

**How to confirm:** inspect files with `find <music folder> -type f | head` and check unreadable directories with `find <music folder> -type d ! -readable`.

### Dashboard "Upload music" fails or rejects files

- **Owner-only**: uploading via the Overview tab (or dragging files onto the dashboard) requires signing in as an admin/owner account.
- **Accepted file types**: audio files in `FileScanner.supportedExtensions`, lyrics sidecars (`.lrc`, `.txt`), and cover art (`.jpg`, `.jpeg`, `.png`, `.webp`). Hidden paths (`.` segments) and unsupported files are ignored or rejected (`ariami_core/lib/services/library/library_upload_paths.dart`).
- **Read-only mount in Docker**: the default Docker examples mount `/music:ro`. Uploading from the browser requires mounting `/music` read-write and ensuring uid `10001` has write permission on the host directory.

---

## Web Player (`/play/`) unavailable

**Symptom:** the dashboard header does not show the **Open Web Player** button, the startup banner omits the `Web Player:` line, or `/play/` returns 404.

**Cause:** `WebPlayerAssetsResolver` (`ariami_core/lib/services/server/web_player_assets_resolver.dart`) could not find a directory containing `index.html` in any of its candidate paths:
1. `$ARIAMI_WEB_PLAYER_DIR` (if set)
2. `<exeDir>/web_player`, `<exeDir>/../web_player`, `<exeDir>/../Resources/web_player`
3. `<cwd>/web_player`, `<cwd>/../ariami_web/build/web`, `<cwd>/ariami_web/build/web`
4. (Dev `dart run` only) `<packageRoot>/../ariami_web/build/web`, `<packageRoot>/web_player`

**Fix:**
- **Release zip / Docker**: verify `web_player/index.html` exists in the extracted release folder (or `/opt/ariami/web_player/index.html` in Docker) and run the launcher from the release directory.
- **Local source build**: build `ariami_web` with the `/play/` base href (`cd ariami_web && flutter build web --release --base-href /play/`), or set `ARIAMI_WEB_PLAYER_DIR` to the built folder, then restart `ariami_cli`.

---

## Clients can't connect

Work through these checks in order:

### 1. Bound to localhost only

If `bind_host` in `config.json` (or `--host`) is `127.0.0.1` or `localhost`, the startup banner prints a note that other devices cannot connect (`lib/services/startup_summary.dart`). **Fix:** restart with `ariami_cli start --host 0.0.0.0`.

### 2. Firewall blocking the port

Test from another device with `curl -v http://<server-ip>:<port>/api/ping`. A hang or timeout points to a host firewall (`ufw`, `firewalld`, Windows Defender Firewall). **Fix:** allow inbound TCP on the bound port (default `8080`) for private/LAN networks.

### 3. Docker networking mode mismatch

- **Linux hosts**: use `--network host` (`network_mode: host` in Compose) so Ariami detects real LAN/Tailscale IPs and answers LAN auto-discovery (UDP `45420`, mDNS `5353`).
- **Docker Desktop (macOS/Windows) or bridge mode**: publish the port (`-p 8080:8080`) and set `ARIAMI_ADVERTISED_LAN_HOST` / `ARIAMI_ADVERTISED_TAILSCALE_HOST` (plus `ARIAMI_ADVERTISED_PORT` if remapped, e.g. `-p 2000:8080`). Remember broadcast/multicast discovery does not cross Docker's bridge network.
- Confirm with `docker inspect --format '{{.NetworkSettings.IPAddress}}' ariami` vs. what clients attempt to reach. See [`../docker/DOCKER.md`](../docker/DOCKER.md).

### 4. Advertised address wrong or missing

If `status` or the setup banner shows no reachable LAN/Tailscale address, set `ARIAMI_ADVERTISED_LAN_HOST` and/or `ARIAMI_ADVERTISED_TAILSCALE_HOST` explicitly (`lib/services/advertised_endpoint_resolver.dart`). Otherwise Ariami auto-detects LAN interfaces and queries the `tailscale` CLI (`lib/services/cli_tailscale_service.dart`).

### 5. Reverse proxy / `ARIAMI_PUBLIC_ORIGIN`

`ARIAMI_PUBLIC_ORIGIN` must be an HTTPS origin with no path, query, fragment, or credentials; invalid values fail startup. See [`CONFIGURATION.md`](CONFIGURATION.md#networking-and-deployment) and [`../HEADLESS.md`](../HEADLESS.md#security-posture).

---

## Login, pairing, and rate-limiting problems

### "Too many failed auth attempts"

**Symptom:** login or registration returns HTTP 429 (`Too many failed auth attempts. Try again in <n> minute(s).` or `Too many failed login attempts. Try again in <n> minute(s).`).

**Cause:** `/api/auth/login` and `/api/auth/register` rate-limit per client IP: **5** failed attempts trigger a **15-minute** cooldown (`ariami_core` `AuthService.maxLoginAttempts` / `rateLimitCooldown`). A `403` from a bad or expired registration code also counts.

**Behind a reverse proxy:** without `ARIAMI_TRUST_PROXY_HEADERS=1`, Ariami ignores `X-Forwarded-For` and rate-limits by the proxy's IP, so every user behind the proxy shares one bucket. Set `ARIAMI_TRUST_PROXY_HEADERS=1` only when your reverse proxy directly fronts Ariami and overwrites any incoming `X-Forwarded-For` header.

**Fix:** wait out the 15-minute window, or configure `ARIAMI_TRUST_PROXY_HEADERS=1` behind your trusted proxy.

### No owner account / cannot finish setup remotely

Until an owner account exists, the server prints a one-time setup code on its console (`lib/server_runner.dart`):

```text
No owner account exists yet.
First-time setup code: XXXX-XXXX
Enter it in the dashboard when creating the owner account from another device (not needed on this machine).
```

Creating the first account from another device requires this code; `http://localhost:<port>` on the server itself does not. **Fix:** read the code from your terminal, `journalctl -u <unit>`, or `docker logs ariami`.

### QR code / invite link expired

Registration tokens embedded in dashboard QR codes expire after **10 minutes** (`_registrationTokenTtl` in `ariami_core/lib/services/server/http_server.dart`). **Fix:** reopen or refresh the dashboard's **Connect a device** QR screen instead of reusing an old screenshot.

### Port changed after fallback

If port fallback moved Ariami to a different port without `ARIAMI_ADVERTISED_PORT` set, startup prints `Rescan the QR code if you previously connected on port <old>.` Re-pair or update the port on connected clients.

---

## Database & config corruption

### `config.json` corrupted or unreadable

`CliStateService._readConfig` (`lib/services/cli_state_service.dart`) treats JSON parse errors as an empty config without crashing. Setup appears incomplete, port/bind host reset to defaults, and the music folder path is cleared, while your library and accounts remain on disk.

**Confirm:** `python3 -m json.tool ~/.ariami_cli/config.json`.
**Fix:** restore `config.json` from backup, or re-configure with `ariami_cli configure --music-folder <path>` and run `ariami_cli start`.

### `users.json` corrupted or unreadable

`UserStore` logs `UserStore: Error loading users.json: <error>` and starts with an empty in-memory account list, making the server look uninitialized (the first-time setup code reappears).

**Fix:** restore `users.json` from backup before creating new accounts, then restart Ariami. Run `ariami_cli reset --factory` only if you want to discard accounts and start fresh.

### `catalog.db` (or `user_library_curation.db`) failed to initialize / corrupted

**Symptom:** startup fails with `Invalid startup configuration: enableV2Api=true requires catalog repository availability. Failed to initialize catalog at <path>`.

**Cause:** unclean shutdown (power loss, `kill -9`, container crash) or wrong file permissions. SQLite runs in WAL mode with a 5-second busy timeout (`ariami_core/lib/services/catalog/catalog_database.dart`).

**Confirm:** stop Ariami and run `sqlite3 ~/.ariami_cli/catalog.db "PRAGMA integrity_check;"` (expect `ok`).

**Fix:** stop Ariami, delete `catalog.db` along with its `-wal`, `-shm`, and `-journal` sidecars, then start Ariami so it rebuilds the catalogue from a fresh scan while keeping your accounts intact. (If `user_library_curation.db` is corrupted, remove it and its sidecars the same way and re-apply curation rules in the Accounts tab.)

---

## Docker-specific pitfalls

Verified against `docker/Dockerfile` and [`../docker/DOCKER.md`](../docker/DOCKER.md):

- **Non-root user (uid `10001`)**: only `/data` is writable by default. Named Docker volumes get the right ownership automatically; host bind mounts for `/data` need `chown -R 10001 /path/to/data`.
- **Music mount permissions**: `/music` must be readable by uid `10001` (world-readable files work). Keep `:ro` for read-only safety, or mount read-write (writable by uid `10001`) if you want dashboard browser uploads.
- **Bridge vs. host networking**: broadcast/multicast discovery cannot cross Docker's bridge network. Use `--network host` on Linux, or set advertised-host variables on Docker Desktop.
- **Checking a running container**: `docker run ... ariami-cli status` runs in a separate container and will not see a running server. Use `docker exec ariami /opt/ariami/bin/ariami_cli status` (or `docker logs ariami`).
- **Healthcheck**: polls `http://127.0.0.1:${ARIAMI_PORT:-8080}/api/ping` every 30s (5s timeout, 30s start period, 3 retries). If `docker ps` shows `unhealthy`, inspect `docker logs ariami`. Also ensure `-p` maps to the same container port as `ARIAMI_PORT` when using bridge mode.
- **Baked-in container env**: the image sets `ARIAMI_CONTAINER=1` and `ARIAMI_DATA_DIR=/data`. Point your volume at `/data` rather than overriding `ARIAMI_DATA_DIR`.

---

## Raspberry Pi / arm64 specifics

- **glibc 2.35+ required**: Linux/Pi release binaries require Ubuntu 22.04, Debian 12, Raspberry Pi OS Bookworm, or newer. Older OS images fail immediately with `GLIBC_2.3x not found`.
- **Unrecognised ARM64 Linux treated as Pi**: `ServerRuntimePolicy.isRaspberryPi()` conservatively applies Pi limits on any unrecognised ARM Linux host (see [`CONFIGURATION.md`](CONFIGURATION.md#runtime-tuning-raspberry-pi--storage-detection)). Cache sizing can be adjusted with `ARIAMI_STORAGE_PROFILE`, and transcode slots can be overridden from the dashboard Server tab.
- **USB SSD detected as microSD**: storage detection checks `/proc/mounts` for `mmcblk` vs. `nvme`/`/dev/sd*`. If a USB bridge or LUKS/LVM mapper hides the device name, set `ARIAMI_STORAGE_PROFILE=externalfast`.
- **Run via the release launcher**: keep the extracted zip intact and start via `./ariami_cli` so bundled `lib/libsonic_transcoder.so`, `lib/libsqlite3.so`, `web/`, and `web_player/` resolve cleanly.
- Measured Pi 3 throughput and cold vs. warm transcode timings are documented in [`../../docs/pi-3-performance-findings.md`](../../docs/pi-3-performance-findings.md).

---

## Memory & performance on low-end hardware

On microSD-backed Raspberry Pis, Ariami intentionally lowers transcode cache (384 MB), artwork cache (96 MB), cache-index persistence (5 min), artwork hit-touch frequency (30 min throttle), download concurrency (4 concurrent), and default transcode slots (`2` on Pi 3, `4` on Pi 4, `5` on Pi 5) to protect microSD cards from wear and I/O stalls.

**Confirm:** check `Storage profile: <profile> (music=<type>, state=<type>)` and `Transcode slots:` in startup output. If you have an SSD attached but see `microSd`, set `ARIAMI_STORAGE_PROFILE=externalfast`. Cold low/medium transcodes are the main CPU bottleneck on Pi 3/4, while original-quality streaming stays smooth (see [`../../docs/pi-3-performance-findings.md`](../../docs/pi-3-performance-findings.md)).

---

## Transcoding & audio format problems

### Low/medium quality plays at original quality

**Symptom:** startup prints `⚠ Sonic not available - audio transcoding disabled (will serve original files)` instead of `✓ Sonic available - audio transcoding enabled` (`lib/services/server_media_services_configurator.dart`).

**Cause:** `libsonic_transcoder.so` (Linux), `libsonic_transcoder.dylib` (macOS), or `sonic_transcoder.dll` (Windows) was not found in the expected loader paths (`ariami_core/lib/services/transcoding/src/transcoding_service_environment.dart`).

**Fix:** re-extract the release zip intact and launch via `./ariami_cli`, set `ARIAMI_SONIC_LIB` to the library path, or rebuild the Docker image.

### Artwork thumbnails are not generated

**Symptom:** startup prints `⚠ FFmpeg not found - artwork thumbnails disabled (original artwork only)`.

**Cause:** `ffmpeg` is not on `PATH` for the Ariami user (the Docker image bundles `ffmpeg`; native installs use the host binary).

**Fix:** install `ffmpeg` on the host, or keep using original unresized artwork. Audio playback is unaffected.

---

## Logs and verbosity

- **Foreground setup (`start` before setup finishes)**: prints directly to your terminal; `--verbose` adds stack traces on fatal errors.
- **Background daemon (`start` after setup finishes)**: spawned detached (`ProcessStartMode.detached` / `setsid`) with no captured stdout/stderr (`server.log` is not written). To inspect startup logs, stop the server and run `ariami_cli --server-mode --port <saved port> --verbose` in the foreground.
- **Built-in `autostart`**: Linux crontab and macOS LaunchAgent append stdout/stderr to `autostart.log` in the data directory (`lib/services/autostart_service.dart`). Windows Run registry entries do not capture output.
- **systemd**: check `journalctl -u <unit>`.
- **Docker**: check `docker logs ariami`.

---

## Reset & recovery gotchas

- `reset` stops a running server first and aborts (exit `1`) if stopping fails, preventing edits while SQLite files are open.
- Both scopes require typing exact `RESET` unless `-y`/`--yes` is passed.
- The configured music folder is never deleted; any protected path is reported as `• Skipped <path> (protected music library path).`
- `reset --factory` disables start-on-boot automatically.
- Resetting from the dashboard's Server tab stops the server 750ms after sending the HTTP response (`lib/services/server_host_controls.dart`), so start Ariami again from the host machine.
- Any path that fails to delete is listed under `! Could not remove <path>: <error>`.

---

## Windows-specific quirks

- **No `SIGTERM` handling on Windows**: Ariami watches `SIGINT` (Ctrl+C) only (`lib/services/server_lifecycle_service.dart`), and `ariami_cli stop` terminates the PID via `taskkill /F`.
- **Launcher**: run `.\ariami_cli.bat` from the extracted release folder (`bin\ariami_cli.exe` sits behind `ariami_cli-launcher.bat`).
- **Start on boot**: uses `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` (`AriamiCLI`), which launches when that user signs in.
- **SmartScreen & Firewall**: choose "More info" -> "Run anyway" on the first launch if prompted, and allow access on private networks in Windows Defender Firewall so LAN devices can reach the server.
