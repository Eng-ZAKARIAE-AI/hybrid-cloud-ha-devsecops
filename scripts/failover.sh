#!/usr/bin/env bash
# Promotes the site B replica cluster to primary (DR runbook step, also used by demo-failover.sh).
source "$(dirname "$0")/lib.sh"
log "Promoting site B PostgreSQL to primary"
kc site-b -n "$NS" patch cluster pg --type merge -p '{"spec":{"replica":{"enabled":false}}}'
kc site-b -n "$NS" rollout restart deploy/hybrid-app >/dev/null
