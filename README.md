# Friends SMP — Dockerized Minecraft Server

All mods are **server-side only** — friends join with a plain
**vanilla client**, nothing to install.

- **Version:** Minecraft `26.4` (Fabric)
- **Mode:** offline (`ONLINE_MODE=FALSE`) — no Mojang auth required
- **Access:** whitelist-only, enforced (see [Whitelist](#whitelist--add-friends-by-editing-a-file-no-restart))
- **Image:** [`itzg/minecraft-server`](https://docker-minecraft-server.readthedocs.io/)

## Quick start

```bash
cd ~/Dockerized-MC-SMP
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
- **Same network (LAN):** `192.168.0.195:25565` (DHCP-assigned: if it stops working,
  check `hostname -I` on the server)
- **Tailscale:** `100.109.0.119:25565` (only for devices on the tailnet)

Everyone must be **on the whitelist** and use a **`26.4`** client to match the server.

> **Note:** ViaVersion (lets other client versions join) is not installed. Add it if
> friends can't all be on the same client version.

## Mods included

| Category        | Mods                                                                  |
| --------------- | --------------------------------------------------------------------- |
| Library         | Fabric API _(auto-pulled as a dependency)_                            |
| Performance     | Lithium, FerriteCore, Krypton, Alternate Current, C2ME\*, ScalableLux\* |
| Gameplay        | Snowy Weather† (snow everywhere, frozen water, white grass/leaves)    |
| Tools           | spark (profiler), Chunky (world pre-gen)                              |
| Quality of life | No Chat Reports\*                                                     |

\* **Optional** (trailing `?` in the compose file) and **currently skipped on `26.4`**:
C2ME and ScalableLux only have alpha builds, and No Chat Reports has no `26.4` build yet
(it does little on an offline server anyway). The server starts without them, and each
is re-checked on every restart, so it's picked up automatically once a stable `26.4`
build exists. World-gen lag is better addressed with **Chunky** pre-generation (see
[Common admin tasks](#common-admin-tasks)).

† **Snowy Weather is pinned to its `1.3.3` beta** (`snowy-weather:9aHCK9od`): it has no
stable `26.4` release yet, and the beta was built for 26.4 snapshots. It's a pure data
pack (biome temperatures below zero, white grass/leaves colours sent to vanilla clients,
snow piling up to 8 layers) and its biome files match vanilla 26.4's structure. Once a
stable 26.4 release appears, change the entry back to plain `snowy-weather`.
Fallback if it ever breaks: `kinda-winter-mode-vanilla-foliage` (snow, but vanilla green
grass). Both override the same biomes, so **never enable both at once**.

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
# Who's online right now (safe while auto-paused: reports 0 without waking it)
./players.sh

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

`./backup.sh` runs **daily at 04:00** (hp-minipc local time) from the `srsen` user's
crontab, and can also be run by hand:

```bash
./backup.sh
```

- Writes a timestamped archive to `./backups/world-YYYYmmdd-HHMMSS.tgz`.
- If the server is awake it flushes the world first (`save-off` / `save-all`) for a
  consistent snapshot, then re-enables saving (`save-on`). If the server is auto-paused
  (empty), the on-disk world is already quiesced, so it archives directly — works either
  way, and never wakes the server.
- Excludes regenerable data (mods, libraries, cache, logs, jars); keeps world + configs.
- Prunes archives more than `KEEP_DAYS` (**4**) full days old, which leaves the 5 newest
  daily backups (about 16 GB). Edit `KEEP_DAYS` in the script to change it.
- Only one run at a time: a run started while another is still going exits right away.
- Cron runs append their output to `backups/backup.log`.
- Then mirrors `./backups/` to `oracle:~/mc-backups/` with rsync `--delete-after`, so
  the remote copy is pruned the same way. A failed sync only prints a warning.

**Restore** (overwrites the current world):

```bash
docker compose stop mc
tar xzf backups/world-YYYYmmdd-HHMMSS.tgz -C data
docker compose up -d mc
```

> **Version note:** Minecraft can't load a world after it has been opened by a newer
> version. `world-20261212-172643.tgz` and older backups are `26.2` worlds: restore them
> only with `VERSION: "26.2"` (the `snapshot/mc-26.2` git branch).

**Cron entry** (`crontab -l` on hp-minipc). The crontab isn't stored in this repo, so on
a new machine recreate it from here:

```
0 4 * * * cd /home/srsen/Dockerized-MC-SMP && ./backup.sh >> backups/backup.log 2>&1
```

## Files

- `docker-compose.yml` — the `mc` (server), `playit` (tunnel), and `whitelist-sync` services
- `.env` — RCON password + playit secret key (keep private)
- `whitelist.txt` — editable whitelist (single source of truth); append a name to add a friend
- `scripts/whitelist-sync.sh` — the watcher used by the `whitelist-sync` service
- `backup.sh` — world backup, daily via cron (writes to `./backups/`, mirrors to `oracle`)
- `players.sh` — prints who's currently online
- `backups/` — timestamped world archives (auto-pruned after 4 days) + `backup.log`
- `wipe-logs.sh` — clears Minecraft + Docker logs without a restart (Docker part needs sudo)
- `data/` — world, configs, mods (created on first run). `data/logs` is a RAM-only
  tmpfs inside the container, so server log files are lost on every restart; use
  `docker compose logs` for history.
