#!/usr/bin/env bash
# Load shared names and paths used to remove the local stack.
source "$(dirname "$0")/lib.sh"
# Stop edge services and remove any Compose-created orphan containers.
docker compose -f "$ROOT_DIR/edge/docker-compose.yml" down -v --remove-orphans || true
# Delete each local k3d cluster; tolerate clusters that are already absent.
for site in "${SITES[@]}"; do k3d cluster delete "$site" || true; done
# Remove the shared Docker network if it still exists.
docker network rm "$NETWORK_NAME" >/dev/null 2>&1 || true
# Confirm the cleanup sequence has completed.
ok "Everything removed"
