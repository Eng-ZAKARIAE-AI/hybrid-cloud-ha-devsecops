#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"
docker compose -f "$ROOT_DIR/edge/docker-compose.yml" down -v --remove-orphans || true
for site in "${SITES[@]}"; do k3d cluster delete "$site" || true; done
docker network rm "$NETWORK_NAME" >/dev/null 2>&1 || true
ok "Everything removed"
