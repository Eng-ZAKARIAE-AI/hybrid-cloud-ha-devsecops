#!/usr/bin/env bash
# Scenario 4: kill the primary site, traffic and database fail over to site B without data loss.
# Load shared site, namespace and edge settings.
source "$(dirname "$0")/lib.sh"

# Extract a JSON field from standard input using a small Python expression.
field() { python3 -c "import sys,json; print(json.load(sys.stdin)$1)"; }

# Show the current serving site and database role before the simulated outage.
log "Before the incident"
# Request the root endpoint through the WAF and print its JSON response.
curl -fs "$EDGE_URL/" && echo
# Generate a unique marker so the test write can be found after failover.
marker="order-$(date +%s)"
# Write the marker to the active site's database through the application API.
curl -fs -X POST "$EDGE_URL/api/items" -H 'Content-Type: application/json' -d "{\"name\":\"$marker\"}" && echo
# Announce that the script is waiting for asynchronous replication to catch up.
log "Waiting until site B has replayed the write"
# Track whether the marker becomes visible on the standby cluster.
replicated=false
# Poll the replica for up to thirty seconds.
for _ in $(seq 1 30); do
  # Count matching rows on site B; require exactly one replicated record.
  if kc site-b -n "$NS" exec pg-1 -c postgres -- psql -tAq -d app -c "SELECT count(*) FROM items WHERE name='$marker'" \
    2>/dev/null | grep -q '^1$'; then
    # Remember that replication succeeded.
    replicated=true
    # Stop polling after the marker has been found.
    break
  fi
  # Wait one second before checking the replica again.
  sleep 1
done
# Abort before killing the primary if the write did not reach site B.
$replicated || fail "site B did not receive the write from site A"
# Report successful replication of the pre-failure write.
echo "write replicated to site B"

# Announce that the following operation simulates complete loss of site A.
log "CHAOS: killing every node of site A"
# Record the start time used to measure traffic and database failover.
start=$(date +%s.%N)
# Collect IDs of all Docker containers labelled as site-A k3d nodes.
mapfile -t nodes < <(docker ps -q --filter "label=k3d.cluster=site-a")
# Stop all collected site-A nodes to simulate a site outage.
docker kill "${nodes[@]}" >/dev/null

# Poll the edge until HAProxy reports site B as the active application site.
until site=$(curl -fs "$EDGE_URL/" | field '["site"]') && [[ $site == site-b ]]; do sleep 0.5; done
# Print elapsed time from outage start to traffic reaching site B.
printf 'Traffic switched to site B in %.1fs\n' "$(echo "$(date +%s.%N) - $start" | bc)"

# Run the explicit database-promotion procedure for site B.
"$ROOT_DIR/scripts/failover.sh"
# Poll until the API reports that site B's database is writable primary.
until role=$(curl -fs "$EDGE_URL/" | field '["db_role"]') && [[ $role == primary ]]; do sleep 1; done
# Print elapsed time from outage start to database promotion.
printf 'Site B database promoted to primary after %.1fs\n' "$(echo "$(date +%s.%N) - $start" | bc)"

# Announce verification of the write made before the outage.
log "Checking for data loss"
# Read through the edge and fail if the marker is absent from the promoted database.
curl -fs "$EDGE_URL/api/items?q=$marker" | grep -q "$marker" || fail "write made before the outage is missing"
# Show which pre-failure item was recovered from site B.
echo "item '$marker' written on site A is served by site B"
# Verify that the promoted primary accepts a new write.
curl -fs -X POST "$EDGE_URL/api/items" -H 'Content-Type: application/json' -d '{"name":"after-failover"}' && echo
# Report success after read and write checks pass.
ok "Disaster recovery succeeded without data loss"
# Remind the user that the demo destroyed site A and how to rebuild the lab.
echo "Restore with: make down && make up"
