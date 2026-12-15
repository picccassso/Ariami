# Ariami CLI Documentation

This documentation covers `ariami_cli`, the headless server variant of Ariami (v5.5.0). Everything here is verified against the Dart source in `bin/` and `lib/`, the Dockerfile in `docker/`, and the release scripts in this package, so the flags, paths, ports, and behaviours match the code.

## Start here

- **[`OVERVIEW.md`](OVERVIEW.md)**: what Ariami CLI is, who it is for, how the four-tab web dashboard and bundled Ariami Web player (`/play/`) work, and how it relates to `ariami_core` and client apps.
- **[`TROUBLESHOOTING.md`](TROUBLESHOOTING.md)**: symptom -> likely cause -> how to confirm -> fix walkthrough covering startup failures, port conflicts, music library problems, web player and upload issues, connectivity, auth/pairing, database corruption, Docker pitfalls, Raspberry Pi specifics, performance, transcoding, and logging.

## Reference

- **[`CLI_REFERENCE.md`](CLI_REFERENCE.md)**: every command and flag from the argument parser, plus exit codes.
- **[`CONFIGURATION.md`](CONFIGURATION.md)**: the data directory layout, every `config.json` key, every environment variable, and the Raspberry Pi/storage-based runtime tuning tables.
- **[`INSTALLATION.md`](INSTALLATION.md)**: a decision-tree guide for picking the right install/deployment path and linking into the full guide for it.
- **[`FAQ.md`](FAQ.md)**: short, source-verified answers to common questions.

## Shared behaviour documented in sibling packages

- **[`ariami_core/docs/LISTENING_STATS.md`](../../ariami_core/docs/LISTENING_STATS.md)**: what counts as a play and listened time, how that differs from Spotify's counting, and the full Spotify Extended Streaming History import pipeline. The CLI dashboard exposes the same import and removal (`lib/web/services/spotify_import_service.dart`), backed by `ariami_core`.
- **[`ariami_web/docs/README.md`](../../ariami_web/docs/README.md)**: documentation for Ariami Web, the browser music player bundled with Ariami CLI releases and Docker images at `/play/`.

## Package guides

These guides live alongside this `docs/` folder, and the reference docs link into them where relevant:

- [`../HEADLESS.md`](../HEADLESS.md): primary SSH, Raspberry Pi, NAS, and homelab install and operations guide.
- [`../README.md`](../README.md): package-level quick start.
- [`../REBUILD.md`](../REBUILD.md): building from source, rebuilding the web dashboard and web player, and cross-compiling Linux releases.
- [`../SETUP.txt`](../SETUP.txt): condensed plain-text install and usage sheet bundled inside release zips.
- [`../docker/DOCKER.md`](../docker/DOCKER.md): Docker and Compose build, run, networking, and security notes.
