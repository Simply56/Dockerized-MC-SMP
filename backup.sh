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
REMOTE_HOST="oracle"
REMOTE_DIR="~/mc-backups/"

mkdir -p "$BACKUP_DIR"
ts="$(date +%Y%m%d-%H%M%S)"
out="$BACKUP_DIR/world-$ts.tgz"

RCON_PW="$(grep '^RCON_PASSWORD=' .env | cut -d= -f2-)"
rc() { timeout 20 docker exec "$CONTAINER" rcon-cli --host 127.0.0.1 --port 25575 --password "$RCON_PW" "$@"; }

flushed=0

# Safety net: no matter how the script exits (success, error, or interrupt),
# if we turned autosave off, make sure it gets turned back on.
restore_save() {
  if [ "$flushed" = 1 ]; then
    rc save-on >/dev/null 2>&1 || true
    echo "[backup] save-on restored"
  fi
}
trap restore_save EXIT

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
  --exclude='session.lock' \
  -C "$DATA" . || {
    tar_status=$?
    if [ "$tar_status" -ne 1 ]; then
      echo "[backup] FATAL: tar failed with exit code $tar_status" >&2
      exit "$tar_status"
    fi
    echo "[backup] note: tar reported changed files during read (non-fatal), archive still created"
  }

# save-on is now handled by the restore_save trap above, but this line stays
# for clarity in normal-path output ordering (trap fires after this either way).
echo "[backup] done: $out ($(du -h "$out" | cut -f1))"

pruned="$(find "$BACKUP_DIR" -maxdepth 1 -name 'world-*.tgz' -mtime +"$KEEP_DAYS" -print -delete | wc -l | tr -d ' ')"
echo "[backup] pruned $pruned backup(s) older than $KEEP_DAYS days"
echo "[backup] current backups:"; ls -1sh "$BACKUP_DIR"/world-*.tgz 2>/dev/null || true

echo "[backup] syncing to $REMOTE_HOST:$REMOTE_DIR"
rsync -avz --delete-after -e ssh "$BACKUP_DIR"/ "$REMOTE_HOST:$REMOTE_DIR" \
  || echo "[backup] WARNING: remote sync failed"

