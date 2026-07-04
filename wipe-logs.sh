#!/usr/bin/env bash
# Wipe server logs without restarting anything. Clears:
#   1. Minecraft's on-disk logs   (data/logs/latest.log + rotated *.log.gz)
#   2. Docker's captured logs      (what `docker compose logs` shows) for each service
# Usage:  ./wipe-logs.sh
set -euo pipefail
cd "$(dirname "$0")"

echo "[wipe-logs] Minecraft on-disk logs (data/logs)"
if [ -d data/logs ]; then
  [ -f data/logs/latest.log ] && : > data/logs/latest.log && echo "  - truncated latest.log"
  [ -f data/logs/debug.log ]  && : > data/logs/debug.log  && echo "  - truncated debug.log"
  gz=$(find data/logs -maxdepth 1 -name '*.log.gz' -print -delete 2>/dev/null | wc -l | tr -d ' ' || true)
  echo "  - removed ${gz:-0} archived .log.gz"
else
  echo "  - data/logs not present, skipped"
fi

echo "[wipe-logs] Docker captured logs"
clear_docker_log() {
  local svc="$1" lp
  lp=$(docker inspect --format='{{.LogPath}}' "$svc" 2>/dev/null || true)
  if [ -z "$lp" ]; then echo "  - $svc: not running / no log, skipped"; return; fi
  if truncate -s 0 "$lp" 2>/dev/null; then echo "  - $svc: cleared"; return; fi
  if sudo -n truncate -s 0 "$lp" 2>/dev/null; then echo "  - $svc: cleared (sudo)"; return; fi
  if [ -t 0 ] && sudo truncate -s 0 "$lp" 2>/dev/null; then echo "  - $svc: cleared (sudo)"; return; fi
  echo "  - $svc: needs root — run: sudo truncate -s 0 \"$lp\""
}
for svc in minecraft playit whitelist-sync; do clear_docker_log "$svc"; done

echo "[wipe-logs] done"
