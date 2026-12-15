# Building Ariami Desktop from Source

This supplements the "Building" section in [../README.md](../README.md) with
per-platform prerequisites, verified against the project files and the
workflows under `.github/workflows/`.

## Common prerequisites

- **Dart SDK 3.5.0+** (`ariami_desktop/pubspec.yaml`:
  `environment: sdk: ^3.5.0`)
- **Flutter SDK**, stable channel. The CI and release workflows pin Flutter
  `3.44.6` (`.github/workflows/ci.yml`, `.github/workflows/release.yml`).
- The sibling `ariami_core` package checked out at `../ariami_core` relative
  to `ariami_desktop` (`ariami_core: { path: ../ariami_core }`).
- Optional: the sibling `ariami_web` package at `../ariami_web` if you also
  want the embedded server to host the web player at `/play/`.

```bash
cd ariami_desktop
flutter pub get
```

## Sonic transcoder (Rust FFI library)

Low-quality and medium-quality server-side transcoding (64 kbps and 128 kbps
AAC) uses a bundled Rust library ("Sonic") built from the `sonic/` git
submodule at the repository root. Each platform's build script compiles it
with:

```bash
cargo build --release --features aac-fdk --lib
```

Building with transcoding requires a **Rust + Cargo** toolchain. Xcode or
CMake invokes Cargo automatically during the Flutter build.

If you cloned without submodules, fetch them first from the repository root:

```bash
git submodule update --init --recursive
```

Platform behaviour:

- **macOS (required):** an Xcode Run Script phase ("Build Sonic FFI" in
  `ariami_desktop/macos/Runner.xcodeproj/project.pbxproj`) runs Cargo and
  copies `libsonic_transcoder.dylib` into `Contents/Frameworks`. The build
  fails if the `sonic/` submodule or `cargo` is missing.
- **Linux (optional):** `ariami_desktop/linux/CMakeLists.txt` builds
  `libsonic_transcoder.so` and installs it into `bundle/lib/` when
  `../../sonic/Cargo.toml` exists; otherwise it prints a warning and builds
  with transcoding disabled.
- **Windows (optional):** `ariami_desktop/windows/CMakeLists.txt` builds
  `sonic_transcoder.dll` and installs it next to `ariami_desktop.exe` when the
  submodule is present, and warns otherwise.

If the native library is absent at runtime,
`TranscodingService.isSonicAvailable()` returns `false`, low/medium transcode
requests are refused, and the app logs `"transcoding will be disabled"`. See
[TROUBLESHOOTING.md](TROUBLESHOOTING.md#transcoding-is-disabled--low-medium-quality-unavailable).

## macOS

- **Minimum macOS version:** 12.0 (`MACOSX_DEPLOYMENT_TARGET = 12.0` in
  `ariami_desktop/macos/Runner.xcodeproj/project.pbxproj`).
- **App name and bundle ID:** `Ariami-Desktop` / `com.example.ariamiDesktop`
  (`ariami_desktop/macos/Runner/Configs/AppInfo.xcconfig`).
- **Sandbox:** disabled (`com.apple.security.app-sandbox` is `false` in both
  `ariami_desktop/macos/Runner/Release.entitlements` and
  `DebugProfile.entitlements`).
- **Prerequisites:** Xcode (with licence accepted via
  `sudo xcodebuild -license`), Flutter macOS desktop toolchain, and **Rust +
  Cargo** for Sonic.

```bash
cd ariami_desktop
flutter run -d macos            # debug run
flutter build macos --release   # produces build/macos/Build/Products/Release/Ariami-Desktop.app
```

The macOS app icon is generated with `flutter_launcher_icons` from
`assets/Ariami_icon_macos.png` (pre-padded to Apple's 824/1024 icon grid per
`ariami_desktop/pubspec.yaml`).

## Windows

- **Minimum OS:** Windows 10 or later
  (`ariami_desktop/windows/runner/runner.exe.manifest`).
- **Prerequisites:** Visual Studio with the "Desktop development with C++"
  workload and CMake 3.14+ (`ariami_desktop/windows/CMakeLists.txt`). Install
  **Rust + Cargo** as well if you want Sonic transcoding enabled.
- **Binary name:** `ariami_desktop` (`set(BINARY_NAME "ariami_desktop")` in
  `windows/CMakeLists.txt`).
- **Version metadata:** `ariami_desktop/windows/runner/Runner.rc` reads
  `FLUTTER_VERSION_*` build defines supplied from `pubspec.yaml` (the literal
  `"4.2.0"` fallback in `Runner.rc` is only used if those defines are absent).

```bash
cd ariami_desktop
flutter run -d windows
flutter build windows --release   # produces build\windows\x64\runner\Release\
```

## Linux

- **System libraries:** GTK 3 development headers
  (`pkg_check_modules(GTK REQUIRED IMPORTED_TARGET gtk+-3.0)` in
  `ariami_desktop/linux/CMakeLists.txt`) plus AppIndicator headers required by
  `tray_manager`. The release workflow installs:

  ```bash
  sudo apt-get update
  sudo apt-get install -y ninja-build libgtk-3-dev libblkid-dev liblzma-dev libayatana-appindicator3-dev
  ```

  Ensure `clang`, `cmake`, and `pkg-config` are also installed (standard
  Flutter Linux desktop prerequisites).
- **Rust + Cargo** if you want the Sonic transcoder built; without the
  submodule, the build continues with transcoding disabled.
- **Binary and app ID:** `ariami_desktop` / `com.example.ariami_desktop`
  (`ariami_desktop/linux/CMakeLists.txt`).
- **Window icon:** `flutter_launcher_icons` has no Linux generator, so the
  icon at `ariami_desktop/linux/runner/resources/app_icon.png` is maintained
  manually.

```bash
cd ariami_desktop
flutter run -d linux
flutter build linux --release     # produces build/linux/x64/release/bundle/
```

## Bundling the Ariami Web player

Official desktop releases bundle `ariami_web` so the server can serve the
browser player at `/play/` and show **Open Web Player** on the Overview tab.
Build the web bundle with `--base-href /play/`:

```bash
cd ariami_web
flutter pub get
flutter build web --release --base-href /play/
```

During local development, `WebPlayerAssetsResolver` in `ariami_core` finds
`../ariami_web/build/web` automatically (or you can point
`ARIAMI_WEB_PLAYER_DIR` at a built web folder). For standalone release
bundles, stage `ariami_web/build/web` into:

- **macOS:** `Ariami-Desktop.app/Contents/Resources/web_player`, then re-sign
  ad-hoc with entitlements:
  ```bash
  cp -R ariami_web/build/web \
    ariami_desktop/build/macos/Build/Products/Release/Ariami-Desktop.app/Contents/Resources/web_player
  codesign --force --sign - \
    --entitlements ariami_desktop/macos/Runner/Release.entitlements \
    ariami_desktop/build/macos/Build/Products/Release/Ariami-Desktop.app
  ```
- **Windows:** `ariami_desktop/build/windows/x64/runner/Release/web_player`
- **Linux:** `ariami_desktop/build/linux/x64/release/bundle/web_player`

## Release packaging

`.github/workflows/release.yml` builds all three desktop targets on release
tags with Flutter `3.44.6`, stages `ariami_web` into each bundle as
`web_player`, and packages:

- **macOS:** `flutter build macos --release`, packaged as
  `Ariami-Desktop-<version>-macos.dmg` via `create-dmg`
- **Windows:** `flutter build windows --release`, zipped from
  `build/windows/x64/runner/Release` as
  `Ariami-Desktop-<version>-windows.zip`
- **Linux:** `flutter build linux --release`, packaged as
  `Ariami-Desktop-<version>-linux.AppImage` via `appimagetool`

## Running tests

`ariami_desktop/test/` holds service unit tests and widget tests. CI runs
(`.github/workflows/ci.yml`):

```bash
cd ariami_desktop
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
```

The `*_test.dart` suites cover:

- **Services:** download limits (`desktop_download_limits_service_test.dart`),
  endpoint aliases (`desktop_state_service_aliases_test.dart`), transcode
  slots (`desktop_transcode_slots_service_test.dart`), Spotify import
  (`spotify_import_service_test.dart`), and GitHub update checks
  (`update_check_service_test.dart`).
- **Widgets & UI:** onboarding help (`onboarding_help_test.dart`), app smoke
  test (`widget_test.dart`), Spotify import button state
  (`dashboard_spotify_import_button_test.dart`), library curation picker
  (`library_curation_ui_test.dart`), suggested playlists card
  (`suggested_playlists_card_test.dart`), and user activity table
  (`user_activity_table_test.dart`).

Two standalone scripts (`test/test_change_processor_unit.dart` and
`test/test_folder_watcher.dart`) are manual harnesses and are skipped by
`flutter test` because their filenames do not end in `_test.dart`.
