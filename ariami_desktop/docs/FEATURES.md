# Feature Walkthrough

A tour of `ariami_desktop`'s screens, dashboard tabs, and dialogs, grounded in
the widgets that render them. This package is a **server admin console**; music
playback lives in the Ariami client apps.

## First-run setup wizard

Shown once until `DesktopStateService.markSetupComplete()` is called
(`ariami_desktop/lib/services/desktop_state_service.dart`). Routes are wired
in `ariami_desktop/lib/main.dart`.

1. **Welcome** (`lib/screens/welcome_screen.dart`): introduces Ariami; copy
   comes from `lib/onboarding/onboarding_copy.dart`.
2. **Tailscale Setup** (`lib/screens/tailscale_check_screen.dart`): checks for
   a local Tailscale install. Informational only; you can continue with local
   setup either way.
3. **Select Music Folder** (`lib/screens/folder_selection_screen.dart`):
   native folder picker (`file_picker`), saved in `shared_preferences`.
4. **Scanning Library** (`lib/screens/scanning_screen.dart`): scans the folder
   recursively and reports files scanned, album and song counts, and any
   skipped files.
5. **Owner Setup** (`lib/screens/owner_setup_screen.dart`): creates the first
   ("owner") account, which becomes the server administrator.
6. **Connect Mobile App** (`lib/screens/connection_screen.dart`): starts the
   HTTP server, displays LAN and Tailscale addresses, shows a QR code and a
   one-time manual invite code, and offers **Continue to Dashboard**. If no
   owner account exists yet, the screen redirects to Owner Setup first. Once a
   client connects, setup is marked complete and the app navigates to the
   dashboard automatically.

Every setup screen includes a **contextual help topic** behind the header info
button (`lib/onboarding/setup_help.dart` and
`lib/onboarding/onboarding_copy.dart`).

## Dashboard

After setup, `lib/screens/dashboard_screen.dart` renders a four-tab admin
console via `lib/widgets/dashboard/dashboard_content.dart`:

```
Overview | Activity | Users | Server
```

### Overview tab

`lib/widgets/dashboard/dashboard_overview_tab.dart`. Displays, top to bottom:

- **Music availability banner** (`_MusicAvailabilityBanner`): appears while
  the server is running if `libraryManager.musicAvailability.needsAttention`
  is true (`unavailable`, `empty`, or `scanFailed`, such as an unmounted
  external drive or NAS). Core retries automatically and clears the banner
  once the music folder is readable again.
- **Update-available banner**: shown when a newer GitHub release is found by
  `UpdateCheckService.checkForUpdate()` (checked on startup and every 6 hours
  via `_updateCheckTimer`), with a **View Release on GitHub** button.
- **Server Status**: Active/Stopped, plus live counts of connected clients
  (`connectionManager.clientCount`), connected users
  (`httpServer.connectedUsers`), and active sessions
  (`httpServer.activeSessions`) while running.
- **Start Server / Stop Server** button (`onToggleServer`), followed by an
  **Open Web Player** button while the server is running and
  `serverInfo['webPlayerEnabled'] == true` (opens
  `http://localhost:<port>/play/` in your default browser).
- **Owner-setup-pending** banner (with a **Set Up Owner Account** button) if
  no owner account exists yet, or an **"Owner authentication is enabled"**
  notice once one does.
- **Library Statistics**: album count, song count, and last-scan timestamp.
- **Suggested Playlists** (`lib/widgets/dashboard/suggested_playlists_card.dart`,
  wired in `lib/screens/dashboard/dashboard_library_actions.dart`): appears
  when a library scan detects folders that look like playlists. Each entry
  lists the folder name, song/artist/album counts, a tooltip with the folder
  path and detection reasons, and a missing-tags warning badge when tracks
  lack metadata tags. Clicking **Import** records the folder in
  `playlist_decisions.json` (so every scan treats it like a `[PLAYLIST]`
  folder) and triggers a background rescan; clicking **Ignore** hides the
  folder permanently. See
  [Core's PLAYLIST_DETECTION.md](../../ariami_core/PLAYLIST_DETECTION.md) for
  how suggestions are detected.
- **Listening Statistics**: a summary of the owner account's Spotify import,
  an **Import Spotify listening stats** button (enabled when an owner exists,
  the server is running, and the library has at least one song), and a
  **Remove Spotify listening stats** button (enabled when an owner exists,
  the server is running, and imported plays exist).

### Activity tab

`lib/widgets/dashboard/dashboard_activity_tab.dart`. Two live tables:

- **User Activity** (`lib/widgets/user_activity_table.dart`): per-user
  `Downloading`, `Queue`, and `Transcoding` counts, refreshed every 5 seconds
  (`_userActivityRefreshTimer`).
- **Connected Users & Devices** (`lib/widgets/connected_users_table.dart`):
  connected client devices with their user, device label, connect time, last
  heartbeat, and a **Kick** button (`onKick` -> `POST /api/admin/kick-client`),
  refreshed every 15 seconds alongside the registered-users list.

### Users tab

`lib/widgets/dashboard/dashboard_users_tab.dart`. Shows the
**Registered Users** table (`lib/widgets/server_users_table.dart`) with
columns for `User`, `Role` (`Admin` or `User`), `Library` (per-user curation
summary), `Created`, `Connected Devices`, and `Actions`:

- **Add User** button (`lib/widgets/create_user_dialog.dart` ->
  `POST /api/admin/create-user`).
- Per-row Actions menu (`_UserActionsButton`):
  - **Curate Library** (`lib/widgets/curation/library_curation_picker_dialog.dart`,
    backed by `GET/PUT /api/admin/users/:userId/curation`,
    `GET /api/admin/curation/catalog`, and `GET /api/admin/curation/songs`):
    switch an account between **Full Library** (everything in the server
    catalogue except explicit exclusions) and **Curated Mode** (only selected
    artists, albums, playlists, and songs appear). The picker offers
    **Artists**, **Albums**, **Playlists**, and **Songs** tabs, live search,
    included/excluded filtering, and an alphabet scrubber.
  - **Change Password** (`lib/widgets/change_password_dialog.dart` ->
    `POST /api/admin/change-password`).
  - **Delete** (`lib/widgets/delete_user_dialog.dart` ->
    `POST /api/admin/delete-user`, with confirmation; disabled for the sole
    remaining admin account).

Below the table, a **Sign-in Privacy** switch (**Show account picker on TV
sign-in**, backed by `DesktopStateService.isTvAccountPickerEnabled()` /
`setTvAccountPickerEnabled()`) controls whether Ariami TV may list this
server's accounts on its sign-in screen. It is off by default; while enabled,
any device on the local network can see account names and photos (passwords
are always required).

Owner-only actions across the dashboard (kick, add user, curate library,
change password, delete user, Spotify import/remove) prompt for **Owner
Sign-In** (`lib/widgets/admin_credentials_dialog.dart`) the first time they
are used in a session, and again if the session expires. See
[TROUBLESHOOTING.md](TROUBLESHOOTING.md) for the exact behaviour and error
messages.

### Server tab

`lib/widgets/dashboard/dashboard_server_tab.dart`. Configuration and
maintenance controls:

- **Configuration**:
  - **Music Folder**: current library path.
  - **Transcode Slots**: current effective slot limit with an **Edit** dialog
    (`lib/widgets/transcode_slots_dialog.dart`) and optional reset to the
    device default. Saving a new value restarts the running server and
    rebuilds `TranscodingService`.
  - **LAN Address** and **Tailscale IP**: each card shows the detected address
    and offers **Set alias** / **Rename** (`lib/widgets/alias_dialog.dart`) to
    assign a display name (up to 40 characters) shown on the dashboard and in
    client apps without changing the underlying address.
  - **Start at Login** (`lib/widgets/autostart_card.dart`): toggles native OS
    launch at startup on macOS, Windows, and Linux.
  - **Refresh Addresses**: re-detects LAN and Tailscale IPs without restarting
    the server, with a timestamp of the last update.
- **Ariami TV**: the **Activate TV License** card
  (`lib/widgets/dashboard/tv_license_card.dart`), where you can paste a TV
  licence key from your purchase email so TVs connecting to this server pick
  it up automatically.
- **Quick Actions**: **Change Folder** (opens folder selection), **Show QR**
  (opens the connection/pairing screen), and **Rescan Library** (disabled
  until a music folder is configured).
- **Danger Zone**: **Reset Ariami** (`lib/widgets/reset_ariami_dialog.dart`)
  with two scopes: "Reset setup only" and "Factory reset Ariami". See
  [TROUBLESHOOTING.md](TROUBLESHOOTING.md#resetting-and-reinstalling) for
  exactly what each scope clears.

## Spotify listening-stats import

A native import flow triggered from the Overview tab and implemented in
`lib/services/spotify_import_service.dart` and
`lib/widgets/spotify_import_dialog.dart`. It reads a folder of Spotify
**Extended Streaming History** export files (`Streaming_History_Audio_*.json`),
matches each play against your scanned library in a background isolate,
previews eligible plays and matched vs. unmatched track counts, and uploads
the events in batches of 500 (`DesktopSpotifyImportService.uploadBatchSize`)
to `/api/v2/listening/events`. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md) for
the exact failure messages.

For eligibility rules, track matching, idempotency on retry, and how imported
plays combine with live listening stats, see
[Core's LISTENING_STATS.md](../../ariami_core/docs/LISTENING_STATS.md).

The Overview tab's **Listening Statistics** section also displays what the
owner account's import currently holds (play count, last import time, and date
span) and offers **Remove Spotify listening stats**
(`lib/widgets/spotify_remove_dialog.dart`). After confirmation, it posts
`{"source": "spotify"}` to `/api/v2/listening/reset`, removing only imported
plays and keeping live-tracked history intact. The status line is read
in-process (`AriamiHttpServer.getSpotifyImportStatus`) so viewing it never
prompts for owner credentials.
