# FAQ

Every answer below is verified against the v5.5.0 codebase, with links to the full reference docs.

**Does Ariami CLI copy, move, or modify my music files?**
Scanning is strictly read-only: the scanner reads audio files to extract tags and artwork and stores your folder path in `config.json` without copying files into the data directory (`ariami_core/lib/services/library/file_scanner.dart`). The only feature that writes into your music folder is the optional, owner-only **Upload music** tool in the web dashboard, and it only writes files you explicitly upload.

**What audio formats does the library scanner pick up?**
`.mp3`, `.m4a`, `.mp4`, `.flac`, `.wav`, `.aiff`, `.ogg`, `.opus`, `.wma`, `.aac`, and `.alac`, matched case-insensitively (`ariami_core`'s `FileScanner.supportedExtensions`). The dashboard's **Upload music** tool accepts those same audio extensions plus `.lrc`, `.txt` (lyrics sidecars), and `.jpg`, `.jpeg`, `.png`, `.webp` (cover art). See [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md#scan-finds-zero-tracks-or-far-fewer-than-expected) if tracks are missing after a scan.

**Does Ariami CLI include a browser music player?**
Yes. Release zips and Docker images bundle the Ariami Web player in `web_player/` and serve it at `http://<host>:<port>/play/`. When bundled, the startup banner prints the `Web Player` URL and the dashboard header shows an **Open Web Player** button. See [`ariami_web/docs/README.md`](../../ariami_web/docs/README.md) for player features.

**Can I run it on a different port, or run more than one instance?**
Yes. On first run, `ariami_cli start --port 9000` (or `ARIAMI_PORT=9000`) binds and saves that port; later `start` runs reuse the saved port, so to move an existing native install, stop it, edit `server_port` in `config.json`, and start again. To run multiple instances on one host, give each its own `ARIAMI_DATA_DIR` and port, passing the matching `ARIAMI_DATA_DIR` to `start`, `stop`, `status`, and `reset`. See [`CLI_REFERENCE.md`](CLI_REFERENCE.md) and [`CONFIGURATION.md`](CONFIGURATION.md).

**Where are passwords stored, and how?**
In `users.json` inside the Ariami data directory, hashed with `bcrypt`. On Unix, `users.json` is chmod `600` and its parent directory is chmod `700` (`ariami_core/lib/utils/secure_file_permissions.dart`); Windows uses per-user profile ACLs. `status` and startup banners never print passwords, session tokens, or QR registration secrets.

**Can I expose Ariami to the public internet?**
Keep Ariami on LAN, Tailscale, or another VPN for normal personal use. For a deliberately public deployment, put a maintained HTTPS reverse proxy in front of Ariami, set `ARIAMI_PUBLIC_ORIGIN` to the proxy's HTTPS origin, keep Ariami's raw HTTP port bound to loopback only, and set `ARIAMI_TRUST_PROXY_HEADERS=1` only if your proxy overwrites incoming `X-Forwarded-For` headers. See the Security sections in [`../HEADLESS.md`](../HEADLESS.md#security-posture) and [`../docker/DOCKER.md`](../docker/DOCKER.md#security-notes).

**Does Ariami CLI require Docker?**
Docker is optional. Prebuilt native release zips are available for Linux x64, Linux arm64 (including Raspberry Pi), macOS arm64, and Windows x64. See [`INSTALLATION.md`](INSTALLATION.md).

**What happens to my music folder if I run `reset`?**
Your music stays untouched in both `--setup` and `--factory` scopes. `ariami_core`'s `ResetService` actively refuses to delete any path that equals, contains, or is nested inside your configured music folder (`ariami_core/lib/services/reset/reset_service.dart`). See [`CONFIGURATION.md`](CONFIGURATION.md#reset-scopes).

**How do I completely start over?**
Run `ariami_cli reset --factory` (interactive; type `RESET` to confirm) or `ariami_cli reset --factory -y` (scripted), or use the **Reset Ariami** button on the dashboard's Server tab. Factory reset removes the catalogue and curation databases, accounts, sessions, and caches, and disables start-on-boot while leaving your music files untouched. See [`CLI_REFERENCE.md`](CLI_REFERENCE.md#reset---setup----factory---yes-y).

**Is there a native desktop GUI server as well?**
`ariami_cli` is headless and managed through its served web dashboard from any browser on your network (or `http://localhost:<port>` locally). The public monorepo also includes a separate GUI desktop server package (`ariami_desktop`).

**Why is my Raspberry Pi (or other ARM64 box) using lower concurrency limits than expected?**
Ariami scales down concurrency, transcode slots, and cache sizes on Raspberry Pi hardware, and conservatively applies Pi tuning to unrecognised ARM64 Linux hosts. See [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md#raspberry-pi--arm64-specifics) and [`CONFIGURATION.md`](CONFIGURATION.md#runtime-tuning-raspberry-pi--storage-detection).

**Where do I go when something fails?**
Check [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md) for symptom-by-symptom diagnosis and fixes tied directly to the source code.
