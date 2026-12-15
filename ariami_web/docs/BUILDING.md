# Building and deploying Ariami Web

Instructions here are verified against `ariami_web/pubspec.yaml`, `ariami_web/web/index.html`, `ariami_web/web/manifest.json`, `ariami_cli/docker/Dockerfile`, and `ariami_core/lib/services/server/web_player_assets_resolver.dart`.

## Prerequisites

- **Flutter SDK** with Dart `^3.5.0` (`pubspec.yaml` -> `environment.sdk`). CI release workflows build with Flutter `3.44.6` (`.github/workflows/cli-artifacts.yml`), and the Docker build uses `ghcr.io/cirruslabs/flutter:3.44.0` (`ariami_cli/docker/Dockerfile`).
- **Full monorepo checkout**: `ariami_web` depends on `ariami_core` via `path: ../ariami_core` in `pubspec.yaml`, so build from inside the repository root rather than copying `ariami_web/` out by itself.
- **Chrome or Chromium** (for local `flutter run -d chrome` development).

## Installing dependencies

```bash
cd ariami_web
flutter pub get
```

## Running in development

Start an Ariami server locally first (for example `ariami_cli` or `ariami_desktop` listening on port `8080`), then launch Ariami Web in Chrome pointed at that server via `ARIAMI_DEV_API_ORIGIN`:

```bash
cd ariami_web
flutter run -d chrome --dart-define=ARIAMI_DEV_API_ORIGIN=http://127.0.0.1:8080
```

Why `ARIAMI_DEV_API_ORIGIN` is needed in dev:

- `flutter run -d chrome` serves the app from a random `http://localhost:<port>` dev server that does not host the `/api/` routes.
- `resolveWebSameOriginUri()` (`lib/web_host/web_platform_actions.dart`) checks `String.fromEnvironment('ARIAMI_DEV_API_ORIGIN')` before falling back to `Uri.base`.
- `ariami_core`'s CORS middleware (`middleware_and_metrics_part.dart`) automatically allows loopback origins (`localhost`, `127.0.0.1`, `::1`), so dev requests from Chrome succeed without modifying server CORS settings.

Optional compile-time flag:

- `--dart-define=ARIAMI_LASTFM_API_KEY=<key>` embeds a default Last.fm API key for Music Discovery (`lib/player/services/music_discovery_controller.dart`). Leaving it unset lets users or server owners configure a key in the UI.

## Building a production bundle

Build the release web bundle with `--base-href /play/`:

```bash
cd ariami_web
flutter build web --release --base-href /play/
```

The output lands in `ariami_web/build/web/`.

**Keep `--base-href /play/` when hosting from an Ariami server.** `web/index.html` uses `<base href="$FLUTTER_BASE_HREF">` to resolve `flutter_bootstrap.js`, `ariami_web_audio.js`, `ariami_web_store.js`, `manifest.json`, and Flutter assets, and `web/manifest.json` scopes the PWA to `/play/`. Building without `--base-href /play/` produces a bundle that tries to fetch assets from `/` and breaks under `/play/`.

## Hosting with an Ariami server

Once built, any Ariami server automatically detects `ariami_web/build/web/` when started from the monorepo checkout, or a packaged `web_player/` directory in release/Docker layouts.

`WebPlayerAssetsResolver` (`ariami_core/lib/services/server/web_player_assets_resolver.dart`) checks these directories in order for an `index.html`:

1. The path in the `ARIAMI_WEB_PLAYER_DIR` environment variable (if set)
2. `<executableDir>/web_player`
3. `<executableDir>/../web_player`
4. `<executableDir>/../Resources/web_player`
5. `<workingDir>/web_player`
6. `<workingDir>/../ariami_web/build/web`
7. `<workingDir>/ariami_web/build/web`
8. Relative to the running `.dart` script (`../ariami_web/build/web` and `web_player`)

When copying a fresh build into an existing standalone `ariami_cli` or Docker deployment, copy the contents of `ariami_web/build/web/` into its `web_player/` folder (or point `ARIAMI_WEB_PLAYER_DIR` at `ariami_web/build/web`) and restart the server. In Docker (`ariami_cli/docker/Dockerfile`), `ariami_web` is already built and copied into `/opt/ariami/web_player/` automatically.

## Deploying behind an HTTPS reverse proxy

When exposing your Ariami server through Nginx, Caddy, Traefik, or Cloudflare Tunnel so you can access `/play/` over HTTPS (enabling PWA installation and clipboard PNG copy):

- **Proxy both `/play/` and `/api/` to the same origin**: Ariami Web talks to `/api/...` on the browser's current origin. Serving `/play/` and `/api/` under the same hostname and protocol avoids CORS and mixed-content issues.
- **Forward WebSocket upgrades for `/api/ws`**: Ariami Connect and live library sync require `Upgrade` and `Connection: upgrade` headers (and long read timeouts) on `/api/ws`.
- **Forward the original `Host` header**: `ariami_core`'s CORS check compares `Origin` against the incoming `Host` header.
- **Avoid long immutable caching on `/play/index.html` and `/play/flutter_bootstrap.js`**: The Ariami server already returns `cache-control: no-cache` for `/play/` assets so browsers pick up updates after a server upgrade.
- **Support `Range` requests on `/api/stream/`**: Keep byte-range headers intact so browser seeking works reliably.

## Static analysis and verification

Run static analysis inside `ariami_web/`:

```bash
cd ariami_web
flutter analyze
```

`ariami_web` does not currently have a standalone `test/` directory. Server-side tests covering `/play/` routing, redirects, auth exemptions, and asset directory resolution live in `ariami_core`:

```bash
cd ariami_core
dart test test/services/server/http_server_web_player_test.dart test/services/server/web_player_assets_resolver_test.dart
```
