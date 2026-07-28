# Friends SMP — Dockerized Minecraft Server

A Fabric-based, **offline-mode** Minecraft server for up to ~6 friends, running on an
always-on laptop. All mods are **server-side only** — friends join with a plain
**vanilla client**, nothing to install.

- **Version:** Minecraft `26.2` (Fabric)
- **Mode:** offline (`ONLINE_MODE=FALSE`) — no Mojang auth required
- **Public address:** `purposes-unglazed.gl.joinmc.link` (via playit.gg — no port needed)
- **Access:** whitelist-only, enforced (see [Whitelist](#whitelist--add-friends-by-editing-a-file-no-restart))
- **Image:** [`itzg/minecraft-server`](https://docker-minecraft-server.readthedocs.io/)

## Quick start

```bash
cd ~/MinecraftServer
docker compose up -d          # start (first run downloads server + mods; give it a few min)
docker compose logs -f        # watch startup / progress
```

First boot downloads the Fabric server and all mods, then generates the world. When
you see `Done (…)! For help, type "help"`, it's ready.

Stop / restart:

```bash
docker compose stop           # graceful stop (world is saved)
docker compose down           # stop + remove container (data persists in ./data)
docker compose up -d          # start again / apply config changes
docker compose pull && docker compose up -d   # upgrade the image
```

## How friends connect

- **Over the internet:** `purposes-unglazed.gl.joinmc.link` — no port needed (an SRV
  record points at the tunnel behind the scenes). Keep this address among friends.
- **Same network (LAN):** `192.168.0.156:25565`

Everyone must be **on the whitelist** and use a **`26.2`** client to match the server.

> **Note:** ViaVersion (client-version bridging) was left out — on `26.2` it only has
> unstable _alpha_ builds, and `26.2` is already the newest version so there's nothing
> newer to bridge. It can be added later once it ships a stable release for this version.

## Mods included

| Category        | Mods                                                                  |
| --------------- | --------------------------------------------------------------------- |
| Library         | Fabric API _(auto-pulled as a dependency)_                            |
| Performance     | Lithium, FerriteCore, Krypton\*, C2ME, ScalableLux, Alternate Current |
| Tools           | spark (profiler), Chunky (world pre-gen)                              |
| Quality of life | No Chat Reports                                                       |

\* **Krypton** and **C2ME** are marked optional (`krypton?`, `c2me-fabric?` in the compose
file) and are **currently skipped** — on `26.2` they only have pre-release (alpha/beta)
builds, and we avoid pulling unstable jars. The server won't fail to start over them, and
each is re-checked on every restart, so it'll be picked up automatically once a stable
`26.2` build exists. Heads-up: C2ME has been beta-only across the whole `26.x` line (last
stable was for `1.21.11`, Dec 2025), so don't count on it returning soon. World-gen lag is
better addressed with **Chunky** pre-generation (see [Common admin tasks](#common-admin-tasks)).

Mods are fetched by the container from Modrinth, with versions auto-matched to the
server version and dependencies resolved. To add/remove mods, edit `MODRINTH_PROJECTS`
in `docker-compose.yml` and run `docker compose up -d`.

## RCON & "bound locally only"

**RCON** (Remote Console) is a protocol for sending server console commands — `stop`,
`whitelist add`, `op`, `say`, etc. — without being in-game. This image uses it internally.

**Bound locally only:** the RCON port (`25575`) is **not** published to the network in
`docker-compose.yml`, so nobody on the LAN or the tunnel can reach the admin console —
it's usable only from this machine. Run commands like this:

```bash
docker exec -i minecraft rcon-cli          # interactive admin console
docker exec minecraft rcon-cli list        # one-off: who's online
docker exec minecraft rcon-cli say Hello    # broadcast a message
```

You can also attach to the live server console: `docker attach minecraft`
(detach without stopping it with **Ctrl-p Ctrl-q**).

## Common admin tasks

```bash
# Make yourself an operator (admin)
docker exec minecraft rcon-cli op YourName

# Pre-generate the world so exploring isn't laggy (run once, e.g. 3000-block radius)
docker exec minecraft rcon-cli chunky radius 3000
docker exec minecraft rcon-cli chunky start
# ...check progress with: docker exec minecraft rcon-cli chunky progress

# Diagnose lag
docker exec minecraft rcon-cli spark profiler start
```

> **Auto-pause note:** the server freezes when no one is online. If you start a long
> Chunky pre-gen with nobody connected, it will pause after
> `AUTOPAUSE_TIMEOUT_EST` (10 min). Either stay connected while it runs, or temporarily
> set `ENABLE_AUTOPAUSE: "FALSE"` and `docker compose up -d`.

## Whitelist — add friends by editing a file (no restart)

The whitelist is **on and enforced**, and `whitelist.txt` is the **single source of
truth**. Edit that file (one username per line) and the `whitelist-sync` sidecar applies
it to the live server within ~5 seconds — no restart, no command.

- **Add:** append the exact username. **Remove:** delete its line. Both sync live.
- **Case-sensitive!** This is an offline server, so a player's identity is a UUID
  derived from the *exact* spelling of their username (including a real Mojang account's
  capitalization). If the case is wrong, the UUID won't match and they'll be refused.
- Under the hood the sidecar computes each player's **offline** UUID and writes
  `data/whitelist.json`, then runs `whitelist reload`. It deliberately does **not** use
  `rcon-cli whitelist add`, because on an offline server that resolves real accounts to
  their *online* UUID — which never matches the offline UUID they actually join with.
- Check it's working: `docker compose logs -f whitelist-sync`

## Internet access via playit.gg

The `playit` service tunnels the server to the internet with no router port-forwarding.
**This is already configured and live** at `purposes-unglazed.gl.joinmc.link`.

- Secret key lives in `.env` as `PLAYIT_SECRET_KEY`.
- The Minecraft Java tunnel (→ local `25565`) is configured on the playit.gg dashboard.
- Check the agent: `docker compose logs -f playit`

Auto-pause still works: playit only connects to the server when a player actually
joins through it, so an empty server still parks at ~0% CPU.

**If you ever need to recreate it** (new machine / new account): generate a secret at
<https://playit.gg/account/setup/wizard/new-account/docker/docker-name>, put it in `.env`,
`docker compose up -d`, then add a **Minecraft Java** tunnel → local port `25565` on the
dashboard to get a public address.

## Backups

Manual, on-demand world backups via `./backup.sh`:

```bash
./backup.sh
```

- Writes a timestamped archive to `./backups/world-YYYYmmdd-HHMMSS.tgz`.
- If the server is awake it flushes the world first (`save-off` / `save-all`) for a
  consistent snapshot, then re-enables saving (`save-on`). If the server is auto-paused
  (empty), the on-disk world is already quiesced, so it archives directly — works either
  way, and never wakes the server.
- Excludes regenerable data (mods, libraries, cache, logs, jars); keeps world + configs.
- Prunes archives older than **7 days** automatically (edit `KEEP_DAYS` in the script).

**Restore** (overwrites the current world):

```bash
docker compose stop mc
tar xzf backups/world-YYYYmmdd-HHMMSS.tgz -C data
docker compose up -d mc
```

> Want it automatic? Add a daily host cron entry (the script handles the paused server on
> its own): `0 4 * * * cd ~/MinecraftServer && ./backup.sh >> backups/backup.log 2>&1`

## Files

- `docker-compose.yml` — the `mc` (server), `playit` (tunnel), and `whitelist-sync` services
- `.env` — RCON password + playit secret key (keep private)
- `whitelist.txt` — editable whitelist (single source of truth); append a name to add a friend
- `scripts/whitelist-sync.sh` — the watcher used by the `whitelist-sync` service
- `backup.sh` — manual world backup (writes to `./backups/`)
- `backups/` — timestamped world archives (auto-pruned after 7 days)
- `wipe-logs.sh` — clears Minecraft + Docker logs without a restart (Docker part needs sudo)
- `data/` — world, configs, mods, logs (created on first run)
