#!/usr/bin/env bash
# Scenario 3: the same gate used in CI accepts the hardened app image and rejects a vulnerable one.
source "$(dirname "$0")/lib.sh"
require docker trivy

gate() { trivy image --quiet --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 "$@"; }

log "Scanning the application image $APP_IMAGE"
docker build -q -t "$APP_IMAGE" "$ROOT_DIR/app" >/dev/null
gate "$APP_IMAGE" >/dev/null || fail "app image should pass the gate"
echo "$APP_IMAGE -> accepted"

log "Scanning a deliberately vulnerable image"
docker build -q -t hybrid-app:vulnerable "$ROOT_DIR/demo/vulnerable-image" >/dev/null
if gate --format table hybrid-app:vulnerable | tail -n 25; then
  fail "vulnerable image should have been rejected"
fi
echo "hybrid-app:vulnerable -> rejected"
ok "Trivy gate blocks vulnerable images before deployment"
