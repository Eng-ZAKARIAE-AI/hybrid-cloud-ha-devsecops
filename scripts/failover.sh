#!/usr/bin/env bash
# Promotes the site B replica cluster to primary (DR runbook step, also used by demo-failover.sh).
source "$(dirname "$0")/lib.sh"
log "Promoting site B PostgreSQL to primary"
kc site-b -n "$NS" patch cluster pg --type merge -p '{"spec":{"replica":{"enabled":false}}}'

# CNPG promotes then restarts the instance, so require a stable read-write state.
stable=0
for _ in $(seq 1 180); do
  if [[ $(kc site-b -n "$NS" exec pg-1 -c postgres -- psql -tAq -c "SELECT pg_is_in_recovery()" 2>/dev/null) == f ]]; then
    stable=$((stable + 1))
    ((stable >= 5)) && break
  else
    stable=0
  fi
  sleep 1
done
((stable >= 5)) || fail "site B database did not become primary"
ok "Site B database is primary"
