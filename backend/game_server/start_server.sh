#!/bin/bash
# Starts the Godot dedicated server in the foreground: it receives Docker's signals directly and
# its output goes to "docker compose logs game_server", the only log: the server writes no log files.
set -euo pipefail

# Log files left by builds that still wrote them: they hold usernames and would never expire
rm -rf "$HOME/.local/share/godot/app_userdata/Ice Skating/logs"

echo "Starting Ice Skating game server on port ${WEBSOCKET_PORT:-7001}, API ${API_SERVER_URL:-unset}"
# ServerManager reads the arguments by position: keep this order.
exec /app/IceSkating.x86_64 --server --websocket-port="${WEBSOCKET_PORT:-7001}" --max-players="${MAX_PLAYERS:-32}"
