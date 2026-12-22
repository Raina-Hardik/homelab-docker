# homelab justfile
# Run `just` or `just --list` to see all available recipes.
#
# Usage:
#   just init          — one-time setup: create Docker network + all host dirs
#   just up            — bring up all stacks (excluding extras)
#   just down          — bring down all stacks (excluding extras)
#   just up-<stack>    — bring up a single stack
#   just down-<stack>  — bring down a single stack
#   just logs-<stack>  — tail logs for a single stack
#   just up-extras     — bring up opt-in extras (Vaultwarden + n8n)
#   just ps            — show all running containers
#   just pull          — pull latest images for all stacks (excluding extras)
#   just pull-extras   — pull latest images for opt-in extras

set dotenv-load

set shell := ["bash", "-c"]
set windows-shell := ["pwsh.exe", "-NoProfile", "-Command"]

# UID/GID are taken from whoever runs `just` — overrides any PUID/PGID in .env.
# This ensures host-mounted directories are always owned by the right user.
# export PUID := 1000
# export PGID := 1000
host_mount_root := env('HOST_MOUNT_ROOT', './mnt/docker')

# Machine name of whoever runs `just` (bash sets HOSTNAME but does not export it,
# so compose would otherwise see it blank). Override in .env if the Tailscale name differs.
export HOSTNAME := env('HOSTNAME', `hostname -s`)

# ── Default ───────────────────────────────────────────────────────────────────

default:
    @just --list

# ── Init ──────────────────────────────────────────────────────────────────────

# One-time setup: create the Docker network and all required host-mount directories.
# Re-running is safe — mkdir -p and `docker network create ... || true` are idempotent.
init: _network _mkdirs _seed
    @echo "Init complete. Fill in .env then run: just up"

# Seed untracked config files from their tracked templates (never overwrites).
_seed:
    cp -n media/seanime.config.example.toml media/seanime.config.toml

_network:
    docker network create homelab 2>/dev/null || true

_mkdirs:
    mkdir -p \
        {{ host_mount_root }}/homarr/appdata \
        {{ host_mount_root }}/adguard/work \
        {{ host_mount_root }}/adguard/conf \
        {{ host_mount_root }}/caddy/data \
        {{ host_mount_root }}/caddy/config \
        {{ host_mount_root }}/gluetun \
        {{ host_mount_root }}/qbittorrent \
        {{ host_mount_root }}/downloads \
        {{ host_mount_root }}/downloads/books-ingest \
        {{ host_mount_root }}/media/books \
        {{ host_mount_root }}/calibre-web \
        {{ host_mount_root }}/shelfmark \
        {{ host_mount_root }}/media/tv \
        {{ host_mount_root }}/media/movies \
        {{ host_mount_root }}/media/music/playlists \
        {{ host_mount_root }}/jellyfin \
        {{ host_mount_root }}/seanime \
        {{ host_mount_root }}/sonarr \
        {{ host_mount_root }}/radarr \
        {{ host_mount_root }}/music-grabber \
        {{ host_mount_root }}/beets \
        {{ host_mount_root }}/seerr \
        {{ host_mount_root }}/prowlarr \
        {{ host_mount_root }}/navidrome \
        {{ host_mount_root }}/feishin \
        {{ host_mount_root }}/immich/upload \
        {{ host_mount_root }}/immich/model-cache \
        {{ host_mount_root }}/immich/db \
        {{ host_mount_root }}/affine/storage \
        {{ host_mount_root }}/affine/config \
        {{ host_mount_root }}/affine/postgres \
        {{ host_mount_root }}/hlbuilder/postgres \
        {{ host_mount_root }}/nextcloud \
        {{ host_mount_root }}/nextcloud-db \
        {{ host_mount_root }}/onlyoffice/data \
        {{ host_mount_root }}/onlyoffice/logs \
        {{ host_mount_root }}/forgejo \
        {{ host_mount_root }}/forgejo-runner \
        {{ host_mount_root }}/beszel \
        {{ host_mount_root }}/uptime-kuma \
        {{ host_mount_root }}/authentik/db \
        {{ host_mount_root }}/authentik/redis \
        {{ host_mount_root }}/authentik/media \
        {{ host_mount_root }}/authentik/certs \
        {{ host_mount_root }}/authentik/templates \
        {{ host_mount_root }}/zerobyte \
        {{ host_mount_root }}/vaultwarden \
        {{ host_mount_root }}/n8n \
        {{ host_mount_root }}/tdarr/server \
        {{ host_mount_root }}/tdarr/configs \
        {{ host_mount_root }}/tdarr/logs \
        {{ host_mount_root }}/tdarr/cache \
        {{ host_mount_root }}/mc
    # On SELinux hosts (Fedora/RHEL), newly created dirs under a home directory
    # inherit user_home_t which Docker containers cannot write to. Relabel to
    # container_file_t so bind mounts work without :Z on every volume entry.
    chcon -Rt container_file_t {{ host_mount_root }} 2>/dev/null || true
    @echo "Host directories ready under {{ host_mount_root }}/"

# ── Full stack (excludes extras) ──────────────────────────────────────────────

# Bring up all stacks except extras
up: up-core up-arr up-media up-cloud up-backup up-dev up-obs up-auth up-games
    @echo "All stacks up."

# Bring down all stacks except extras (reverse order to avoid dangling deps)
down: down-games down-auth down-obs down-dev down-backup down-cloud down-media down-arr down-core
    @echo "All stacks down."

# ── Core ──────────────────────────────────────────────────────────────────────

up-core:
    docker compose -f core/docker-compose.yml up -d

down-core:
    docker compose -f core/docker-compose.yml down

logs-core:
    docker compose -f core/docker-compose.yml logs -f

# ── ARR ───────────────────────────────────────────────────────────────────────

up-arr:
    docker compose -f arr/docker-compose.yml up -d

down-arr:
    docker compose -f arr/docker-compose.yml down

logs-arr:
    docker compose -f arr/docker-compose.yml logs -f

# ── Media ─────────────────────────────────────────────────────────────────────

up-media:
    # Mountpoint for the smart playlists: Docker can't create it inside the read-only music mount.
    mkdir -p {{ host_mount_root }}/media/music/playlists
    docker compose -f media/docker-compose.yml up -d

down-media:
    docker compose -f media/docker-compose.yml down

logs-media:
    docker compose -f media/docker-compose.yml logs -f

# ── Cloud ─────────────────────────────────────────────────────────────────────

up-cloud:
    docker compose -f cloud/docker-compose.yml up -d

down-cloud:
    docker compose -f cloud/docker-compose.yml down

logs-cloud:
    docker compose -f cloud/docker-compose.yml logs -f

# ── AFFiNE (cloud subset) ─────────────────────────────────────────────────────

up-affine:
    docker compose -f cloud/docker-compose.yml up -d affine-postgres affine-redis affine-migration affine

down-affine:
    docker compose -f cloud/docker-compose.yml stop affine affine-migration affine-postgres affine-redis
    docker compose -f cloud/docker-compose.yml rm -f affine affine-migration affine-postgres affine-redis

logs-affine:
    docker compose -f cloud/docker-compose.yml logs -f affine-postgres affine-redis affine-migration affine

# ── Backup ────────────────────────────────────────────────────────────────────

up-backup:
    docker compose -f backup/docker-compose.yml up -d

down-backup:
    docker compose -f backup/docker-compose.yml down

logs-backup:
    docker compose -f backup/docker-compose.yml logs -f

# ── Dev ───────────────────────────────────────────────────────────────────────

up-dev:
    docker compose -f dev/docker-compose.yml up -d

down-dev:
    docker compose -f dev/docker-compose.yml down

logs-dev:
    docker compose -f dev/docker-compose.yml logs -f

# ── Forgejo Runner (opt-in profile under dev stack) ──────────────────────────

up-runner:
    docker compose -f dev/docker-compose.yml --profile runner up -d forgejo-runner

down-runner:
    docker compose -f dev/docker-compose.yml --profile runner rm -sf forgejo-runner

logs-runner:
    docker compose -f dev/docker-compose.yml --profile runner logs -f forgejo-runner

# ── Minecraft ─────────────────────────────────────────────────────────────────

# Check Paper + plugin versions and update (interactive; pass --check to only report, --yes to apply plugin updates)
mc-update *args:
    scripts/mc-update.sh {{ args }}

# ── Music tag repair ──────────────────────────────────────────────────────────

# Match the music library against MusicBrainz and write MusicBrainz IDs only.
# Unattended: only strong matches are applied; the rest are skipped and logged.
retag-music:
    mkdir -p {{ host_mount_root }}/beets
    docker compose -f media/docker-compose.yml --profile tools run --rm --entrypoint beet beets import -q /music
    @echo "Done. Navidrome picks the new tags up on its next scan (or: Settings > Library > Rescan)."

# Same, but prompts for the files the unattended pass skipped.
retag-music-review:
    mkdir -p {{ host_mount_root }}/beets
    docker compose -f media/docker-compose.yml --profile tools run --rm --entrypoint beet beets import --timid /music

# ── Obs ───────────────────────────────────────────────────────────────────────

up-obs:
    docker compose -f obs/docker-compose.yml up -d

down-obs:
    docker compose -f obs/docker-compose.yml down

logs-obs:
    docker compose -f obs/docker-compose.yml logs -f

# ── Auth ──────────────────────────────────────────────────────────────────────

up-auth:
    docker compose -f auth/docker-compose.yml up -d

down-auth:
    docker compose -f auth/docker-compose.yml down

logs-auth:
    docker compose -f auth/docker-compose.yml logs -f

# ── Games ─────────────────────────────────────────────────────────────────────

up-games:
    docker compose -f games/docker-compose.yml up -d

down-games:
    docker compose -f games/docker-compose.yml down

logs-games:
    docker compose -f games/docker-compose.yml logs -f

# ── Extras (opt-in) ───────────────────────────────────────────────────────────

up-extras:
    docker compose -f extras/docker-compose.yml up -d

down-extras:
    docker compose -f extras/docker-compose.yml down

logs-extras:
    docker compose -f extras/docker-compose.yml logs -f

# ── Utilities ─────────────────────────────────────────────────────────────────

# Show all running containers across every stack
ps:
    docker ps --format "table {{{{.Names}}\t{{{{.Status}}\t{{{{.Ports}}"

# Pull latest images for all stacks except extras (runner is profile-gated, so skipped too)
pull:
    docker compose -f core/docker-compose.yml pull
    docker compose -f arr/docker-compose.yml pull
    docker compose -f media/docker-compose.yml pull
    docker compose -f cloud/docker-compose.yml pull
    docker compose -f backup/docker-compose.yml pull
    docker compose -f dev/docker-compose.yml pull
    docker compose -f obs/docker-compose.yml pull
    docker compose -f auth/docker-compose.yml pull
    docker compose -f games/docker-compose.yml pull

# Pull latest images for opt-in extras
pull-extras:
    docker compose -f extras/docker-compose.yml pull

# Restart a single service by name across all compose files
# Usage: just restart caddy
restart service:
    docker restart {{ service }}
