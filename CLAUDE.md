# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

An operations repo (not an application) that runs a **Fabric Minecraft server for friends**
via Docker Compose on an always-on laptop. There is no build/test/lint step — work here is
editing `docker-compose.yml` / helper scripts and driving the running containers. Minecraft
is pinned to version **`26.2`**, offline mode, whitelist-enforced, exposed to the internet
through a playit.gg tunnel at `purposes-unglazed.gl.joinmc.link`.

## Common commands

```bash
docker compose up -d            # start / apply any config change (recreates changed services)
docker compose ps               # health of mc, playit, whitelist-sync
docker compose logs -f mc       # live server console (also: playit, whitelist-sync)
docker compose restart mc       # restart just the server (also re-checks Modrinth for mod updates)

docker exec minecraft rcon-cli <cmd>      # run a server console command (e.g. list, op, say, stop)
./backup.sh                     # manual world backup -> ./backups (keeps 7 days)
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
(`scripts/whitelist-sync.sh`) polls that file and runs live `rcon-cli whitelist add` for each
name (add-only; removals are manual via `rcon-cli whitelist remove`). Do **not** add a
`WHITELIST` env to `docker-compose.yml` — it duplicates/competes with the file. The compose
keeps only `ENABLE_WHITELIST` / `ENFORCE_WHITELIST`.

**Mods are auto-downloaded at container start.** `MODRINTH_PROJECTS` in `docker-compose.yml`
lists Modrinth slugs; the image resolves the newest build matching `TYPE=FABRIC` + `VERSION`,
pulls dependencies (Fabric API), and re-checks on every start. A slug with a trailing `?`
(currently `krypton?`, `c2me-fabric?`) is optional — skipped with a warning if no compatible
build exists, rather than failing startup. These two have no stable `26.2` build yet and will
be picked up automatically once one is published. Bumping `VERSION` can strand mods that lack
a build for the new version — change it deliberately.

**Auto-pause interactions.** The server freezes its JVM when empty (`ENABLE_AUTOPAUSE`), which
requires `MAX_TICK_TIME=-1` (watchdog disabled, so resume isn't killed). Consequences: the
`Can't keep up! ... ticks behind` line on wake is normal, not lag; and RCON is unreachable
while paused. `backup.sh` handles the latter — it flushes via RCON if the server is awake,
otherwise archives the already-quiesced on-disk world directly.

## Secrets

`.env` (gitignored) holds `RCON_PASSWORD` and `PLAYIT_SECRET_KEY`; `.env.example` documents
them. Helper scripts read `RCON_PASSWORD` from `.env`. `data/` and `backups/` are gitignored
(runtime world data and large archives).
