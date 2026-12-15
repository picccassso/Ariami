# Ariami Desktop Documentation

Documentation for the `ariami_desktop` package: the graphical, self-hosted
music **server** app for macOS, Windows, and Linux. This is developer and
operator documentation for this package specifically. For the project as a
whole, see the repository root [README.md](../../README.md) and
[GUIDE.md](../../GUIDE.md), and for a quick start with this package, see
[../README.md](../README.md).

## Contents

- **[OVERVIEW.md](OVERVIEW.md)**: what Ariami Desktop is (a GUI
  music-streaming server), who it is for, what it does, the desktop platforms
  it builds for, and how it relates to `ariami_core` and the client apps.
- **[FEATURES.md](FEATURES.md)**: a walkthrough of the screens, tabs, and
  dialogs: the setup wizard, the four-tab dashboard (Overview, Activity, Users,
  Server), suggested playlist approval, per-user library curation, address
  aliases, the bundled web player shortcut, TV licence activation, and Spotify
  import and removal.
- **[ARCHITECTURE.md](ARCHITECTURE.md)**: how the Flutter GUI drives the
  embedded `ariami_core` server engine, what desktop-specific services and
  macOS native hooks add, how the dashboard talks to its own server over HTTP,
  and process feature flags.
- **[BUILDING.md](BUILDING.md)**: building from source, per-platform
  prerequisites (macOS, Windows, Linux), the Rust-based Sonic transcoder
  submodule, bundling `ariami_web`, release packaging, and running tests.
- **[TROUBLESHOOTING.md](TROUBLESHOOTING.md)**: symptom, likely cause, how to
  confirm it, and the fix, covering launch and tray issues, server start and
  port binding, music storage availability warnings, folder scanning, macOS
  permissions and signing, Windows firewall, Linux dependencies, transcoding,
  web player assets, pairing and Tailscale, owner/account/password errors,
  rate limiting, Spotify import failures, data file locations, and resetting.

## Scope

These documents cover only `ariami_desktop`, the free GUI server app in this
repository. See its description in `ariami_desktop/pubspec.yaml`:

> Ariami Desktop - Music streaming server with GUI

Every claim here cites real file paths under `ariami_desktop/` (or sibling
`ariami_core/` where the desktop app calls shared logic), so you can verify
anything directly against the source.
