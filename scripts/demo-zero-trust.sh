#!/usr/bin/env bash
# Scenario 2b: east-west traffic is denied by default (NetworkPolicies) and
# non-compliant workloads are rejected at admission time.
source "$(dirname "$0")/lib.sh"
SITE=${1:-site-a}

log "Rogue pod in namespace 'default' tries to reach the app and the database on $SITE"
kc "$SITE" -n default delete pod rogue --ignore-not-found --wait >/dev/null
kc "$SITE" -n default run rogue --image=busybox:1.37 --restart=Never --command -- sleep 300 >/dev/null
kc "$SITE" -n default wait pod/rogue --for=condition=Ready --timeout=120s >/dev/null
if kc "$SITE" -n default exec rogue -- wget -q -T 3 -O- "http://hybrid-app.$NS.svc/healthz" >/dev/null 2>&1; then
  fail "rogue pod reached the app"
fi
echo "rogue -> hybrid-app:80   blocked"
if kc "$SITE" -n default exec rogue -- nc -z -w 3 "pg-rw.$NS.svc" 5432 >/dev/null 2>&1; then
  fail "rogue pod reached PostgreSQL"
fi
echo "rogue -> pg-rw:5432      blocked"
kc "$SITE" -n default delete pod rogue --wait=false >/dev/null

log "Allowed path still works: app -> PostgreSQL"
kc "$SITE" -n "$NS" exec deploy/hybrid-app -- \
  python -c "import socket; socket.create_connection(('pg-rw', 5432), 3)" || fail "app cannot reach PostgreSQL"
echo "hybrid-app -> pg-rw:5432 allowed"

reject() {
  local name=$1 overrides=$2 out
  if out=$(kc "$SITE" -n "$NS" run "$name" --image=nginx:latest --restart=Never --overrides="$overrides" 2>&1); then
    kc "$SITE" -n "$NS" delete pod "$name" --wait=false >/dev/null
    fail "non-compliant pod '$name' was admitted"
  fi
  echo "  ${out//$'\n'/$'\n  '}"
}

log "Deploying a privileged pod into the protected namespace (Pod Security 'restricted')"
reject privileged '{"spec":{"containers":[{"name":"privileged","image":"nginx:1.29","securityContext":{"privileged":true}}]}}'

log "Deploying a hardened pod that uses an ':latest' image (ValidatingAdmissionPolicy)"
reject latest-tag '{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":101,"seccompProfile":{"type":"RuntimeDefault"}},
  "containers":[{"name":"latest-tag","image":"nginx:latest",
  "securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}}]}}'

ok "Default-deny network policies and admission rules are enforced"
