#!/usr/bin/env bash
# Scenario 3: the same gate used in CI accepts the hardened app image and rejects a vulnerable one.
# Load shared paths and defaults.
source "$(dirname "$0")/lib.sh"
# Ensure Docker builds images and Trivy scans them.
require docker trivy

# Run the image vulnerability policy used by this local demonstration.
gate() { trivy image --quiet --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 "$@"; }

# Announce the scan of the application image.
log "Scanning the application image $APP_IMAGE"
# Build the application image locally without printing build progress.
docker build -q -t "$APP_IMAGE" "$ROOT_DIR/app" >/dev/null
# Fail if the application image violates the configured Trivy gate.
gate "$APP_IMAGE" >/dev/null || fail "app image should pass the gate"
# Report that the application image passed the policy.
echo "$APP_IMAGE -> accepted"

# Announce the scan of the deliberately outdated test image.
log "Scanning a deliberately vulnerable image"
# Build the sample image containing known old dependencies.
docker build -q -t hybrid-app:vulnerable "$ROOT_DIR/demo/vulnerable-image" >/dev/null
# Print recent findings; a zero exit status means the expected gate did not reject it.
if gate --format table hybrid-app:vulnerable | tail -n 25; then
  # Treat acceptance of this deliberately vulnerable image as a failed demonstration.
  fail "vulnerable image should have been rejected"
fi
# Report that the vulnerable sample was rejected by the policy.
echo "hybrid-app:vulnerable -> rejected"
# Confirm that both expected outcomes were observed.
ok "Trivy gate blocks vulnerable images before deployment"
