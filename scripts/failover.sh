#!/usr/bin/env bash
# Promotes the site B replica cluster to primary (DR runbook step, also used by demo-failover.sh).
# Load shared site names, kubectl helpers and strict shell options.
source "$(dirname "$0")/lib.sh"
# Announce the manual database promotion action.
log "Promoting site B PostgreSQL to primary"
# Disable replica mode so CloudNativePG promotes site B to a writable primary.
kc site-b -n "$NS" patch cluster pg --type merge -p '{"spec":{"replica":{"enabled":false}}}'
# Restart app pods so their connection pools reconnect to the promoted database.
kc site-b -n "$NS" rollout restart deploy/hybrid-app >/dev/null
