#!/usr/bin/env bash
# Scenario 2b: east-west traffic is denied by default (NetworkPolicies) and
# non-compliant workloads are rejected at admission time.
# Load the shared kubectl helpers and namespace configuration.
source "$(dirname "$0")/lib.sh"
# Let callers select a site; default to the primary site.
SITE=${1:-site-a}

# Announce tests from an untrusted pod in the default namespace.
log "Rogue pod in namespace 'default' tries to reach the app and the database on $SITE"
# Remove a leftover pod from an earlier interrupted run.
kc "$SITE" -n default delete pod rogue --ignore-not-found --wait >/dev/null
# Create an unprivileged BusyBox pod to simulate a workload outside the app namespace.
kc "$SITE" -n default run rogue --image=busybox:1.37 --restart=Never --command -- sleep 300 >/dev/null
# Wait until the test pod is running before attempting network requests.
kc "$SITE" -n default wait pod/rogue --for=condition=Ready --timeout=120s >/dev/null
# A successful request would mean the app ingress policy allowed unexpected traffic.
if kc "$SITE" -n default exec rogue -- wget -q -T 3 -O- "http://hybrid-app.$NS.svc/healthz" >/dev/null 2>&1; then
  # Fail the demonstration if the untrusted pod reaches the app.
  fail "rogue pod reached the app"
fi
# Report that the app's ingress policy blocked the test pod.
echo "rogue -> hybrid-app:80   blocked"
# Check that the untrusted pod also cannot open a PostgreSQL connection.
if kc "$SITE" -n default exec rogue -- nc -z -w 3 "pg-rw.$NS.svc" 5432 >/dev/null 2>&1; then
  # Fail the demonstration if the untrusted pod reaches PostgreSQL.
  fail "rogue pod reached PostgreSQL"
fi
# Report that the database ingress policy blocked the test pod.
echo "rogue -> pg-rw:5432      blocked"
# Remove the temporary rogue pod without waiting for deletion.
kc "$SITE" -n default delete pod rogue --wait=false >/dev/null

# Announce the positive connectivity check for the permitted app-to-database path.
log "Allowed path still works: app -> PostgreSQL"
# Execute a short TCP connection attempt from an application pod; Python succeeds
# only if PostgreSQL port 5432 is reachable from that pod.
kc "$SITE" -n "$NS" exec deploy/hybrid-app -- \
  python -c "import socket; socket.create_connection(('pg-rw', 5432), 3)" || fail "app cannot reach PostgreSQL"
# Report that the permitted database path is open.
echo "hybrid-app -> pg-rw:5432 allowed"

# Attempt to create non-compliant pods and fail if the API admits them.
reject() {
  # Keep the requested pod name and admission override JSON.
  local name=$1 overrides=$2 out
  # Capture kubectl's response; a successful create means admission did not reject it.
  if out=$(kc "$SITE" -n "$NS" run "$name" --image=nginx:latest --restart=Never --overrides="$overrides" 2>&1); then
    # Remove the unexpected pod before reporting the policy failure.
    kc "$SITE" -n "$NS" delete pod "$name" --wait=false >/dev/null
    # Fail because this workload should have been rejected.
    fail "non-compliant pod '$name' was admitted"
  fi
  # Print the API rejection message with indentation for readability.
  echo "  ${out//$'\n'/$'\n  '}"
}

# Announce the Pod Security restricted-profile enforcement check.
log "Deploying a privileged pod into the protected namespace (Pod Security 'restricted')"
# Try to create a privileged pod; the reject helper expects admission to deny it.
reject privileged '{"spec":{"containers":[{"name":"privileged","image":"nginx:1.29","securityContext":{"privileged":true}}]}}'

# Announce the ValidatingAdmissionPolicy image-tag enforcement check.
log "Deploying a hardened pod that uses an ':latest' image (ValidatingAdmissionPolicy)"
# Supply otherwise hardened pod fields so the latest-tag rule is the expected rejection.
reject latest-tag '{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":101,"seccompProfile":{"type":"RuntimeDefault"}},
  "containers":[{"name":"latest-tag","image":"nginx:latest",
  "securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}}]}}'

# Report success after the network and admission checks have all behaved as expected.
ok "Default-deny network policies and admission rules are enforced"
