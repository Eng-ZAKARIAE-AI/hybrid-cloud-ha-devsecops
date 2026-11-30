#!/usr/bin/env bash
# shellcheck disable=SC2034  # variables are consumed by the scripts sourcing this file
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NETWORK_NAME="${NETWORK_NAME:-hybrid-cloud}"
NETWORK_SUBNET="${NETWORK_SUBNET:-172.28.0.0/16}"
CNPG_VERSION="${CNPG_VERSION:-1.30.2}"
APP_IMAGE="${APP_IMAGE:-hybrid-app:0.1.0}"
NS=hybrid-app
SITES=(site-a site-b)
EDGE_URL="${EDGE_URL:-http://localhost:8080}"

ctx() { echo "k3d-$1"; }
kc() { local site=$1; shift; kubectl --context "$(ctx "$site")" "$@"; }
log() { printf '\033[1;34m==> %s\033[0m\n' "$*"; }
ok() { printf '\033[1;32m[OK]\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31m[FAIL]\033[0m %s\n' "$*"; exit 1; }

require() {
  for bin in "$@"; do
    command -v "$bin" >/dev/null || fail "missing dependency: $bin"
  done
}

wait_for_pg() {
  local site=$1
  log "Waiting for PostgreSQL cluster on $site"
  until kc "$site" -n "$NS" get cluster pg >/dev/null 2>&1; do sleep 2; done
  kc "$site" -n "$NS" wait cluster/pg --for=condition=Ready --timeout=600s
}
