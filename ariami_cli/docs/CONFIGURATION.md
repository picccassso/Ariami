# Configuration Reference

Everything below is verified against `lib/services/cli_state_service.dart`, `lib/services/container_environment.dart`, `lib/services/server_feature_flag_service.dart`, `lib/services/server_runtime_policy.dart`, and the `ariami_core` helpers they call (`ServerDataLayout`, `TranscodeSlotsPolicy`, `WebPlayerAssetsResolver`, `feature_flags_env.dart`).

## Data directory

The Ariami data directory resolves to:

- `$ARIAMI_DATA_DIR`, if set and non-empty; otherwise
- `~/.ariami_cli` (`$HOME` on Linux/macOS, `%USERPROFILE%` on Windows), falling back to `./.ariami_cli` if neither home variable is set.

(`CliStateService.getConfigDir()`.) Pass the **same** `ARIAMI_DATA_DIR` value to every command (`start`, `stop`, `status`, `reset`, `configure`, `autostart`) targeting a given install.

### Files inside the data directory

| Path | Written by | Purpose |
| --- | --- | --- |
| `config.json` | `CliStateService` | Setup completion flag, music folder path, saved server port, bind host, transcode slot override, public account-picker setting, LAN/Tailscale endpoint aliases. |
| `users.json` | `ariami_core` `UserStore` | User account records (bcrypt-hashed passwords). Chmod `600` on Unix; parent directory chmod `700`. |
| `sessions.json` | `ariami_core` session store | Active web/mobile sessions. |
| `catalog.db` (+ `-wal`, `-shm`, `-journal`) | `ariami_core` `CatalogDatabase` (SQLite, WAL mode) | Persistent library catalogue. |
| `user_library_curation.db` (+ SQLite sidecars) | `ariami_core` `UserLibraryCurationStore` | Per-user library curation rules configured from the dashboard's Accounts tab. |
| `metadata_cache.json` | `ariami_core` `LibraryManager` | Library metadata cache. |
| `playlist_decisions.json` | `ariami_core` `LibraryManager` | Import/ignore decisions for suggested folder playlists. |
| `music_discovery.json` | `ariami_core` `HouseholdMusicDiscoveryStore` | Household-wide music discovery settings (Last.fm API key fetched by signed-in clients). |
| `device_names.json` | `ariami_core` `DeviceNameStore` | User-chosen display names for connected devices. |
| `listening_stats.db` | `ariami_core` `ListeningStatsStore` | Per-account listening history, stats, and imported Spotify history. |
| `pinned_items.db` | `ariami_core` `PinnedItemStore` | Account-scoped pinned albums and playlists. |
| `hidden_items.db` | `ariami_core` `HiddenItemStore` | Legacy hidden-item store (automatically migrated into `user_library_curation.db`). |
| `playlist_edits.db` | `ariami_core` `PlaylistEditStore` | Account-scoped playlist edits. |
| `playlist_images.db` | `ariami_core` `PlaylistImageStore` | Custom playlist cover images. |
| `artist_images.db` | `ariami_core` `ArtistImageStore` | Custom artist photos. |
| `user_avatars/` | `ariami_core` `AriamiHttpServer` | Uploaded profile pictures. |
| `client_license.txt` | `ariami_core` `LicenseFileStore` | Licence file stored by the dashboard's Ariami TV activation card. |
| `artwork_cache/` | `ArtworkService` | Generated artwork thumbnails. |
| `transcoded_cache/` | `TranscodingService` | Generated audio transcode cache. |
| `ariami.pid` | `DaemonService` | PID of the background daemon, used by `status` and `stop`. |
| `server.json` | `DaemonService` | Runtime state: port, PID, bind host, and `started_at` timestamp. |
| `server.log` | *(reserved; see note below)* | Cleared by `reset` if present. Normal `start`/`--server-mode` does not write to it. |
| `autostart.log` | `AutostartService` | Boot output captured by Linux crontab or macOS LaunchAgent when built-in `autostart` is enabled. |

> **`server.log` in practice:** background daemons spawn via `ProcessStartMode.detached` / `setsid` (`lib/services/daemon_service.dart`), detached from stdin/stdout/stderr. The CLI leaves `server.log` untouched in normal background use. See [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md#logs-and-verbosity) for how to capture startup logs.

### Reset scopes

Verified from `lib/services/cli_reset_plan.dart` and `lib/commands/reset_command.dart`:

| Scope | Flag | Removes | Keeps |
| --- | --- | --- | --- |
| Setup/config only | `--setup` | `config.json`, `server.json`, `server.log`, `ariami.pid` | Catalogue and curation databases, accounts, sessions, listening stats, playlists/pins, caches |
| Factory reset | `--factory` | Everything above, plus `users.json`, `sessions.json`, `music_discovery.json`, `metadata_cache.json`, `autostart.log`, `catalog.db` (+ `-wal`/`-shm`/`-journal`), `user_library_curation.db` (+ sidecars), `artwork_cache/`, `transcoded_cache/`; also disables start-on-boot | Your music folder (always protected); if you also want to wipe auxiliary stores such as `listening_stats.db`, `playlist_edits.db`, or `user_avatars/`, remove the data directory manually after stopping the server |

In both scopes, `ariami_core`'s `ResetService` refuses to delete any path that equals, contains, or is contained by your configured music folder (`ariami_core/lib/services/reset/reset_service.dart`).

## `config.json` keys

All keys are read and written by `CliStateService` (`lib/services/cli_state_service.dart`). Missing or unparseable keys/files are treated as unset rather than crashing startup (see [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md#database--config-corruption)).

| Key | Type | Default when absent | Set by |
| --- | --- | --- | --- |
| `setup_completed` | bool | `false` | End of the first-run web wizard. |
| `music_folder_path` | string | *(unset)* | The web wizard, dashboard Server tab, `configure --music-folder`, or `music-folder set`. |
| `server_port` | int | *(unset; falls back to `8080` or the first-run `--port`/`ARIAMI_PORT`)* | First successful bind. Subsequent `start` runs reuse this value (see [`CLI_REFERENCE.md`](CLI_REFERENCE.md#start)). |
| `bind_host` | string | `0.0.0.0` | An explicit `--host` on `start`, or `--host` under `--server-mode`. |
| `transcode_slots` | int | *(unset; auto-selected: `6` on desktop/non-Pi hosts, `5` on Pi 5, `4` on Pi 4, `2` on Pi 3 or unrecognised/older ARM Linux; minimum `1`)* | The web dashboard's Server tab transcode slots dialog (`TranscodeSlotsPolicy`). Requires a server restart to apply. |
| `public_user_picker` | bool | `false` | The web dashboard's Accounts tab sign-in privacy toggle. Off by default because, when on, any LAN/tailnet device can list account usernames and avatars before signing in. |
| `lan_server_alias` | string | *(unset)* | Display alias for the LAN server URL (dashboard Server tab). |
| `tailscale_server_alias` | string | *(unset)* | Display alias for the Tailscale server URL (dashboard Server tab). |

`CliStateService` also accepts legacy camelCase keys `lanServerAlias` and `tailscaleServerAlias` on read and cleans them up on the next save.

## Environment variables

### Networking and deployment

| Variable | Effect |
| --- | --- |
| `ARIAMI_DATA_DIR` | Overrides the data directory (`~/.ariami_cli` by default). |
| `ARIAMI_PORT` | Port the server binds when `--port` is absent. Counts as explicitly requested, disabling the `8080` to `8099` fallback scan. Saved on first run; later `start` runs reuse `server_port` in `config.json`. Invalid values fail startup with `ARIAMI_PORT must be a port number between 1 and 65535`. |
| `ARIAMI_ADVERTISED_HOST` | Single-address override for the host advertised in setup URLs, `/api/server-info`, and QR codes. Explicit LAN/Tailscale overrides below take precedence for their own endpoints. |
| `ARIAMI_ADVERTISED_LAN_HOST` | Overrides the advertised LAN host for same-network devices. |
| `ARIAMI_ADVERTISED_TAILSCALE_HOST` | Overrides the advertised Tailscale host for tailnet devices. |
| `ARIAMI_ADVERTISED_PORT` | Port clients connect on when a container remaps the published port (for example `-p 2000:8080`). Leaves the bound port unchanged. Invalid values outside `1` to `65535` are ignored with a startup warning. |
| `ARIAMI_PUBLIC_ORIGIN` | HTTPS origin exposed by a trusted reverse proxy (for example `https://review.ariami.xyz`). Must be HTTPS origin-only (no path, query, fragment, or credentials); invalid values fail startup. |
| `ARIAMI_CONTAINER` | Set to `1` or `true` to mark the process as containerized. Docker images set this automatically; Ariami also detects `/.dockerenv`. |
| `ARIAMI_TRUST_PROXY_HEADERS` | Set to `1` only when a reverse proxy you control fronts Ariami and overwrites incoming `X-Forwarded-For` headers. Enables per-client login rate limiting behind the proxy. |

### Asset & library overrides (read by `ariami_core`)

| Variable | Effect |
| --- | --- |
| `ARIAMI_WEB_PLAYER_DIR` | Explicit path to the built Ariami Web player directory (containing `index.html`) to serve at `/play/`. Checked first by `WebPlayerAssetsResolver` before standard `web_player/` and `../ariami_web/build/web` locations. |
| `ARIAMI_SONIC_LIB` | Explicit path to the Sonic native library (`libsonic_transcoder.so`, `.dylib`, or `.dll`) when stored outside the standard `lib/` directory next to the executable. |

### Runtime tuning (storage detection)

| Variable | Effect |
| --- | --- |
| `ARIAMI_STORAGE_PROFILE` | Overrides automatic storage-type detection used for cache sizing on Raspberry Pi hosts. Accepted values (case-insensitive): `microsd`/`micro_sd`/`micro-sd`/`sd` for the microSD profile; `externalfast`/`external_fast`/`external-fast`/`ssd`/`fast` for the fast-external profile; `unknown`/`auto` (or any unrecognised value, which logs a warning) falls back to auto-detection. Ignored on non-Pi hosts (`lib/services/server_runtime_policy.dart`). |

### Feature flags (advanced/internal)

Read once at startup by `ServerFeatureFlagService` (`lib/services/server_feature_flag_service.dart`, backed by `ariami_core/lib/utils/feature_flags_env.dart`). Accepted truthy values: `1`, `true`, `yes`, `on` (case-insensitive); anything else is treated as false.

| Variable | Default | Notes |
| --- | --- | --- |
| `ARIAMI_ENABLE_V2_API` | `true` | Enables the catalogue-backed v2 API and catalogue persistence. |
| `ARIAMI_ENABLE_CATALOG_WRITE` | `false` | Catalogue write flag (the v2 API enables catalogue operations when `ARIAMI_ENABLE_V2_API=true`). |
| `ARIAMI_ENABLE_CATALOG_READ` | `false` | Catalogue read flag. |
| `ARIAMI_ENABLE_ARTWORK_PRECOMPUTE` | `false` | Enables background artwork precomputation. |
| `ARIAMI_ENABLE_DOWNLOAD_JOBS` | `true` | **Requires** `ARIAMI_ENABLE_V2_API=true` (enforced at startup). |
| `ARIAMI_ENABLE_API_SCOPED_AUTH_FOR_CLI_WEB` | `true` | Scopes API auth for the CLI's web dashboard. |
| `ARIAMI_ENABLE_CONNECT_PROTOCOL_V3` | `true` | Lets Connect-capable clients negotiate protocol v3; disabling falls back to v2 without client redeployment. |
| `ARIAMI_ENABLE_PUBLIC_USER_PICKER` | `false` | Forces the pre-auth account picker on regardless of `public_user_picker` in `config.json`. |

**Startup invariant:** if `ARIAMI_ENABLE_DOWNLOAD_JOBS` resolves `true` while `ARIAMI_ENABLE_V2_API` resolves `false`, startup fails with:

```text
Invalid feature flag configuration: enableDownloadJobs=true requires enableV2Api=true.
```

Because both default to `true`, this only triggers if you explicitly set `ARIAMI_ENABLE_V2_API=false` while leaving `ARIAMI_ENABLE_DOWNLOAD_JOBS` enabled.

## Runtime tuning: Raspberry Pi & storage detection

`ServerRuntimePolicy` (`lib/services/server_runtime_policy.dart`) detects hardware and storage on every start:

- **Raspberry Pi detection**: only active on Linux ARM/ARM64 (`Platform.version` contains `arm`/`aarch64`). Checks `/proc/device-tree/model` and `/proc/cpuinfo` for Raspberry Pi model strings (distinguishing Pi 5, Pi 4, and Pi 3). Any unrecognised ARM Linux host is conservatively treated as a Raspberry Pi so it gets safe I/O limits; only `ARIAMI_STORAGE_PROFILE` can override the cache sizing half of that tuning.
- **Storage detection** (Pi hosts only): parses `/proc/mounts` for the music folder and data directory separately. `mmcblk` classifies as `microSd`; `nvme` or `/dev/sd*` classifies as `fastExternal`; everything else classifies as `unknown`.

### Download concurrency limits (`selectDownloadLimits`)

| Platform | maxConcurrent | maxQueue | maxConcurrentPerUser | maxQueuePerUser |
| --- | --- | --- | --- | --- |
| macOS (non-Pi) | 30 | 400 | 10 | 200 |
| Other non-Pi (Linux/Windows) | 10 | 120 | 3 | 50 |
| Pi, fast external storage | 6 | 80 | 4 | 30 |
| Pi 5, microSD/unknown | 4 | 50 | 4 | 20 |
| Pi 3/4, microSD/unknown | 4 | 50 | 4 | 20 |

### Cache policy (`selectCachePolicy`)

| Profile | Transcode cache | Artwork cache | Index persist interval | Touch artwork on cache hit |
| --- | --- | --- | --- | --- |
| macOS/Windows (non-Pi) | 4096 MB | 256 MB | 30s | yes, no throttle |
| Other non-Pi | 2048 MB | 256 MB | 30s | yes, no throttle |
| Pi, fast external (Pi 5) | 2048 MB | 256 MB | 30s | yes, no throttle |
| Pi, fast external (Pi 3/4) | 1024 MB | 256 MB | 30s | yes, no throttle |
| Pi, microSD/unknown | 384 MB | 96 MB | 5 minutes | no, throttled to 30 min |

Startup logs the resolved profile on every run:

```text
Storage profile: microSd (music=microSd, state=microSd)
```

## See also

- [`CLI_REFERENCE.md`](CLI_REFERENCE.md): flags that configure port, bind host, and reset behaviour.
- [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md): handling missing, invalid, or corrupted config and databases.
- [`../HEADLESS.md`](../HEADLESS.md) and [`../docker/DOCKER.md`](../docker/DOCKER.md): deployment walkthroughs for these variables.
