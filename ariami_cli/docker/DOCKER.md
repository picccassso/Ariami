# Ariami CLI Docker

This image packages Ariami CLI as a headless music server along with the web dashboard, the bundled Ariami Web player (`/play/`), Sonic transcoding, and FFmpeg for artwork thumbnails. The container runs the HTTP server in the foreground with `--server-mode`, matching Docker process supervision.

## Build

Run this from the repository root:

```bash
cd /path/to/Ariami
docker build -f ariami_cli/docker/Dockerfile -t ariami-cli .
```

Prebuilt multi-platform images (`linux/amd64` and `linux/arm64`) are also published to `ghcr.io/picccassso/ariami-cli`.

## Run on a Linux Server (Recommended: Zero Config)

On Linux (Raspberry Pi, NAS, homelab), use host networking. Ariami detects the machine's real LAN and Tailscale addresses automatically, so setup URLs and the mobile QR code work with no extra environment variables:

```bash
docker run -d \
  --name ariami \
  --network host \
  -v ariami-data:/data \
  -v "/path/to/Music:/music:ro" \
  ariami-cli
```

With `--network host`, the server listens on port `8080` directly (no `-p` mapping is needed). Host networking also lets the server answer LAN auto-discovery (UDP beacon on `45420` + mDNS on `5353`), so client apps on the LAN find it immediately.

To use another host-network port, set `ARIAMI_PORT`. Discovery announces the configured port, and the container healthcheck follows it automatically:

```bash
docker run -d \
  --name ariami \
  --network host \
  -e ARIAMI_PORT=2000 \
  -e ARIAMI_ADVERTISED_HOST=docker-media-vm.infra.example.com \
  -v ariami-data:/data \
  -v "/path/to/Music:/music:ro" \
  ariami-cli
```

`ARIAMI_ADVERTISED_HOST` is optional. Omit it to let Ariami advertise the detected LAN/Tailscale addresses on port `2000`, or set it when you want a stable DNS name as the primary address in QR codes and setup URLs (non-overridden LAN/Tailscale endpoints continue to refresh normally).

## Run on Docker Desktop (macOS / Windows)

Docker Desktop containers run inside a Linux VM and only see the VM's internal network, so publish the port and tell Ariami which host addresses to advertise:

```bash
docker run -d \
  --name ariami \
  -p 8080:8080 \
  -e ARIAMI_ADVERTISED_LAN_HOST=192.168.1.50 \
  -e ARIAMI_ADVERTISED_TAILSCALE_HOST=100.x.y.z \
  -v ariami-data:/data \
  -v "/path/to/Music:/music:ro" \
  ariami-cli
```

Set `ARIAMI_ADVERTISED_LAN_HOST` to the host machine's LAN IP for same-network devices. Set `ARIAMI_ADVERTISED_TAILSCALE_HOST` to the host machine's Tailscale IP for remote devices on the same tailnet. Setup URLs, `/api/server-info`, and the mobile QR code advertise both reachable hosts, and client apps automatically pick one they can reach.

`ARIAMI_ADVERTISED_HOST` remains available as a primary/LAN shorthand for older setups. Prefer the explicit LAN and Tailscale variables when you want to control both paths independently.

Note on auto-discovery: broadcast and multicast traffic cannot cross Docker's bridge network, so port-mapped containers cannot answer UDP/mDNS discovery probes. Clients on the same subnet can still discover the server via subnet port scanning as long as the mapped port stays within `8080` to `8099`. On Linux, prefer host networking for instant discovery. Ariami prints a best-effort startup hint when it sees a typical Docker bridge address (`172.16.0.0/12`).

## Publishing on a Different Host Port

Ariami advertises the port it binds inside the container. If you publish it on a different host port (for example `-p 2000:8080`), set `ARIAMI_ADVERTISED_PORT` to the host-side port so setup URLs and QR codes match what clients reach:

```bash
docker run -d \
  --name ariami \
  -p 2000:8080 \
  -e ARIAMI_ADVERTISED_LAN_HOST=192.168.1.50 \
  -e ARIAMI_ADVERTISED_PORT=2000 \
  -v ariami-data:/data \
  -v "/path/to/Music:/music:ro" \
  ariami-cli
```

Only the advertised port changes; the container still binds `8080`, so the healthcheck and the right-hand side of `-p` keep using `8080`. Values outside `1` to `65535` are ignored with a startup warning, falling back to the bound port.

Alternatively, bind the custom port inside the container too:

```bash
-e ARIAMI_PORT=2000 -p 2000:2000
```

In bridge mode, the right-hand (container) port in `-p` must match `ARIAMI_PORT`. A mismatched mapping such as `-e ARIAMI_PORT=2000 -p 8080:8080` reports healthy (because the internal healthcheck queries port `2000`) while the published port forwards to an unused container port.

Keep the published port inside `8080` to `8099` if you want subnet port-scan discovery fallback to find the server automatically; outside that range, clients need the server address entered manually.

## First-Run Setup & Web Player

Open `http://<host>:<port>` and complete the first-run wizard (`8080` unless `ARIAMI_PORT` or a host-side mapping changes it). Choose `/music` as the music folder, wait for the initial scan, and create the owner account using the one-time setup code shown in `docker logs ariami`.

When the wizard reaches its final transition step, Ariami completes setup in place and stays running in the foreground under Docker supervision.

Once setup is done, the bundled Ariami Web player is available at `http://<host>:<port>/play/` and from the **Open Web Player** button in the dashboard header.

## Data & Music Mounts

Ariami stores its state in `/data` via `ARIAMI_DATA_DIR=/data` (baked into the image). Keep that volume when upgrading or recreating the container.

Music files are read from `/music`. Mounting `/music:ro` (read-only) is recommended if you manage your library outside Ariami. If you want to use the dashboard's **Upload music** feature to upload files from a browser into your library, mount `/music` read-write and ensure it is writable by uid `10001`.

## Security Notes

The container runs as the unprivileged `ariami` user (uid `10001`). Only `/data` is writable by default; `/opt/ariami` and a `:ro` `/music` mount stay read-only.

- A named `/data` volume (as in the examples above) receives the right ownership automatically. If you bind-mount a host directory to `/data`, make it writable by uid `10001`: `chown -R 10001 /path/to/data`.
- The `/music` bind mount must be readable by uid `10001` (world-readable files work out of the box). Keep it `:ro` unless you want browser uploads.

Keep Ariami on your LAN or VPN, and avoid port-forwarding it to the public internet.

For a deliberately public deployment, put a maintained HTTPS reverse proxy in front of the container and publish port `8080` on loopback only (for example `127.0.0.1:8080:8080`). Set both:

```bash
-e ARIAMI_PUBLIC_ORIGIN=https://review.ariami.xyz \
-e ARIAMI_TRUST_PROXY_HEADERS=1
```

`ARIAMI_PUBLIC_ORIGIN` must be HTTPS with no path, query, fragment, or credentials. Keep the container's HTTP port blocked at the firewall so only the reverse proxy's HTTPS port is internet-reachable, and configure the proxy to overwrite (not append to) any client-supplied `X-Forwarded-For` header.

## Commands

Because the image entrypoint is `/opt/ariami/bin/ariami_cli`, one-off commands run by passing arguments after the image name:

```bash
docker run --rm -v ariami-data:/data ariami-cli --version
docker run --rm -v ariami-data:/data ariami-cli status
```

For an already-running container:

```bash
docker exec ariami /opt/ariami/bin/ariami_cli status
docker exec ariami /opt/ariami/bin/ariami_cli --version
docker exec ariami /opt/ariami/bin/ariami_cli stop
docker stop ariami
```

Use `docker stop` for normal container shutdown. `ariami_cli stop` is also available, though it is primarily meant for daemonized non-container installs.

## Healthcheck

The image includes a Docker healthcheck targeting the bound `ARIAMI_PORT`, defaulting to:

```text
http://127.0.0.1:8080/api/ping
```

Inspect container health with:

```bash
docker ps
docker inspect --format '{{.State.Health.Status}}' ariami
```

## Update Without Losing Data

Keep `/data` mounted at the same named volume or host directory, update the image tag in Compose, then recreate only Ariami:

```bash
docker compose pull ariami
docker compose up -d --no-deps ariami
docker compose logs --tail=100 ariami
```

Compose preserves the mounted data while replacing the container. Back up `/data` before upgrading, pin immutable image tags, and avoid `docker compose down -v` unless you intend to delete named-volume data.

## Compose

From `ariami_cli/docker`, edit the `./music:/music:ro` bind mount in [docker-compose.yml](docker-compose.yml) to point at your music folder, then run:

```bash
cd ariami_cli/docker
docker compose up -d --build
docker compose logs -f
```
