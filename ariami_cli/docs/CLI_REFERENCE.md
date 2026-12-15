# CLI Reference

Every command, flag, and exit code below comes from the argument parser in `bin/ariami_cli.dart` and the command classes in `lib/commands/`.

## Global usage

```text
ariami_cli <command> [options]
```

Top-level flags parsed by `ArgParser` in `bin/ariami_cli.dart`:

| Flag | Abbr | Meaning |
| --- | --- | --- |
| `--help` | `-h` | Show built-in usage text and exit `0`. |
| `--version` | `-v` | Print `Ariami CLI version <version>` (from `kAriamiVersion`) and exit `0`. |
| `--port <port>` | `-p` | Server port. Defaults to `ARIAMI_PORT` when set, otherwise `8080`. |
| `--host <address>` | | HTTP bind address. Default `0.0.0.0`. |
| `--no-browser` | | During setup, print URLs and never auto-open a browser. |
| `--verbose` | | Show stack traces and extra debug output for startup failures. |
| `--server-mode` | | **Hidden/internal.** Runs the HTTP server in the foreground for a supervisor (systemd, Docker). |
| `--setup` | | Used with `reset`: setup/config only. |
| `--factory` | | Used with `reset`: factory reset all data. |
| `--yes` | `-y` | Used with `reset`: skip the typed `RESET` confirmation prompt. |

An explicit `--port`, or an `ARIAMI_PORT` value, counts as explicitly requested and disables the `8080` to `8099` fallback scan. First run and `--server-mode` use it directly; a normal `start` after setup reuses the saved `server_port` in `config.json` (see [`start`](#start)).

Running with no command prints `Error: No command specified.` to stderr, prints usage, and exits `2`. An unknown command prints `Error: Unknown command "<command>"` and exits `2`.

## Commands

### `start`

```text
ariami_cli start [--port|-p <port>] [--host <address>] [--no-browser] [--verbose]
```

- **First run (setup incomplete)**: runs the server **in the foreground**. On an interactive terminal (and not piped from `/dev/null`), it asks `Start Ariami automatically on boot (after restart, etc.)? [y/N]:`. Non-interactive sessions skip the prompt and print a reminder to run `ariami_cli autostart enable` later (`lib/commands/start_command.dart`). It prints setup URLs (`This machine`, `Same network`, and `Tailscale` when detected) and opens a browser unless `--no-browser` is passed. When the web wizard completes, the process transitions into a background daemon and the foreground process exits.
- **Subsequent runs (setup complete)**: spawns the server **in the background** and returns immediately with a startup banner (PID, dashboard/LAN/Tailscale URLs, `Web Player` URL when bundled, data directory, music folder, and auth state).
- If the server is already running, prints `Ariami CLI server is already running.` and returns `0`.
- `--port`/`-p` (or `ARIAMI_PORT`) applies before a port is saved during first run. Once setup saves `server_port` in `config.json`, later `start` runs reuse that saved port and ignore `--port`. To move an existing native install to a new port, stop it, edit `server_port` in `config.json`, and start it again. See [`CONFIGURATION.md`](CONFIGURATION.md) and [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md#port-already-in-use--cant-bind).
- `--host`, when explicitly passed, is saved to `config.json` (`bind_host`) for future starts.
- `--verbose` also propagates to background starts (forwarded to the spawned `--server-mode` child).

### `stop`

```text
ariami_cli stop
```

Sends `SIGTERM` (Unix) or `taskkill /F` (Windows) to the PID recorded in `ariami.pid`, waits 500ms, and deletes the PID file (`lib/services/daemon_service.dart`). Prints `Ariami CLI server is not running.` if no matching process is running. Passing any flag exits `2`.

### `status`

```text
ariami_cli status
```

Prints a live health-check snapshot (`lib/services/server_status_service.dart`): CLI version, process state (with PID and uptime when running), local HTTP reachability (`http://127.0.0.1:<port>/api/server-info` with a 2-second timeout), reported server version if it differs from the CLI's, LAN/Tailscale URLs, setup completion, music folder path (flagging `(folder missing!)` if absent), account count, active data directory, config/database/cache names, a backup reminder, and a `Next:` hint line. If the snapshot fails to collect, prints the CLI version and `Server:    status unavailable`. Passing any flag exits `2`.

### `help [topic]`

```text
ariami_cli help
ariami_cli help tailscale
ariami_cli help music-folder
ariami_cli help scan
ariami_cli help owner
ariami_cli help connect
```

Prints plain-language setup guidance (`lib/services/cli_guidance.dart`). With no topic, prints an overview plus the topic list above. An unknown topic prints `Error: unknown help topic "<topic>".` and exits `2`. More than one topic prints `Error: help accepts at most one topic.` and exits `2`.

### `configure --music-folder <path>`

```text
ariami_cli configure --music-folder /home/user/Music
```

Sets the music folder path without using the web wizard. Validates that the path exists, is a directory, and is readable (`ariami_core/lib/services/setup/music_folder_path_helper.dart`):

- Prints `Music folder saved: <path>` on success.
- Prints `Error: --music-folder requires a path.` if blank (exits `0`).
- Prints `Error: <validation message>` plus a hint for missing paths or permission failures (exits `0`).

Omitting `--music-folder` prints `Error: configure requires at least one option.` with usage and exits `2`. `--music-folder` is the only option accepted by `configure`.

### `music-folder set <path>`

```text
ariami_cli music-folder set /home/user/Music
```

Alternate spelling of `configure --music-folder`, running the same `ConfigureCommand` underneath (`bin/ariami_cli.dart`). An unknown subcommand or missing/blank path prints a usage error and exits `2`. Validation errors print the same output as `configure` and exit `0`.

### `autostart [enable|disable|status]`

```text
ariami_cli autostart enable
ariami_cli autostart disable
ariami_cli autostart status
```

Defaults to `status` when no action is given. `on` and `off` work as synonyms for `enable` and `disable`. Uses the platform's native no-sudo mechanism (`lib/services/autostart_service.dart`):

| Platform | Mechanism |
| --- | --- |
| Linux | `@reboot` crontab entry for the current user (tagged `# ariami-cli-autostart`), appending stdout/stderr to `autostart.log` in the data directory. |
| macOS | LaunchAgent plist at `~/Library/LaunchAgents/com.ariami.cli.plist` with `RunAtLoad`, logging to `autostart.log`. |
| Windows | `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` registry value named `AriamiCLI`. |

An unsupported platform prints `Start-on-boot is not supported on this platform.` and exits `0`. A failed enable/disable prints `ERROR: Could not enable/disable start-on-boot.` and exits `1`. An unknown action prints `Error: unknown autostart action "<action>".` and exits `1`. Passing any flag exits `2`.

### `reset [--setup | --factory] [--yes|-y]`

```text
ariami_cli reset                 # interactive menu
ariami_cli reset --setup         # setup/config only, keeps library + accounts
ariami_cli reset --factory -y    # factory reset, no prompts
```

With no scope flag, shows an interactive menu (`1` setup-only, `2` factory, `3` cancel) and requires typing `RESET` to confirm unless `-y`/`--yes` is passed. Passing both `--setup` and `--factory` prints `Error: choose only one of --setup or --factory.` and exits `2`. If the server is running, `reset` stops it first and exits `1` if stopping fails.

See [`CONFIGURATION.md`](CONFIGURATION.md#reset-scopes) for the exact files removed by each scope and the path guard that keeps your configured music folder untouched.

## Exit codes

Verified from `bin/ariami_cli.dart` and `lib/commands/`:

| Code | Meaning |
| --- | --- |
| `0` | Success or graceful shutdown. Also returned on broken stdout pipes (for example `ariami_cli status \| head`) and when `configure` or `music-folder set` prints a path validation error. |
| `1` | Fatal runtime error: uncaught exception during command execution, failed background daemon launch, failed background transition after setup, failed `reset` when the server could not be stopped, failed `autostart enable`/`disable`, or an unknown `autostart` action. |
| `2` | Usage or argument error: missing/unknown command, invalid `--port` or `ARIAMI_PORT`, unknown or extra `help` arguments, trailing flags passed to `stop`/`status`/`autostart`, invalid `music-folder` invocation, missing `--music-folder` on `configure`, or both `--setup` and `--factory` passed to `reset`. |

## Notes on `--server-mode`

`--server-mode` is hidden from `--help` (`hide: true` in `bin/ariami_cli.dart`) because it is meant for process supervisors rather than interactive shells. `start` invokes it for background daemons, and systemd units and Docker containers invoke it directly so the server stays in the foreground.

In `--server-mode`:
- The bind port comes from `--port`, else `ARIAMI_PORT`, else `8080`. The saved `server_port` in `config.json` is ignored (normal `start` passes the saved port explicitly via `--port`).
- Port fallback is disabled. If the port is busy, the process retries with exponential backoff (100ms, 200ms, 400ms, ..., up to 10 attempts) to wait out the brief handoff when a foreground setup process releases the port.
- An explicit `--host` is saved to `config.json`.
- The process writes its own `ariami.pid`.

See [`../docker/DOCKER.md`](../docker/DOCKER.md) and the systemd unit example in [`../HEADLESS.md`](../HEADLESS.md#systemd-alternative) for real configurations.
