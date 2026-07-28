#!/usr/bin/env bash
# Syncs whitelist.txt -> the server's whitelist.json using OFFLINE (name-derived)
# UUIDs, then reloads it live. This is the correct scheme for an offline-mode
# server: a player's identity is a v3 UUID hashed from their exact username, so
# we must NOT use `rcon-cli whitelist add` (that resolves real Mojang accounts to
# their ONLINE UUID, which never matches the offline UUID they join with).
#
# whitelist.txt is the single source of truth: names present here are whitelisted,
# names removed here are un-whitelisted on the next change. Usernames are
# case-sensitive (the offline UUID is derived from the exact string).
set -u

FILE="${WATCH_FILE:-/whitelist.txt}"
WLJSON="${WHITELIST_JSON:-/data/whitelist.json}"
: "${RCON_HOST:=mc}"
: "${RCON_PORT:=25575}"
: "${RCON_PASSWORD:?RCON_PASSWORD must be set}"
INTERVAL="${SYNC_INTERVAL:-5}"

regenerate() {
  python3 - "$FILE" "$WLJSON" <<'PY'
import sys, os, json, hashlib, uuid, tempfile
src, dst = sys.argv[1], sys.argv[2]
def offline_uuid(name):
    h = bytearray(hashlib.md5(("OfflinePlayer:" + name).encode("utf-8")).digest())
    h[6] = (h[6] & 0x0f) | 0x30   # version 3
    h[8] = (h[8] & 0x3f) | 0x80   # IETF variant
    return str(uuid.UUID(bytes=bytes(h)))
names, seen = [], set()
with open(src) as f:
    for line in f:
        n = line.strip()
        if not n or n.startswith("#"):
            continue
        if n.lower() in seen:      # de-dupe, keep first spelling
            continue
        seen.add(n.lower()); names.append(n)
entries = [{"uuid": offline_uuid(n), "name": n} for n in names]
fd, tmp = tempfile.mkstemp(dir=os.path.dirname(dst))
with os.fdopen(fd, "w") as o:
    json.dump(entries, o, indent=2)
os.chmod(tmp, 0o644)               # server (uid 1000) must be able to read it
os.replace(tmp, dst)               # atomic
print(", ".join(names) if names else "(empty)")
PY
}

echo "[whitelist-sync] watching $FILE -> $WLJSON (offline-UUID mode, every ${INTERVAL}s)"
last=""
need_reload=0
while true; do
  if [ -f "$FILE" ]; then
    cur="$(md5sum "$FILE" | cut -d' ' -f1)"
    if [ "$cur" != "$last" ]; then
      if out="$(regenerate 2>&1)"; then
        echo "[whitelist-sync] regenerated whitelist.json: $out"
        last="$cur"; need_reload=1
      else
        echo "[whitelist-sync] ERROR regenerating: $out"
      fi
    fi
    if [ "$need_reload" = 1 ]; then
      if rcon-cli --host "$RCON_HOST" --port "$RCON_PORT" --password "$RCON_PASSWORD" whitelist reload >/dev/null 2>&1; then
        echo "[whitelist-sync] reloaded on live server"
        need_reload=0
      # else: server likely paused/unreachable — keep need_reload=1 and retry
      fi
    fi
  fi
  sleep "$INTERVAL"
done
