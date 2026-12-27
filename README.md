# homelab-docker

Self-hosted homelab stack split into focused Docker Compose stacks and managed with `just`.

This document describes the current running architecture and how to operate it. It is intentionally not a changelog.

## What This Repo Runs

### Core
- AdGuard Home (DNS filtering)
- Caddy with Tailscale integration (reverse proxy + service-bound HTTPS certs)
- Homarr dashboard

### ARR
- Gluetun (VPN tunnel)
- qBittorrent (torrent client, traffic forced through Gluetun)
- Prowlarr (indexer aggregator)
- FlareSolverr (Cloudflare bypass proxy for Prowlarr indexers, internal only)
- Sonarr (TV show automation)
- Radarr (movie automation)
- Shelfmark (book search and download by title or ISBN, routed through Gluetun)
- smelt (H.265 re-encoder with web dashboard, Intel iGPU-accelerated)

### Media
- Jellyfin (media server)
- Seanime (hardware-accelerated anime client/server)
- Navidrome (music server)
- Feishin (music player UI for Navidrome)
- Music Grabber (music download automation)
- Calibre-Web Automated (ebook library and reader)

### Cloud
- AFFiNE (documentation/workspace)
- Immich server
- Immich machine learning
- Immich PostgreSQL (pgvecto-rs)
- Immich Redis
- Nextcloud
- Nextcloud MariaDB
- HLBuilder (homelab planner + MCP server; web, backend, IPAM, PostgreSQL)

### Backup
- Zerobyte (restic control plane)

### Dev
- Forgejo (service: `forgejo`)
- Forgejo Act Runner (profile-based, opt-in)

### Obs
- Beszel hub
- Beszel agent (host network)
- Dozzle
- Uptime Kuma

### Auth
- Pocket ID

### Extras (opt-in)
- Vaultwarden
- n8n

### Games
- Minecraft PaperMC (2-player survival server, autopause when idle)

## Repository Layout

```text
.
|-- auth/
|   `-- docker-compose.yml
|-- backup/
|   `-- docker-compose.yml
|-- arr/
|   `-- docker-compose.yml
|-- cloud/
|   `-- docker-compose.yml
|-- core/
|   |-- Caddyfile
|   `-- docker-compose.yml
|-- dev/
|   `-- docker-compose.yml
|-- extras/
|   `-- docker-compose.yml
|-- games/
|   `-- docker-compose.yml
|-- media/
|   |-- docker-compose.yml
|   |-- seanime.config.example.toml
|   `-- seanime.config.toml   (gitignored; seeded by `just init`)
|-- obs/
|   `-- docker-compose.yml
|-- .env.example
|-- justfile
`-- README.md
```

## Prerequisites

### Recommended Hardware

This stack is designed around and tested on an Intel N-series / Core Ultra U-class mini PC. The reference build:

| Component | Recommendation |
|-----------|---------------|
| CPU | Intel Core i5-1235U (or similar 12th-gen U/P-series) |
| iGPU | Intel Iris Xe (required for VA-API hardware transcode in Jellyfin, Seanime, smelt) |
| RAM | 16 GB minimum (32 GB recommended) — 16 GB is workable with zRAM enabled (see below) |
| Boot/data drive | 250 GB NVMe SSD minimum for OS + Docker bind-mounts |
| Bulk media | Any additional storage (HDD, second SSD, NAS mount) for `/mnt/docker` or media libraries |

> Tested on Fedora Linux 44 (Server Edition). 16 GB is tight but stable with zRAM active and a 15 GB swapfile; services like Immich ML and Nextcloud will occasionally swap under concurrent load.

### Host Software

Install the following on the Linux host before cloning this repo:

**Docker Engine** (Compose v2 built-in):
```bash
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker $USER   # log out and back in after this
```

**`just` command runner:**
```bash
curl --proto '=https' --tlsv1.2 -sSf https://just.systems/install.sh | bash -s -- --to /usr/local/bin
```

**Tailscale** (must be running on the host — Caddy mounts its socket):
```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
```

### Intel VA-API Drivers (Hardware Acceleration)

Required for smelt H.265 re-encoding and Jellyfin/Seanime hardware decode. On 12th-gen Intel (Alder Lake / Iris Xe) use the `iHD` driver, not the legacy `i965`:

**Fedora:**
```bash
sudo dnf install -y intel-media-driver libva-utils
```

**Debian / Ubuntu:**
```bash
sudo apt install -y intel-media-va-driver-non-free libva-utils
```

**Arch Linux:**
```bash
sudo pacman -S intel-media-driver libva-utils
```

Verify the driver loads correctly:
```bash
LIBVA_DRIVER_NAME=iHD vainfo
```

You should see `VAProfileH264*` and `VAProfileHEVC*` entries. If you see errors, check that the running kernel has `i915` loaded (`lsmod | grep i915`).

Add your user to the `render` group so Docker containers can access `/dev/dri` without running as root:
```bash
sudo usermod -aG render,video $USER
```

### Jellyfin transcoding

Jellyfin keeps these in its data directory, not in this repo, so set them once
in Dashboard → Playback → Transcoding after a fresh install:

- Hardware acceleration: **Intel QuickSync (QSV)**, device `/dev/dri/renderD128`
- Hardware decoding: H264, HEVC, MPEG2, VC1, VP8, VP9, AV1, HEVC 10bit, VP9
  10bit, HEVC RExt 8/10bit and 12bit
- Low-power H.264 and HEVC encoders: on (the iGPU loads the HuC firmware)
- Allow encoding in HEVC: on; AV1: off (Iris Xe decodes AV1 but can't encode it)
- Tone mapping: on, BT.2390 (uses OpenCL, which the `jellyfin-opencl-intel`
  mod in `media/docker-compose.yml` installs; it applies Dolby Vision metadata)
- Throttle transcodes and delete segments: on
- Dashboard → Playback → Trickplay: hardware decoding and encoding on,
  keyframe-only extraction on

### Memory: zRAM + Swap

With 16 GB RAM, enable zRAM and set a swap of 10–15 GB. This keeps the system stable when Immich ML, Nextcloud, and media containers all run concurrently.

**zRAM** (`zram-generator` is included in Fedora by default; install on other distros if needed):
```bash
sudo dnf install -y zram-generator   # Fedora (likely already installed)
sudo pacman -S zram-generator        # Arch
```

`/etc/systemd/zram-generator.conf`:
```ini
[zram0]
zram-size = ram / 2
compression-algorithm = zstd
```

**Swapfile (12 GB example):**
```bash
sudo fallocate -l 12G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap defaults 0 0' | sudo tee -a /etc/fstab
```

Tune swappiness to prefer zRAM over disk swap under normal load:
```bash
echo 'vm.swappiness=10' | sudo tee /etc/sysctl.d/99-swap.conf
sudo sysctl -p /etc/sysctl.d/99-swap.conf
```

### Kernel Devices

Confirm these exist before running `just up`:

```bash
ls /dev/net/tun       # Gluetun VPN tunnel
ls /dev/dri/renderD*  # Intel iGPU for VA-API
ls /var/run/tailscale/tailscaled.sock  # Caddy Tailscale integration
```

If `/dev/net/tun` is missing:
```bash
sudo modprobe tun
echo 'tun' | sudo tee /etc/modules-load.d/tun.conf
```

## First-Time Setup

1. Copy environment template:

```bash
cp .env.example .env
```

2. Fill in required values in `.env`.

3. Initialize network and bind-mount directories:

```bash
just init
```

4. Pull images (recommended):

```bash
just pull
```

5. Start default stacks (everything except extras and runner):

```bash
just up
```

## Day-to-Day Commands

```bash
# Per-stack lifecycle
just up-core      && just down-core
just up-arr       && just down-arr
just up-media     && just down-media
just up-cloud     && just down-cloud
just up-backup    && just down-backup
just up-dev       && just down-dev
just up-obs       && just down-obs
just up-auth      && just down-auth
just up-games     && just down-games
just up-extras    && just down-extras

# Logs
just logs-core
just logs-arr
just logs-media
just logs-cloud
just logs-backup
just logs-dev
just logs-obs
just logs-auth
just logs-games
just logs-extras

# Utilities
just ps
just pull
just restart <container-name>
```

Runner is separate from `just up`:

```bash
just up-runner
just down-runner
just logs-runner
```

## Routing and Access

Caddy routes services on Tailscale subdomains under `TS_DOMAIN`.

Common endpoints:
- `https://home.<TS_DOMAIN>` (Homarr)
- `https://adguard.<TS_DOMAIN>`
- `https://qbit.<TS_DOMAIN>`
- `https://prowlarr.<TS_DOMAIN>`
- `https://sonarr.<TS_DOMAIN>`
- `https://radarr.<TS_DOMAIN>`
- `https://music.<TS_DOMAIN>` (Music Grabber)
- `https://smelt.<TS_DOMAIN>`
- `https://jellyfin.<TS_DOMAIN>`
- `https://anime.<TS_DOMAIN>`
- `https://navidrome.<TS_DOMAIN>`
- `https://feishin.<TS_DOMAIN>`
- `https://shelfmark.<TS_DOMAIN>` (book search)
- `https://books.<TS_DOMAIN>` (ebook library)
- `https://immich.<TS_DOMAIN>`
- `https://affine.<TS_DOMAIN>`
- `https://hl.<TS_DOMAIN>` (HLBuilder; MCP at `/mcp`)
- `https://nextcloud.<TS_DOMAIN>`
- `https://backup.<TS_DOMAIN>`
- `https://forgejo.<TS_DOMAIN>`
- `https://beszel.<TS_DOMAIN>`
- `https://dozzle.<TS_DOMAIN>`
- `https://uptime.<TS_DOMAIN>`
- `https://pocketid.<TS_DOMAIN>`

Extras routes are defined but commented in `core/Caddyfile`:
- `vault.<TS_DOMAIN>`
- `n8n.<TS_DOMAIN>`

## Networking Model

- All compose stacks use the shared external Docker network: `homelab`
- **Port binding strategy**: Web UIs are NOT exposed to the host. All services are accessed through Caddy reverse proxy via Tailscale HTTPS.
  - Exception: `DNS` (AdGuard on 53/tcp+udp) — system-level DNS requirement
  - Exception: Torrent protocol ports (Gluetun on 6881/tcp+udp) — required for DHT peer connectivity
  - Exception: Forgejo SSH (host `2222`) — optional, can be replaced with Tailscale SSH
  - Exception: Minecraft (25565/tcp) — game protocol, direct TCP, no HTTP proxy
- qBittorrent uses `network_mode: service:gluetun` (no independent network)
- Prowlarr and Shelfmark are also routed through Gluetun
- Beszel agent runs on host networking (`0.0.0.0:45876`)
- Beszel hub is accessed via Caddy (`beszel.<TS_DOMAIN>`)

## Storage Model

All persistent data is bind-mounted under:
- `${HOST_MOUNT_ROOT:-/mnt/docker}`

`just init` creates expected directories automatically.

## Environment Variables

Use `.env.example` as the source of truth. Important groups:

- System: `TZ`, `PUID`, `PGID`, `HOST_MOUNT_ROOT`
- Core/Tailscale/Caddy: `TS_DOMAIN`, `TS_AUTHKEY`, `TS_TAG`, `ACME_EMAIL`, `LOCAL_DOMAIN`
- ARR VPN: `VPN_*`, `OPENVPN_USER`, `OPENVPN_PASSWORD`
- ARR: `SMELT_API_TOKEN`
- Cloud: `IMMICH_DB_PASSWORD`, `REDIS_PASSWORD`, `NEXTCLOUD_*`
- Cloud: `ONLYOFFICE_JWT_SECRET`, `JWT_HEADER`
- Cloud: `HLBUILDER_DB_PASSWORD`, `HLBUILDER_SECRETS_KEY`
- Backup: `ZEROBYTE_APP_SECRET`
- Obs: `BESZEL_KEY`
- Auth: `ENCRYPTION_KEY`
- Runner: `FORGEJO_RUNNER_TOKEN`, `FORGEJO_RUNNER_NAME`
- Extras: `VAULTWARDEN_ADMIN_TOKEN`, `N8N_BASIC_AUTH_*`, `N8N_ENCRYPTION_KEY`
- Games: `MC_MOTD`, `MC_LEVEL`

## Post-Boot Actions

Some services need UI-driven setup after containers are healthy:

- AdGuard Home: complete first-run setup via `https://adguard.<TS_DOMAIN>` (Caddy routing)
- Beszel: add system in Hub UI at `https://beszel.<TS_DOMAIN>` and set `BESZEL_KEY`, then rerun `just up-obs`
- Nextcloud OnlyOffice: install/enable the OnlyOffice app in Nextcloud, set the document server URL to `http://onlyoffice/`, and use `ONLYOFFICE_JWT_SECRET` with header `Authorization`
- Pocket ID: configure providers/apps/policies via `https://pocketid.<TS_DOMAIN>`
- Uptime Kuma: create monitors in UI at `https://uptime.<TS_DOMAIN>`
- smelt: sign in at `https://smelt.<TS_DOMAIN>` with `SMELT_API_TOKEN`, then add programs for `/media/tv`, `/media/movies` and `/media/anime`. Programs that replace originals cannot be undone, so try one without that option first.
- HLBuilder: login is disabled (anyone on the tailnet is Local Admin). For MCP, open `https://hl.<TS_DOMAIN>` → Settings → MCP access → Create token (shown once), then save it to `~/.config/opencode/hlbuilder-token` (no trailing newline, `chmod 600`) and add an `mcp.hlbuilder` remote entry to `opencode.jsonc` with header `Authorization: Bearer {file:~/.config/opencode/hlbuilder-token}`, URL `https://hl.<TS_DOMAIN>/mcp`
- Calibre-Web Automated: log in at `https://books.<TS_DOMAIN>` as `admin` / `admin123` and change the password immediately
- Shelfmark (`https://shelfmark.<TS_DOMAIN>`): enable authentication; in Settings add the Prowlarr API key and the qBittorrent login; for direct downloads, turn on Direct Download and add your own mirror URLs (none ship with the app)
- Runner: generate a registration token in Forgejo (Site Admin → Actions → Runners → Create Runner), set `FORGEJO_RUNNER_TOKEN` in `.env`, then run `just up-runner`

## Music discovery

What the repo wires up for you (`just pull up` is enough):

- **Smart playlists** from `media/playlists/*.nsp`: Heavy Rotation, Rediscover (loved, unplayed 90 days), New and Unplayed, Daily Mix. They are evaluated against the Navidrome `admin` user's plays/loves, not per listener.
- **ReplayGain** tags on new downloads (Music Grabber), so volume is even across sources. Enable it in Feishin under Settings > Audio > Replay gain.
- **Last.fm agent** in Navidrome when `LASTFM_API_KEY` / `LASTFM_API_SECRET` are set in `.env`. Similar artists stay mostly empty without it.

Tag repair (run once, then after big imports): `just retag-music`. It matches files against MusicBrainz and writes only the MusicBrainz IDs, which Navidrome's similar-artist and ListenBrainz features key off. Artist, title, date and genre tags, and file names, are never touched (`media/beets/plugins/idsonly.py` strips everything else, because MusicBrainz data is wrong often enough for artists sharing a name). Only strong matches are applied; `just retag-music-review` walks the skipped ones interactively. Genres stay as downloaded, so YouTube-sourced files keep junk ones like "Entertainment".

Manual steps (these hold per-user secrets, so they can't live in git):

1. **Scrobbling**: in Navidrome, Personal > Settings, paste your ListenBrainz user token (listenbrainz.org/settings). Do the same for each user. This feeds the yearly Year in Music report and recommendations.
2. **Recommendations to files**: in Music Grabber, add your ListenBrainz username as a watched playlist source; it fans out into your "Created for You" playlists.
3. **Last.fm**: create an API account at last.fm/api/account/create, fill the two `.env` values, `just up-media`.

## Minecraft updates

Paper is pinned in `games/docker-compose.yml` (`VERSION=`) because an unpinned server once crash-looped for days when Paper moved ahead of WorldEdit/WorldGuard. `just mc-update` (needs `gum`, `jq`, `unzip`, `curl`; run it on the host that runs the container) lists the pin and every plugin jar against upstream (Paper's API and Modrinth), then lets you pick updates. It can also bump the pin, but only to a version every managed plugin has a release for. Old jars go to `plugins-backup/` in the server data directory. Use `just mc-update --check` to only report. Worlds are upgraded in place on a version bump and can't be rolled back, so back them up first.

## Notes

- Homepage host allow-list is set to `home.<TS_DOMAIN>`
- Seanime config: `media/seanime.config.example.toml` is the tracked seed template; `just init` copies it to `media/seanime.config.toml` (gitignored, mounted into the container) if missing. Seanime rewrites the live file on upgrades, so it stays out of git.
- The template password is only a startup seed (`change-me`); set a real one in the live file or in Seanime
- All service UIs are accessed via Tailscale subdomains. Caddy handles reverse proxy routing with automatic HTTPS via Tailscale certificates.
- Healthchecks are defined across all stacks and used by `depends_on: condition: service_healthy` where needed
