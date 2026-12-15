# Troubleshooting Ariami Desktop

This guide is grounded in the `ariami_desktop` source: real error strings,
dialog text, exception handling, and file paths, each cited so you can verify
it directly. Most entries follow **Symptom -> Likely cause -> How to confirm
-> Fix**.

If nothing here resolves an issue, the built-in **Reset Ariami** flow (see
[Resetting and reinstalling](#resetting-and-reinstalling)) gives you a clean
slate and leaves your music files untouched.

---

## Table of contents

1. [App won't launch, or crashes on start](#app-wont-launch-or-crashes-on-start)
2. [Closing the window doesn't quit the app](#closing-the-window-doesnt-quit-the-app)
3. [Server won't start / "no network address available"](#server-wont-start--no-network-address-available)
4. [Port already in use / port fallback messages](#port-already-in-use--port-fallback-messages)
5. [Music folder can't be selected, or the scan finds nothing](#music-folder-cant-be-selected-or-the-scan-finds-nothing)
6. ["Music unavailable" or storage warning banner on Overview](#music-unavailable-or-storage-warning-banner-on-overview)
7. [Scan reports skipped files](#scan-reports-skipped-files)
8. [macOS file-access permissions, sandboxing, and entitlements](#macos-file-access-permissions-sandboxing-and-entitlements)
9. [Windows firewall / SmartScreen](#windows-firewall--smartscreen)
10. [Linux dependencies and missing libraries](#linux-dependencies-and-missing-libraries)
11. [Transcoding is disabled / low-medium quality unavailable](#transcoding-is-disabled--low-medium-quality-unavailable)
12. ["Open Web Player" button is missing](#open-web-player-button-is-missing)
13. [Phone can't find or connect to the server](#phone-cant-find-or-connect-to-the-server)
14. [Tailscale shows "not installed" or remote access doesn't work](#tailscale-shows-not-installed-or-remote-access-doesnt-work)
15. [Pairing / QR code / invite code problems](#pairing--qr-code--invite-code-problems)
16. [Owner sign-in, account creation, and password errors](#owner-sign-in-account-creation-and-password-errors)
17. [Can't manage users, kick devices, or change passwords](#cant-manage-users-kick-devices-or-change-passwords)
18. [Login "locked out" / rate limited](#login-locked-out--rate-limited)
19. [Spotify listening-stats import fails](#spotify-listening-stats-import-fails)
20. [System tray icon missing or "Start at Login" fails](#system-tray-icon-missing-or-start-at-login-fails)
21. [Where logs and app data actually live](#where-logs-and-app-data-actually-live)
22. [Resetting and reinstalling](#resetting-and-reinstalling)

---

## App won't launch, or crashes on start

**Symptom:** Double-clicking the app does nothing, or it opens and immediately
disappears.

**Likely cause / how to confirm:**

- `ariami_desktop/lib/main.dart` shows and focuses the window first, then
  initialises the system tray inside `_initializeApp()` wrapped in a
  `try/catch` (Finder launches can occasionally hit path resolution issues).
  That failure logs `[Main] Warning: Failed to initialize system tray: ...`
  and lets the app continue normally, so a missing tray icon is separate from
  a launch crash.
- If the app appears briefly and vanishes, it may have minimised to the tray.
  Check the menu bar (macOS), system tray (Windows), or tray area (Linux).
- The first 3 seconds after launch act as a startup protection window in
  `main.dart` (`Future.delayed(const Duration(seconds: 3), ...)`), during
  which `onWindowClose()` ignores close events to prevent phantom events from
  Finder or Spotlight hiding the window before it finishes rendering.

**Fix:**

- Click the tray icon to reopen the window (`SystemTrayService.showWindow()`
  in `ariami_desktop/lib/services/system_tray_service.dart`).
- For a real crash, launch from a terminal to read stderr. On macOS the
  packaged executable is:
  `/Applications/Ariami-Desktop.app/Contents/MacOS/Ariami-Desktop`.
- A previous crash while bound to a port will not prevent launch; see
  [Port already in use](#port-already-in-use--port-fallback-messages) if the
  port is occupied.

## Closing the window doesn't quit the app

This is intentional. `main.dart`'s `onWindowClose()` intercepts close events
and opens a dialog:

> **Close Ariami Desktop?**
> "The server is running. What would you like to do?"
> **Cancel** / **Minimize to Tray** / **Quit**

**Minimize to Tray** hides the window (and hides the Dock icon on macOS) while
leaving the server running so connected clients stay connected. **Quit** stops
the HTTP server (`SystemTrayService.quitApp()`) and exits the process.

## Server won't start / "no network address available"

**Symptom (setup):** The connection screen shows:

> "No usable network address was found.
> Please connect to your local network and try again."

**Likely cause:** `_initializeServer()` in
`ariami_desktop/lib/screens/connection_screen.dart` asks
`DesktopTailscaleService` for a Tailscale IP and a LAN IP. When both are null,
it shows this error with a **Retry** button. `getLanIp()`
(`ariami_desktop/lib/services/desktop_tailscale_service.dart`) accepts private
IPv4 ranges (`10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`) and skips
loopback addresses and Tailscale's CGNAT range.

**Symptom (dashboard):** Clicking **Start Server** shows:

> "Cannot start server: no network address available"

**Likely cause:** `_toggleServer()` in
`ariami_desktop/lib/screens/dashboard/dashboard_server_actions.dart` calls
`DesktopServerLifecycleService.start()`, which returns null when neither a
Tailscale nor a LAN address exists.

**How to confirm:** The machine is offline from Wi-Fi/Ethernet, or its active
interface only has an address outside standard private IPv4 ranges (some
corporate VPNs and virtual adapters behave this way).

**Fix:** Connect to a regular local network and retry. On the connection
screen click **Retry**; on the dashboard, a 15-second periodic timer in
`ariami_desktop/lib/screens/dashboard_screen.dart` calls `_autoStartServer()`
automatically once an address appears.

## Port already in use / port fallback messages

**Symptom:** A snackbar appears reading:

> "Port 8080 was in use, so Ariami started on 8081."

The server started normally on the next free port. `ServerPortPolicy` in
`ariami_core/lib/services/server/server_port_policy.dart` generates this
message, and `startListeningServer()` in
`ariami_desktop/lib/services/server_initialization_service.dart` persists the
bound port via `DesktopStateService.setServerPort()`.

Candidate order is the previously saved port, then 8080, then 8080 through
8099 (`ServerPortPolicy.buildCandidates()`).

**Symptom (binding failed):** An error appears reading:

> "Could not bind ports 8080-8099. Free a port or run: ariami_cli start --port 9000"

This is `PortBindingException.message` from `ariami_core`, meaning every
candidate port in 8080 to 8099 was already bound.

**Fix:**

- Quit any other running copy of Ariami Desktop or `ariami_cli` first.
- On macOS or Linux, check what holds port 8080 with `lsof -i :8080`.
- The `--port` flag in that message applies to `ariami_cli`; the desktop app
  always uses the automatic 8080 to 8099 fallback.

## Music folder can't be selected, or the scan finds nothing

**Symptom:** Clicking **Select Folder** shows:

> "Error selecting folder: \<exception text\>"

`_selectFolder()` in `ariami_desktop/lib/screens/folder_selection_screen.dart`
calls `FilePicker.getDirectoryPath()`. On macOS, a denied folder-access prompt
can surface here; see
[macOS file-access permissions](#macos-file-access-permissions-sandboxing-and-entitlements).

**Handled macOS path quirk:** selecting a folder on the boot volume can
occasionally return a path prefixed with `/Volumes/Macintosh HD`. Both
`folder_selection_screen.dart` and `_loadData()` in
`ariami_desktop/lib/screens/dashboard/dashboard_server_actions.dart` strip
that prefix automatically (logging `[Dashboard] Fixed bad music folder path: ...`).
If scanning still fails afterwards, verify the folder has not been moved,
renamed, or unmounted.

**Symptom:** The scan finishes with 0 albums and 0 songs.

**Likely cause:** No files in the folder match a supported audio extension.
`FileScanner.supportedExtensions`
(`ariami_core/lib/services/library/file_scanner.dart`) is:

```
.mp3  .m4a  .mp4  .flac  .wav  .aiff  .ogg  .opus  .wma  .aac  .alac
```

**Fix:** Point the picker at the parent folder holding your music (sub-folders
are scanned recursively) and verify your tracks use one of the extensions
above.

## "Music unavailable" or storage warning banner on Overview

**Symptom:** An amber banner appears at the top of the Overview tab while the
server is running, with one of these titles (from
`ariami_core/lib/models/music_availability.dart`):

- `Server online · Music unavailable`
- `Server online · No music found`
- `Server online · Library scan failed`

**Likely cause:** The HTTP server is up, but `libraryManager.musicAvailability`
detected that the configured music folder is unmounted, unreadable, empty, or
failed to finish scanning (common with external USB drives or NAS mounts that
sleep or disconnect).

**Fix:** Reconnect or remount your external drive or NAS and verify read
permissions. Core retries automatically in the background and clears the
banner once storage is healthy again. If the library moved to a different path,
use **Server -> Change Folder**.

## Scan reports skipped files

**Symptom:** The scanning screen shows an amber banner:

> "N file(s) could not be read and were skipped"

(`ariami_desktop/lib/screens/scanning_screen.dart`, driven by
`diagnostics.skippedFileCount` from `AriamiHttpServer.libraryManager`).

This is informational. The rest of your library is unaffected. The scanner
isolate (`ariami_core/lib/services/library/library_scanner_isolate.dart`)
records per-item reasons such as unreadable directories, failed metadata
extraction, or M3U entries whose targets are missing. The UI displays only the
aggregate count, so check for zero-byte files, damaged audio files, or
permission-restricted folders if you want to clean them up.

**Symptom (whole scan failed):** A red error icon appears with:

> "Could Not Scan Library"
> "Scan failed: \<exception text\>"

along with **Try again** and **Choose another folder** buttons. This means the
scan threw an unhandled error (for example, the folder became unavailable
mid-scan). Remount or check the folder, then click **Try again** or pick
another folder.

## macOS file-access permissions, sandboxing, and entitlements

The macOS build runs outside the App Sandbox. Both
`ariami_desktop/macos/Runner/Release.entitlements` and
`DebugProfile.entitlements` set `com.apple.security.app-sandbox` to `false`
and include:

```xml
<key>com.apple.security.network.server</key><true/>
<key>com.apple.security.files.user-selected.read-only</key><true/>
<key>com.apple.security.files.user-selected.read-write</key><true/>
<key>com.apple.security.files.downloads.read-write</key><true/>
<key>com.apple.security.assets.music.read-write</key><true/>
```

`DebugProfile.entitlements` also sets `com.apple.security.cs.allow-jit` for
the Dart VM in debug builds.

**In practice:**

- `com.apple.security.network.server` allows the embedded HTTP server to
  accept incoming client connections.
- Even outside the sandbox, macOS shows TCC privacy prompts when the app or
  folder picker accesses protected directories (Music, Downloads, Documents,
  Desktop, or removable volumes).
- If you accidentally denied a prompt, open **System Settings -> Privacy &
  Security -> Files and Folders** (or **Full Disk Access**), enable **Ariami
  Desktop**, restart the app, and re-select your music folder.
- Bundle identifier (useful in Console.app and privacy settings):
  `com.example.ariamiDesktop`
  (`ariami_desktop/macos/Runner/Configs/AppInfo.xcconfig`).

**Gatekeeper and code signing:** macOS builds use ad-hoc signing
(`CODE_SIGN_IDENTITY = "-"` in
`ariami_desktop/macos/Runner.xcodeproj/project.pbxproj`) without Apple
notarisation. On first launch macOS may warn that it cannot verify the
developer. Control-click the app and choose **Open**, or remove the quarantine
attribute:

```bash
xattr -dr com.apple.quarantine /Applications/Ariami-Desktop.app
```

**Finder launch without a tray icon:** caught and logged by
`_initializeApp()` in `main.dart`; the server and dashboard continue working
normally.

## Windows firewall / SmartScreen

The repository ships no Windows firewall rule installer or publisher signing
certificate for `ariami_desktop`.

**Symptom:** Windows Defender SmartScreen displays "Windows protected your PC"
or "Unknown publisher".

**Likely cause:** The executable is unsigned (`Runner.rc` sets `CompanyName`
to `com.example`).

**Fix:** For builds downloaded from the official GitHub releases or compiled
yourself, choose **More info -> Run anyway**.

**Symptom:** Devices on your local network cannot reach the server.

**Likely cause:** The server listens on `0.0.0.0` on a TCP port between 8080
and 8099, which Windows Defender Firewall blocks by default unless allowed.

**Fix:** Allow **Private networks** when the Windows Firewall prompt appears
(leave **Public networks** unchecked on untrusted networks). If you dismissed
the prompt earlier, add an inbound rule in **Windows Defender Firewall ->
Advanced Settings -> Inbound Rules -> New Rule** allowing TCP traffic to the
`ariami_desktop.exe` executable on the Private profile.

## Linux dependencies and missing libraries

**Symptom:** Build or launch fails with a GTK error.

`ariami_desktop/linux/CMakeLists.txt` requires GTK 3 via
`pkg_check_modules(GTK REQUIRED IMPORTED_TARGET gtk+-3.0)`, and `tray_manager`
needs Ayatana AppIndicator.

**Fix:** Install the build/runtime libraries (on Debian/Ubuntu):

```bash
sudo apt-get update
sudo apt-get install -y libgtk-3-dev libayatana-appindicator3-dev
```

(For prebuilt binaries/AppImages, only the runtime GTK 3 and AppIndicator
libraries are needed.)

**Symptom:** Low/medium transcoding is unavailable on Linux, or the build log
prints:

> "Sonic source not found at .../sonic; low/medium transcoding will be disabled."

`ariami_desktop/linux/CMakeLists.txt` compiles Sonic from `../../sonic` with
`cargo build --release --features aac-fdk --lib` when present, and warns and
continues without it when the submodule is absent. See
[Transcoding is disabled](#transcoding-is-disabled--low-medium-quality-unavailable).

**Raspberry Pi note:** `DesktopDownloadLimitsService`
(`ariami_desktop/lib/services/desktop_download_limits_service.dart`) and
`TranscodeSlotsPolicy`
(`ariami_core/lib/services/transcoding/transcode_slots_policy.dart`) detect
Raspberry Pi models from `/proc/device-tree/model`,
`/sys/firmware/devicetree/base/model`, or `/proc/cpuinfo`:

- **Raspberry Pi 5:** 6 concurrent downloads per user (desktop default is 3 on
  Linux/Windows, 10 on macOS) and 5 default transcode slots (desktop default
  is 6).
- **Raspberry Pi 4:** 4 default transcode slots.
- **Raspberry Pi 3 or older:** 2 default transcode slots.

You can override the transcode slot count on the Server tab.

## Transcoding is disabled / low-medium quality unavailable

**Symptom:** Terminal output shows:

> "[ServerInit] Warning: Sonic not available - transcoding will be disabled"

Logged by `_ensureTranscodingService()` in
`ariami_desktop/lib/services/server_initialization_service.dart` when
`TranscodingService.isSonicAvailable()` returns `false`.

**Likely cause:** `_resolveBundledSonicLibraryPath()` could not locate the
compiled Sonic library next to the app:

- **macOS:** `Contents/Frameworks/libsonic_transcoder.dylib`
- **Linux:** `lib/libsonic_transcoder.so` or `libsonic_transcoder.so` next to
  the executable
- **Windows:** `sonic_transcoder.dll` next to the executable

The server continues running and serves Original quality streams, while low
and medium transcode requests are refused.

**Fix:** Fetch the `sonic/` submodule from the repository root and rebuild
with Rust/Cargo installed:

```bash
git submodule update --init --recursive
```

Official release builds bundle Sonic automatically.

## "Open Web Player" button is missing

**Symptom:** The server is active on the Overview tab, yet no **Open Web
Player** button appears below **Stop Server**, or visiting `/play/` returns
404.

**Likely cause:** `dashboard_overview_tab.dart` shows the button only when
`serverInfo['webPlayerEnabled'] == true`. At server startup,
`ServerInitializationService._configureWebPlayerAssets()` uses
`WebPlayerAssetsResolver` (`ariami_core`) to search for a directory containing
`index.html`:

1. The `ARIAMI_WEB_PLAYER_DIR` environment variable (if set)
2. `web_player/` next to the executable, one directory up, or in
   `Contents/Resources/web_player` on macOS
3. `../ariami_web/build/web` or `./ariami_web/build/web` relative to the
   working directory

From-source builds skip building `ariami_web` unless you run it explicitly.

**Fix:** Build `ariami_web` with `--base-href /play/` (see
[BUILDING.md](BUILDING.md#bundling-the-ariami-web-player)), or set
`ARIAMI_WEB_PLAYER_DIR` to the built web output folder, then restart the
server.

## Phone can't find or connect to the server

**Symptom:** The mobile app cannot reach the server after scanning the QR code
or entering the address manually.

**Likely causes:**

1. **Different networks:** the advertised LAN IP is reachable only on the same
   local network (cellular data or a guest SSID is a separate network).
2. **Active VPN:** a general-purpose VPN (other than Tailscale) on the phone
   or computer can route traffic away from the LAN.
3. **Router client/AP isolation:** common on guest Wi-Fi; blocks devices on
   the same SSID from talking to each other.
4. **Firewall blocking TCP 8080 to 8099:** see
   [Windows firewall](#windows-firewall--smartscreen), or check macOS/Linux
   firewall rules.
5. **Stale IP address:** if the machine switched Wi-Fi or renewed its DHCP
   lease, open the **Server** tab and click **Refresh Addresses**
   (`_refreshServerAddresses()` in
   `ariami_desktop/lib/screens/dashboard/dashboard_server_actions.dart`). If
   the server is stopped, it warns `"Start the server before refreshing addresses."`;
   while running, it calls `httpServer.refreshAdvertisedEndpoints()` and shows
   `"Server addresses refreshed."`.

**Fix:** Put both devices on the same private Wi-Fi (or both signed in to
Tailscale), disable conflicting VPNs, click **Refresh Addresses**, and scan a
fresh QR code.

## Tailscale shows "not installed" or remote access doesn't work

**Symptom:** The Tailscale Check screen shows:

> "Tailscale is not installed.
> You can continue with local setup now and install Tailscale later for remote access."

**How detection works:** `tailscale_check_screen.dart` and
`desktop_tailscale_service.dart` check these fixed paths:

```
/opt/homebrew/bin/tailscale        (macOS Homebrew, Apple Silicon)
/usr/local/bin/tailscale           (macOS Homebrew, Intel)
/usr/bin/tailscale                 (Linux)
/usr/sbin/tailscale                (Linux)
C:\Program Files\Tailscale\tailscale.exe
C:\Program Files (x86)\Tailscale\tailscale.exe
```

Then they fall back to `which tailscale` (macOS/Linux) or `where tailscale`
(Windows). If Tailscale is installed elsewhere and is not on `PATH`, the check
reports it as missing. Local setup continues normally either way.

**Symptom:** Tailscale is running, yet no Tailscale IP appears on the Server
tab.

**How the IP is detected:** `DesktopTailscaleService.getTailscaleIp()` runs
`tailscale ip -4` (`tailscale.exe` on Windows) and checks that the address is
in Tailscale's CGNAT range (`100.64.0.0/10`, second octet 64 to 127). If the
CLI fails, it scans local network interfaces for an IPv4 address in that
range.

**Fix:** Confirm `tailscale status` shows a connected session and
`tailscale ip -4` returns a `100.x.y.z` address, then click **Refresh
Addresses** on the Server tab (the server also re-probes endpoints every 30
seconds automatically).

## Pairing / QR code / invite code problems

**Symptom:** The QR code area is blank.

**Cause:** `ConnectionScreen._generateQRData()`
(`ariami_desktop/lib/screens/connection_screen.dart`) returns an empty string
if the server has not started or has no advertised address. Resolve
[Server won't start](#server-wont-start--no-network-address-available) first.

**Symptom:** The client reports the QR code or invite code is invalid or
expired.

**Cause:** Both QR registration tokens and manual invite codes are single-use
with a 10-minute TTL (`_registrationTokenTtl = Duration(minutes: 10)` in
`ariami_core/lib/services/server/http_server.dart`). The manual-entry panel
displays a live countdown until expiry.

**Fix:** Click **Generate new code**, or reopen **Server -> Show QR** to mint
a fresh QR token. Manual invite codes are 8 characters formatted in two groups
of four (`XXXX-XXXX`) with a copy button.

## Owner sign-in, account creation, and password errors

**Symptom:** Creating the owner account fails with:

> "Password must be at least 10 characters"

even though the form accepted a 4 to 9 character password.

**Cause (client vs. server validation mismatch):**

- `ariami_desktop/lib/screens/owner_setup_screen.dart` validates a 4-character
  minimum (`Password must be at least 4 characters.`).
- `AuthService.register()` in
  `ariami_core/lib/services/auth/auth_service.dart` enforces
  `CredentialPolicy.minPasswordLength = 10`
  (`ariami_core/lib/models/credential_policy.dart`), throwing an
  `AuthException` shown inline under the form.
- The **Create User** and **Change Password** dialogs
  (`lib/widgets/create_user_dialog.dart`,
  `lib/widgets/change_password_dialog.dart`) only check for non-empty values,
  so passwords under 10 characters are rejected by the server and shown in a
  red snackbar.

**Fix:** Use a password of at least 10 characters for every new account and
password change.

**Symptom:** `"That username is already taken."` when creating the owner or a
user.

**Cause:** `UserExistsException` from `user_store.dart`: that username already
exists in `users.json`.

**Symptom:** `"Owner sign-in failed"` or `"Invalid username or password"` when
running admin actions.

**Cause:** `DashboardAdminApiService.ensureAdminSessionToken()` authenticates
via `POST /api/auth/login`. Wrong credentials return `"Invalid username or
password"`.

**Forgot the owner password?** Click **Forgot owner password?** in the Owner
Sign-In dialog (`_showOwnerRecoveryDialog()` in
`lib/widgets/admin_credentials_dialog.dart`). It prints the exact `rm -f`
commands for your installation's `sessions.json` and `users.json` (read from
`DesktopStateService`). Stop Ariami, delete both files, restart, and create a
new owner account. Removing `users.json` clears all accounts on the server;
the next account created becomes the new owner. See also
[RESET.md](../../RESET.md).

## Can't manage users, kick devices, or change passwords

**Symptom:** A snackbar displays one of:

> "Set up the Owner account first to manage connected devices."
> "Set up the Owner account first to add users."
> "Set up the Owner account first to change passwords."
> "Set up the Owner account first to manage users."

**Cause:** Admin actions in
`ariami_desktop/lib/screens/dashboard/dashboard_user_actions.dart` check
`_hasOwnerAccount` first and open Owner Setup if no owner exists.

**Fix:** Complete Owner Setup from that screen or from Overview -> **Set Up
Owner Account**.

**Symptom:** A red snackbar shows a generic fallback like `"Failed to
disconnect device"`, `"Failed to create user"`, `"Failed to change password"`,
`"Failed to delete user"`, or `"Could not save user curation."`.

**Cause:** Fallback strings used when the server response lacked a structured
`error.message`. Verify the server is still running on the Overview tab and
check terminal output for details.

**Symptom:** Admin actions prompt for owner sign-in again after sitting idle.

**Expected behaviour:** `DashboardAdminApiService.sendAdminHeartbeat()` polls
`/api/me` every 20 seconds (`dashboard_screen.dart`). On HTTP 401, it clears
the cached token, unregisters the dashboard device, and refreshes tables; the
next admin action prompts for credentials and retries automatically.

## Login "locked out" / rate limited

**Symptom:** `"Too many failed login attempts. Try again in N minute(s)."`

**Cause:** `AuthService.login()`
(`ariami_core/lib/services/auth/auth_service.dart`) locks a username + client
IP bucket after **5 failed attempts** (`maxLoginAttempts = 5`) for **15
minutes** (`rateLimitCooldown = Duration(minutes: 15)`). Dashboard owner
sign-in uses the same endpoint and rate limiter.

**Fix:** Wait out the remaining cooldown shown in the message. Attempts during
lockout do not extend the timer, and a successful login resets the counter.

## Spotify listening-stats import fails

The **Import Spotify listening stats** button on the Overview tab
(`dashboard_overview_tab.dart`, gated in `dashboard_screen.dart`) is enabled
only when an owner account exists, the server is running, and the library has
at least one song.

The **Remove Spotify listening stats** button requires an owner account, a
running server, and existing imported plays (or unknown status while loading),
and posts `{"source": "spotify"}` to `/api/v2/listening/reset`.

Exact error messages from
`ariami_desktop/lib/services/spotify_import_service.dart`:

| Message | Cause |
| --- | --- |
| "No Spotify history files were found. Choose the folder containing Streaming_History_Audio_\*.json files." | The folder contains no files matching Spotify's Extended Streaming History naming pattern (`_isAudioHistoryFile`). |
| "\<filename\> is not valid JSON." | A matched file failed JSON parsing (corrupted or malformed). |
| "\<filename\> does not contain a Spotify history list." | The parsed JSON root is not an array. |
| "The Spotify history files in this folder are empty." | Matched files parsed cleanly but held zero records. |
| "Your Ariami library is empty. Scan the library before importing Spotify stats." | No scanned songs exist to match against. |
| "No eligible audio plays were found in this Spotify export." | Every record was filtered out by eligibility rules (`ms_played >= 30000` or natural `trackdone` with positive play time, excluding podcasts, audiobooks, private sessions, or identity-less entries). Unmatched music tracks still import. See [Core's LISTENING_STATS.md](../../ariami_core/docs/LISTENING_STATS.md#which-plays-are-eligible). |
| "The signed-in owner changed. Start the import again." | `/api/me` returned a different username between analysis and upload. |
| "The owner account could not be confirmed. Sign in again and restart the import." | `/api/me` failed or returned no username. |
| "Update Ariami before importing Spotify stats." | `/api/v2/listening/events` returned HTTP 404. |
| "Upload failed on batch N. Plays already uploaded are saved; retrying is safe." | A batch upload failed mid-way. Retrying is safe and deduplicates already-uploaded plays. |

Removal errors: `"Update Ariami before removing Spotify stats."` (HTTP 404)
and `"Could not remove the imported Spotify stats. Please try again."`.

**Fix:** Select the unzipped folder from Spotify's **Extended Streaming
History** export (the "Account Data" export uses different filenames), scan
your library first, and retry if a transient upload batch fails.

## System tray icon missing or "Start at Login" fails

**Symptom:** No tray icon appears, while the dashboard and server work
normally.

**Cause:** `SystemTrayService.initialize()`
(`ariami_desktop/lib/services/system_tray_service.dart`) resolves the tray
icon relative to `Platform.resolvedExecutable`. If the asset is missing (for
example, an executable copied out of its bundle), it logs
`Warning: Tray icon not found at: <path>` and continues without a tray icon.

**Fix:** Run the app from its full build bundle or reinstall from a release
archive.

**Symptom:** Toggling **Start at Login** on the Server tab shows:

> "Could not enable start at login. Please try again."
> (or "Could not disable start at login. Please try again.")

(`ariami_desktop/lib/widgets/autostart_card.dart`).

**Cause:** `AutostartService`
(`ariami_desktop/lib/services/autostart_service.dart`) uses `launch_at_startup`
with a platform-native backend:

- **macOS:** `SMAppService` on macOS 13+ (System Settings -> General -> Login
  Items) with a per-user LaunchAgent plist fallback on macOS 12
  (`ariami_desktop/macos/Runner/MainFlutterWindow.swift`).
- **Windows:** `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`.
- **Linux:** a `.desktop` file in `~/.config/autostart/`.

Failures typically come from OS restrictions or managed enterprise profiles
blocking login items or registry writes.

**Fix:** Retry once, then check OS login-item permissions (macOS: **System
Settings -> General -> Login Items**; Windows: ensure the account can write
to its `HKCU` Run key).

## Where logs and app data actually live

Diagnostic logs are written to **stdout/stderr** via `print()` calls with
prefixes such as `[ServerInit]`, `[Dashboard]`, `[Tray]`, `[Main]`,
`[Window]`, `[Autostart]`, and `[Reset]`. Launch the app from a terminal to
view live logs (or use Console.app on macOS / `journalctl` on Linux).

**Persistent app data** lives in `path_provider`'s application support
directory (`DesktopStateService` in
`ariami_desktop/lib/services/desktop_state_service.dart`):

| File / directory | Purpose | Source / getter |
| --- | --- | --- |
| `users.json` | Registered accounts | `getUsersFilePath()` |
| `sessions.json` | Active login sessions | `getSessionsFilePath()` |
| `catalog.db` | SQLite catalogue database | `getCatalogDbFilePath()` |
| `user_library_curation.db` | Per-account library curation rules | `getUserLibraryCurationDbFilePath()` |
| `metadata_cache.json` | Cached scanned-file metadata | `getMetadataCacheFilePath()` |
| `playlist_decisions.json` | Imported/ignored playlist folder decisions | `LibraryManager.setCachePath()` (sibling to `metadata_cache.json`) |
| `artwork_cache/` | Processed cover art cache (up to 256 MB) | `getArtworkCacheDirPath()` |
| `transcoded_cache/` | Transcoded audio cache (up to 4096 MB) | `getTranscodedCacheDirPath()` |

Setup and UI preferences (`setup_completed`, `music_folder_path`,
`server_port`, `transcode_slots`, `owner_setup_skipped`,
`tv_account_picker_enabled`, `lan_server_alias`, `tailscale_server_alias`)
are stored via `shared_preferences`. On macOS they live in `NSUserDefaults`
under bundle ID `com.example.ariamiDesktop` with Flutter's `flutter.` prefix
(for example `flutter.setup_completed`). See [RESET.md](../../RESET.md) for
exact per-platform paths and `defaults` commands.

## Resetting and reinstalling

The built-in **Reset Ariami** dialog lives on the **Server** tab under
**Danger Zone** (`lib/widgets/reset_ariami_dialog.dart`, wired in
`lib/screens/dashboard/dashboard_server_actions.dart`). It requires typing
`RESET` and offers two scopes:

- **Reset setup only** ("Clears server config, pairing state, remembered
  addresses, and setup progress. Keeps your music files."):
  `DesktopStateService.clearSetupPreferences()` removes `setup_completed`,
  `owner_setup_skipped`, `server_port`, `music_folder_path`,
  `transcode_slots`, `lan_server_alias`, and `tailscale_server_alias`. Your
  catalogue database, accounts, curation rules, and caches remain intact.
- **Factory reset Ariami** ("Clears Ariami database, users, sessions, stats,
  playlists, cache, and setup state. Keeps your original music files."):
  `DesktopResetService.reset()`
  (`ariami_desktop/lib/services/desktop_reset_service.dart`) stops the server
  to release SQLite handles, clears all preferences, and deletes
  `metadata_cache.json`, `users.json`, `sessions.json`, `catalog.db`,
  `user_library_curation.db`, `artwork_cache/`, and `transcoded_cache/`. It
  passes your configured music folder path as an explicit guard so original
  music files are never touched, and disables **Start at Login** where
  supported.

Both scopes stop the server first and display a confirmation dialog ("Reset
complete" or "Reset failed"). On success, Ariami quits cleanly so no stale
in-memory state or open database handle remains; reopen it to run setup fresh.

**If the reset dialog reports failures** ("Reset failed" or "Some items could
not be removed"), it lists each path (`• <path>`) from `ResetResult.failures`.
Check filesystem permissions on those paths and delete them manually after
quitting the app.

**Manual clean reinstall:** see [RESET.md](../../RESET.md) for the manual
commands to remove preferences and auth files on macOS, Windows, and Linux.
Client sessions stored on phones live in device secure storage and survive a
desktop reset; log out or clear app data on the client if needed.
