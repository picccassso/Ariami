# Building from source

Build instructions verified against `pubspec.yaml`, `android/app/build.gradle.kts`, `tool/build_signed_release.sh`, `ios/Runner.xcodeproj/project.pbxproj`, and `third_party/`. For prebuilt end-user install instructions, see the top-level repository `README.md`.

## Prerequisites

- **Flutter SDK** with Dart `^3.5.0` (`pubspec.yaml` → `environment.sdk`). CI and release workflows build with **Flutter 3.44.6**.
- **Full monorepo checkout**: `pubspec.yaml` references `ariami_core` via a relative path (`path: ../ariami_core`), so `ariami_mobile` must be built inside a full checkout of the repository.
- **Android**: JDK 17 (`sourceCompatibility`, `targetCompatibility`, and `kotlin.compilerOptions.jvmTarget` are set to 17 in `android/app/build.gradle.kts`).
- **iOS**: Xcode on macOS, targeting **iOS 15.0** (`IPHONEOS_DEPLOYMENT_TARGET = 15.0` in `ios/Runner.xcodeproj/project.pbxproj`). Plugin integration uses Flutter's generated Swift Package (`FlutterGeneratedPluginSwiftPackage`), so CocoaPods (`pod install`) is not required.

## Getting dependencies

```bash
cd ariami_mobile
flutter pub get
```

`pubspec.yaml` overrides two dependencies with vendored local forks under `third_party/`:

```yaml
dependency_overrides:
  flutter_chrome_cast:
    path: third_party/flutter_chrome_cast
  just_audio:
    path: third_party/just_audio
```

- **`just_audio` 0.10.5** (`third_party/just_audio/`): adds native iOS/macOS equalizer support (`DarwinEqualizer` via `MTAudioProcessingTap` in `JAEqualizer.m`) so `lib/services/audio/equalizer_service.dart` works on both Android and iOS.
- **`flutter_chrome_cast` 1.4.6** (`third_party/flutter_chrome_cast/ARIAMI_PATCHES.md`): defaults missing `trackContentType` values from receiver status messages (for example on Google Home Mini) to an empty string instead of throwing and stalling playback status.

`flutter pub get` wires both overrides automatically. Keep both overrides intact when building.

## Running and testing in development

```bash
flutter run
flutter test
```

Optional build-time configuration:

- **Embedded Last.fm API key**: pass `--dart-define=ARIAMI_LASTFM_API_KEY=<your-key>` if you want Music Discovery to include a default built-in API key (`lib/screens/settings/music_discovery_screen.dart`). Users can also configure a personal or server-shared household key at runtime.

## Building Android artifacts

### Debug APK (no signing required)

```bash
flutter build apk --debug
```

### Signed release APK or App Bundle

`android/app/build.gradle.kts` enforces real release signing and aborts `:app:assembleRelease`, `:app:bundleRelease`, and `:app:packageRelease` if signing credentials are missing, preventing accidental unsigned or debug-signed release builds.

To build a signed release with your own keystore, export these four environment variables before running `flutter build`:

```bash
export ARIAMI_MOBILE_KEYSTORE_PATH="/path/to/your-release.jks"
export ARIAMI_MOBILE_STORE_PASSWORD="your-store-password"
export ARIAMI_MOBILE_KEY_ALIAS="your-key-alias"
export ARIAMI_MOBILE_KEY_PASSWORD="your-key-password"

# Dual-ABI sideload APK (recommended for broad Android device compatibility)
flutter build apk --release --target-platform android-arm,android-arm64

# Play Store App Bundle
flutter build appbundle --release
```

Notes on Android builds:

- The Android `applicationId` and namespace are `app.ariami.mobile`.
- On ARM-only release builds (`--target-platform android-arm,android-arm64`), `build.gradle.kts` strips `lib/x86_64/**` and `lib/x86/**` plugin stub directories so x86_64 devices/emulators don't pick a stub directory lacking `libflutter.so`.
- Maintainers on macOS can also use `tool/build_signed_release.sh [apk|bundle]`, which reads `ARIAMI_MOBILE_STORE_PASSWORD` from the macOS login Keychain and forwards arguments to `flutter build`.

## Building iOS artifacts

```bash
flutter build ios --release
```

`ios/Runner.xcodeproj/project.pbxproj` ships with a placeholder bundle identifier (`com.example.ariamiMobile`) and the upstream author's `DEVELOPMENT_TEAM`. Before building for a physical iPhone/iPad or archiving for distribution:

1. Open `ios/Runner.xcworkspace` in Xcode.
2. Select the **Runner** target → **Signing & Capabilities**.
3. Choose your own Apple Developer Team and set a unique bundle identifier you control.

Simulator builds work without changing signing settings.

## Regenerating app icons

Launcher icons are configured at the bottom of `pubspec.yaml` using `flutter_launcher_icons` from four source assets under `assets/` (`Ariami_icon.png`, `Ariami_icon_ios.png`, `Ariami_icon_foreground.png`, and `Ariami_icon_monochrome.png` on `#1b1f20`). Regenerate them with:

```bash
dart run flutter_launcher_icons
```

## Platform-declared capabilities

- **iOS (`ios/Runner/Info.plist`)**: camera (QR pairing), notifications, Local Network + Bonjour (`_CC1AD845._googlecast._tcp`, `_googlecast._tcp` for Chromecast discovery), `UIBackgroundModes: audio`, high refresh rate (`CADisableMinimumFrameDurationOnPhone`), and `NSAllowsArbitraryLoads` (ATS disabled so `AVPlayer` can stream over Tailscale's CGNAT `100.64.0.0/10` range and MagicDNS hosts).
- **Android (`android/app/src/main/AndroidManifest.xml`)**: camera, `POST_NOTIFICATIONS`, legacy storage (`maxSdkVersion="32"`) plus Android 13+ media permissions (`READ_MEDIA_AUDIO`, `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`), internet/network state, wake lock, `android:usesCleartextTraffic="true"` for plain-HTTP self-hosted servers, and foreground services for `mediaPlayback` (`com.ryanheise.audioservice.AudioService`) and `dataSync` (WorkManager `SystemForegroundService` + `.AriamiDownloadNotificationService`). The Cast SDK's default `MediaNotificationService` is removed via `tools:node="remove"` so only Ariami's own playback notification appears while casting.
