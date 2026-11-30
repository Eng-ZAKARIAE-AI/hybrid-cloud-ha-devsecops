#!/usr/bin/env bash
# Scenario 4: kill the primary site, traffic and database fail over to site B without data loss.
source "$(dirname "$0")/lib.sh"

field() { python3 -c "import sys,json; print(json.load(sys.stdin)$1)"; }
deadline() { [[ $(echo "$(date +%s.%N) - $start < ${1:-120}" | bc) == 1 ]] || fail "$2"; }

log "Before the incident"
curl -fs "$EDGE_URL/" && echo
marker="order-$(date +%s)"
curl -fs -X POST "$EDGE_URL/api/items" -H 'Content-Type: application/json' -d "{\"name\":\"$marker\"}" && echo
log "Waiting until site B has replayed the write"
replicated=false
for _ in $(seq 1 30); do
  if kc site-b -n "$NS" exec pg-1 -c postgres -- psql -tAq -d app -c "SELECT count(*) FROM items WHERE name='$marker'" \
    2>/dev/null | grep -q '^1$'; then
    replicated=true
    break
  fi
  sleep 1
done
$replicated || fail "site B did not receive the write from site A"
echo "write replicated to site B"

log "CHAOS: killing every node of site A"
start=$(date +%s.%N)
mapfile -t nodes < <(docker ps -q --filter "label=k3d.cluster=site-a")
docker kill "${nodes[@]}" >/dev/null

until site=$(curl -fs "$EDGE_URL/" | field '["site"]') && [[ $site == site-b ]]; do
  deadline 60 "traffic did not switch to site B"
  sleep 0.5
done
printf 'Traffic switched to site B in %.1fs\n' "$(echo "$(date +%s.%N) - $start" | bc)"

"$ROOT_DIR/scripts/failover.sh"
until role=$(curl -fs "$EDGE_URL/" | field '["db_role"]') && [[ $role == primary ]]; do
  deadline 180 "site B database was not promoted"
  sleep 1
done
printf 'Site B database promoted to primary after %.1fs\n' "$(echo "$(date +%s.%N) - $start" | bc)"

log "Checking for data loss"
until curl -fs "$EDGE_URL/api/items?q=$marker" | grep -q "$marker"; do
  deadline 240 "write made before the outage is missing"
  sleep 1
done
echo "item '$marker' written on site A is served by site B"
curl -fs -X POST "$EDGE_URL/api/items" -H 'Content-Type: application/json' -d '{"name":"after-failover"}' || fail "site B rejects writes"
echo
ok "Disaster recovery succeeded without data loss"
echo "Restore with: make down && make up"
