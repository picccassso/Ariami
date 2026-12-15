# First-run setup guide

Step-by-step walkthrough of connecting Ariami Mobile to a server for the first time, matching the screen sequence in `lib/screens/`. If anything goes wrong along the way, jump to [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

Before starting, make sure you have a running Ariami server (Desktop server or CLI/Docker server) that has already finished its own setup. This guide covers the mobile app side; see the top-level repository `README.md` for server setup.

## 1. Welcome screen

The app opens to a welcome screen (`lib/screens/welcome_screen.dart`) with a **Connect to Desktop** button. Tap it to start setup.

## 2. Network check

Next is the **Connect to Your Server** screen (`lib/screens/setup/tailscale_check_screen.dart`), which explains the two ways your phone can reach the server:

- **Local network**: phone and server on the same Wi-Fi, with no extra setup.
- **Remote access**: install and connect [Tailscale](https://tailscale.com) on both the phone and the server to reach it away from home.

The app checks for an active VPN interface and reports **Tailscale Ready** when it finds one, or **Tailscale Optional** when it does not. Because the check inspects `tun`/`tailscale` (Android) or `utun` (iOS) network interfaces, any active VPN shows as ready (`lib/services/mobile_tailscale_service.dart`). The code also defines a "Tailscale Not Connected" state, though installed-app detection is not implemented yet, so an installed-but-disconnected Tailscale currently shows "Tailscale Optional".

Every state offers a **Continue** button so you can proceed immediately. When Tailscale is not detected, the screen also offers **Open Play Store** / **Open App Store** to install it, and **Check Again** to re-run detection.

## 3. Pairing

Continue to the QR scanner (`lib/screens/setup/qr_scanner_screen.dart`) and point your camera at the QR code shown by your Ariami server (desktop connection screen or CLI web setup UI). Use the torch icon in the top-right corner in low light.

If you prefer typing the address or cannot use the camera, tap **Manual entry** at the bottom (`lib/screens/setup/manual_server_entry_screen.dart`) and enter `host[:port]` or a full `http://` / `https://` origin. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md#manual-ipport-entry-fails) for the exact address rules.

## 4. Sign in or create an account

The next screen depends on the server's auth state (`lib/screens/setup/server_connection_router.dart`):

- **Server has no accounts yet** (legacy mode): opens `RegisterScreen` (`lib/screens/register_screen.dart`) so you can create the server's first (owner) account.
- **Server already has accounts** (auth required): opens `LoginScreen` (`lib/screens/login_screen.dart`). If registration is open, tap **Create Account**; if registration is closed, scan the owner's pairing QR or enter an invite code via Manual entry's **Have an invite code?** toggle.
- **Auth disabled on the server**: connects directly and moves straight to permissions.

## 5. Permissions

`lib/screens/setup/permissions_screen.dart` walks through up to two permissions:

1. **Notifications**: required to display playback controls in the notification shade and on the lock screen. You can tap **Skip** (with a confirmation warning that playback controls won't appear in notifications).
2. **Storage / media access** (Android only; iOS uses the app's sandbox and skips this step): required for offline downloads. You can tap **Skip** if you only plan to stream.

Either permission can be enabled later from your phone's OS Settings. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md#no-lock-screennotification-controls-or-playback-stops-in-the-background).

## 6. Library curation onboarding (first time on a server)

Once you reach the main screen and your account's library syncs, first-time users see a **Set Up Your Library** bottom sheet (`showMobileCurationOnboardingSheet` in `lib/screens/curation/curate_library_screen.dart`) with two options:

- **Include Everything**: shows the full server catalog and automatically includes newly added music (you can still exclude individual artists or albums later).
- **Pick My Artists & Albums**: opens the **Curate My Library** screen so you can hand-pick specific artists, albums, server playlists, and songs for your personal library.

You can change your curation mode or selections at any time from **Library Options** or **Settings → Curate My Library**.

## 7. You're in

The server connection, session token, and device ID are saved locally, so future launches reconnect automatically. To undo setup completely (forget the server, sign out, and clear all local downloads, cache, and preferences), use **Disconnect Server** from **Settings → Connection Status**. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md#gathering-logs-and-resetting-app-state).
