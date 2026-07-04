#!/usr/bin/env bash
# Manual world backup for the Minecraft server. Run whenever you want a snapshot:
#   ./backup.sh
#
# - If the server is awake, it flushes the world (save-off/save-all) for a
#   consistent snapshot, then resumes saving (save-on).
# - If the server is auto-paused (empty), the on-disk world is already quiesced,
#   so it archives directly without needing RCON.
# - Keeps the last KEEP_DAYS days of backups in ./backups and prunes older ones.
set -euo pipefail
cd "$(dirname "$0")"

CONTAINER="minecraft"
DATA="./data"
BACKUP_DIR="./backups"
KEEP_DAYS=7

mkdir -p "$BACKUP_DIR"
ts="$(date +%Y%m%d-%H%M%S)"
out="$BACKUP_DIR/world-$ts.tgz"

RCON_PW="$(grep '^RCON_PASSWORD=' .env | cut -d= -f2-)"
rc() { timeout 20 docker exec "$CONTAINER" rcon-cli --host 127.0.0.1 --port 25575 --password "$RCON_PW" "$@"; }

flushed=0
if rc list >/dev/null 2>&1; then
  echo "[backup] server awake — flushing world"
  rc save-off  >/dev/null || true
  rc save-all flush >/dev/null || true
  sleep 5
  flushed=1
else
  echo "[backup] server paused/unreachable — archiving quiesced on-disk world"
fi

echo "[backup] creating $out"
tar czf "$out" \
  --exclude='./mods' \
  --exclude='./libraries' \
  --exclude='./cache' \
  --exclude='./logs' \
  --exclude='./crash-reports' \
  --exclude='./*.jar' \
  -C "$DATA" .

# Always turn saving back on if we turned it off
if [ "$flushed" = 1 ]; then
  rc save-on >/dev/null || true
  echo "[backup] save-on restored"
fi

echo "[backup] done: $out ($(du -h "$out" | cut -f1))"

pruned="$(find "$BACKUP_DIR" -maxdepth 1 -name 'world-*.tgz' -mtime +"$KEEP_DAYS" -print -delete | wc -l | tr -d ' ')"
echo "[backup] pruned $pruned backup(s) older than $KEEP_DAYS days"
echo "[backup] current backups:"; ls -1sh "$BACKUP_DIR"/world-*.tgz 2>/dev/null || true
