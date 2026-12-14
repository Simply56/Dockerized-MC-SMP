# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

An operations repo (not an application) that runs a **Fabric Minecraft server for friends**
via Docker Compose on an always-on HP mini PC (`hp-minipc`, 2-core i3, 7.2 GiB RAM, so keep
the heap at about 4G). There is no build/test/lint step — work here is
editing `docker-compose.yml` / helper scripts and driving the running containers. Minecraft
is pinned to version **`26.4`**, offline mode, whitelist-enforced, exposed to the internet
through a playit.gg tunnel at `purposes-unglazed.gl.joinmc.link`.

## Common commands

```bash
docker compose up -d            # start / apply any config change (recreates changed services)
docker compose ps               # health of mc, playit, whitelist-sync
docker compose logs -f mc       # live server console (also: playit, whitelist-sync)
docker compose restart mc       # restart just the server (also re-checks Modrinth for mod updates)

docker exec minecraft rcon-cli <cmd>      # run a server console command (e.g. list, op, say, stop)
./players.sh                    # who's online (reports 0 without waking an auto-paused server)
./backup.sh                     # world backup -> ./backups (KEEP_DAYS=4), rsync to oracle; cron runs it daily 04:00
./wipe-logs.sh                  # clear Minecraft + Docker logs (Docker part needs sudo)
```

Add a whitelisted player: **append the username to `whitelist.txt`** and save — do not use
RCON or a compose env for this (see below).

## Architecture / things that are easy to get wrong

**Three services, two networks.** `mc` (the server) and `whitelist-sync` are on the default
bridge network; `whitelist-sync` reaches the server's RCON at `mc:25575`. `playit` uses
`network_mode: host` so it can forward to the server on `127.0.0.1:25565`. RCON (`25575`) is
**never published** to the host/LAN — administer via `docker exec minecraft rcon-cli ...`.

**Offline mode → name-derived UUIDs (the #1 gotcha).** With `ONLINE_MODE=FALSE`, a player's
identity is a version-3 UUID hashed from their username, *not* their Mojang account UUID.
Minecraft stores op/whitelist/ban permissions by UUID. So: **never `op`/whitelist a player
before they have connected once** (or while they're offline and uncached) — the server will
resolve the name against Mojang and store the wrong (online) UUID, and the permission won't
apply to the offline UUID they actually join as. Always do it via a live connection: the
running server derives the correct UUID (this is exactly what `whitelist-sync` relies on).

**Whitelist source of truth = `whitelist.txt`.** The `whitelist-sync` sidecar
(`scripts/whitelist-sync.sh`) polls that file every 5s, rewrites `data/whitelist.json` with
each name's **offline** UUID, then runs `whitelist reload` over RCON. Adds and removals both
sync. It deliberately avoids `rcon-cli whitelist add`, which would store the online UUID.
Names are case-sensitive. Do **not** add a
`WHITELIST` env to `docker-compose.yml` — it duplicates/competes with the file. The compose
keeps only `ENABLE_WHITELIST` / `ENFORCE_WHITELIST`.

**Mods are auto-downloaded at container start.** `MODRINTH_PROJECTS` in `docker-compose.yml`
lists Modrinth slugs; the image resolves the newest build matching `TYPE=FABRIC` + `VERSION`,
pulls dependencies (Fabric API), and re-checks on every start. A slug with a trailing `?`
(currently `c2me-fabric?`, `scalablelux?`, `no-chat-reports?`) is optional — skipped with a
warning if no stable build exists, rather than failing startup, and picked up automatically
once one is published. Bumping `VERSION` can strand mods that lack a build for the new
version — check Modrinth for every mod first, then test on a **copy** of `data/` in a
throwaway compose project with no ports or tunnel. A world can't be downgraded once a
newer version has opened it. Every mod must work server-side only (friends use vanilla
clients), so check Modrinth's `server_side`/`client_side` fields: client-only mods like
Sodium are silently skipped by Fabric and are just dead weight.

**Winter mod = biome override.** Snowy Weather is pinned by version ID
(`snowy-weather:9aHCK9od`, its 1.3.3 beta built for 26.4 snapshots) because it has no
stable 26.4 release. Its white grass/leaves look comes from hard-coded `grass_color` /
`foliage_color` in its biome files, so it works on vanilla clients. Unpin once a stable
26.4 release exists. Fallback: `kinda-winter-mode-vanilla-foliage`. Never enable two
biome-override packs at once. A `Missing data pack ...` warning at startup is harmless.

**`data/logs` is a tmpfs** owned by uid/gid 1000. Without `uid=1000,gid=1000` log4j fails
with `logs/latest.log (Permission denied)`.

**Auto-pause interactions.** The server freezes its JVM when empty (`ENABLE_AUTOPAUSE`), which
requires `MAX_TICK_TIME=-1` (watchdog disabled, so resume isn't killed). Consequences: the
`Can't keep up! ... ticks behind` line on wake is normal, not lag; and RCON is unreachable
while paused. `backup.sh` handles the latter — it flushes via RCON if the server is awake,
otherwise archives the already-quiesced on-disk world directly.

## Secrets

`.env` (gitignored) holds `RCON_PASSWORD` and `PLAYIT_SECRET_KEY`; `.env.example` documents
them. Helper scripts read `RCON_PASSWORD` from `.env`. `data/` and `backups/` are gitignored
(runtime world data and large archives).
