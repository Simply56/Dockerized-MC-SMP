#!/usr/bin/env bash
# Print the players currently connected to the Minecraft server.
#   ./players.sh
#
# - Uses RCON from inside the container (rcon-cli reads its own config there,
#   so no password is needed here).
# - Auto-pause only freezes the server once it's empty, and RCON can't answer
#   while frozen. So if data/.paused exists, report 0 players without waking it.
set -uo pipefail
cd "$(dirname "$0")"

CONTAINER="minecraft"

if [ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null)" != "true" ]; then
  echo "Server is not running (container '$CONTAINER' is down)." >&2
  exit 1
fi

if [ -e data/.paused ]; then
  echo "Server is auto-paused (nobody online): 0 players."
  exit 0
fi

if ! out="$(timeout 10 docker exec "$CONTAINER" rcon-cli list 2>&1)"; then
  echo "Could not reach the server over RCON (still starting?): $out" >&2
  exit 1
fi

# Vanilla reply: "There are N of a max of M players online: name1, name2"
if [[ "$out" =~ There\ are\ ([0-9]+)\ of\ a\ max\ of\ ([0-9]+)\ players\ online:\ ?(.*) ]]; then
  count="${BASH_REMATCH[1]}"; max="${BASH_REMATCH[2]}"; names="${BASH_REMATCH[3]}"
  echo "$count/$max players online"
  if [ "$count" -gt 0 ]; then
    tr ',' '\n' <<<"$names" | sed 's/^ *//; s/ *$//; /^$/d; s/^/  - /'
  fi
else
  # Unexpected format (e.g. a mod changed it): show it as-is.
  echo "$out"
fi
