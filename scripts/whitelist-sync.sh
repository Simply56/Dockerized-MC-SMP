#!/usr/bin/env bash
# Watches whitelist.txt and applies changes to the live server via RCON.
# Append a username to the file and save -> the player is whitelisted within a
# few seconds, no server restart. Add-only (removals are not synced; use
# `docker exec minecraft rcon-cli whitelist remove <Name>` for those).
set -u

FILE="${WATCH_FILE:-/whitelist.txt}"
: "${RCON_HOST:=mc}"
: "${RCON_PORT:=25575}"
: "${RCON_PASSWORD:?RCON_PASSWORD must be set}"
INTERVAL="${SYNC_INTERVAL:-5}"

rc() { rcon-cli --host "$RCON_HOST" --port "$RCON_PORT" --password "$RCON_PASSWORD" "$@"; }

echo "[whitelist-sync] watching $FILE (every ${INTERVAL}s) -> ${RCON_HOST}:${RCON_PORT}"

last=""
while true; do
  if [ -f "$FILE" ]; then
    cur="$(md5sum "$FILE" 2>/dev/null | cut -d' ' -f1)"
    if [ "$cur" != "$last" ]; then
      echo "[whitelist-sync] change detected — syncing names"
      while IFS= read -r line || [ -n "$line" ]; do
        name="$(printf '%s' "$line" | tr -d '[:space:]')"
        [ -z "$name" ] && continue
        case "$name" in \#*) continue ;; esac        # skip comment lines
        out="$(rc whitelist add "$name" 2>&1)"
        echo "[whitelist-sync]   $name -> $out"
      done < "$FILE"
      last="$cur"
    fi
  fi
  sleep "$INTERVAL"
done
