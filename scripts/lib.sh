#!/usr/bin/env bash
# shellcheck disable=SC2034  # variables are consumed by the scripts sourcing this file
# Stop on errors, unset variables, and failed commands in pipelines.
set -euo pipefail

# Resolve the repository root relative to this helper, regardless of caller cwd.
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Allow overriding the Docker network name while providing a local default.
NETWORK_NAME="${NETWORK_NAME:-hybrid-cloud}"
# Define the subnet used for inter-site traffic in the local Docker network.
NETWORK_SUBNET="${NETWORK_SUBNET:-172.28.0.0/16}"
# Select the CloudNativePG release used by the local setup.
CNPG_VERSION="${CNPG_VERSION:-1.30.2}"
# Select the app image tag used by build and deployment steps.
APP_IMAGE="${APP_IMAGE:-hybrid-app:0.1.0}"
# Set the namespace shared by app and database resources.
NS=hybrid-app
# List the two site/cluster names used by the demo.
SITES=(site-a site-b)
# Allow overriding the local WAF entry URL.
EDGE_URL="${EDGE_URL:-http://localhost:8080}"

# Convert a site name to the corresponding k3d kubectl context.
ctx() { echo "k3d-$1"; }
# Run kubectl against the selected site's context.
kc() { local site=$1; shift; kubectl --context "$(ctx "$site")" "$@"; }
# Print an informational message in blue.
log() { printf '\033[1;34m==> %s\033[0m\n' "$*"; }
# Print a success message in green.
ok() { printf '\033[1;32m[OK]\033[0m %s\n' "$*"; }
# Print an error message in red and terminate the current script.
fail() { printf '\033[1;31m[FAIL]\033[0m %s\n' "$*"; exit 1; }

# Verify that each required executable can be found on PATH.
require() {
  # Check every command name supplied by the calling script.
  for bin in "$@"; do
    # Stop immediately with a useful message when a dependency is missing.
    command -v "$bin" >/dev/null || fail "missing dependency: $bin"
  done
}

# Wait until the named site's CloudNativePG cluster exists and becomes Ready.
wait_for_pg() {
  # Keep the selected site available to all kubectl calls below.
  local site=$1
  # Announce which cluster is being awaited.
  log "Waiting for PostgreSQL cluster on $site"
  # Wait for the custom resource to appear, checking every two seconds.
  until kc "$site" -n "$NS" get cluster pg >/dev/null 2>&1; do sleep 2; done
  # Wait up to ten minutes for CNPG to report the cluster as Ready.
  kc "$site" -n "$NS" wait cluster/pg --for=condition=Ready --timeout=600s
}
