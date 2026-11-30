#!/usr/bin/env bash
# Bootstraps the whole MVP locally: 2 K3s "sites", CloudNativePG primary/replica,
# demo app, Zero-Trust policies and the edge layer (WAF + HAProxy failover).
source "$(dirname "$0")/lib.sh"
require docker k3d kubectl

if ! docker network inspect "$NETWORK_NAME" >/dev/null 2>&1; then
  log "Creating inter-site network $NETWORK_NAME ($NETWORK_SUBNET)"
  docker network create --subnet "$NETWORK_SUBNET" "$NETWORK_NAME" >/dev/null
fi

for site in "${SITES[@]}"; do
  if ! k3d cluster list "$site" >/dev/null 2>&1; then
    log "Creating K3s cluster $site"
    k3d cluster create "$site" --network "$NETWORK_NAME" --servers 1 --agents 0 --wait --timeout 300s
  fi
done

log "Building $APP_IMAGE"
docker build -q -t "$APP_IMAGE" "$ROOT_DIR/app" >/dev/null
for site in "${SITES[@]}"; do
  k3d image import "$APP_IMAGE" -c "$site" >/dev/null
done

DB_PASSWORD="$(kc site-a -n "$NS" get secret app-db-credentials -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || true)"
DB_PASSWORD="${DB_PASSWORD:-$(openssl rand -hex 16)}"

for site in "${SITES[@]}"; do
  log "Installing CloudNativePG $CNPG_VERSION and admission policy on $site"
  kc "$site" apply --server-side -f \
    "https://github.com/cloudnative-pg/cloudnative-pg/releases/download/v${CNPG_VERSION}/cnpg-${CNPG_VERSION}.yaml" >/dev/null
  kc "$site" apply -f "$ROOT_DIR/deploy/policies/" >/dev/null
  kc "$site" apply -f "$ROOT_DIR/deploy/base/namespace.yaml" >/dev/null
  kc "$site" -n "$NS" create secret generic app-db-credentials \
    --type kubernetes.io/basic-auth --from-literal=username=app --from-literal=password="$DB_PASSWORD" \
    --dry-run=client -o yaml | kc "$site" apply -f - >/dev/null
done
for site in "${SITES[@]}"; do
  kc "$site" -n cnpg-system rollout status deploy/cnpg-controller-manager --timeout=300s
done

log "Deploying site A (primary)"
kc site-a apply -k "$ROOT_DIR/deploy/site-a" >/dev/null
wait_for_pg site-a

log "Linking site B to site A (replication certificates + endpoint)"
kc site-a -n "$NS" get secret pg-replication -o jsonpath='{.data.tls\.crt}' | base64 -d > /tmp/site-a-repl.crt
kc site-a -n "$NS" get secret pg-replication -o jsonpath='{.data.tls\.key}' | base64 -d > /tmp/site-a-repl.key
kc site-a -n "$NS" get secret pg-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > /tmp/site-a-ca.crt
kc site-b -n "$NS" create secret tls site-a-replication --cert=/tmp/site-a-repl.crt --key=/tmp/site-a-repl.key \
  --dry-run=client -o yaml | kc site-b apply -f - >/dev/null
kc site-b -n "$NS" create secret generic site-a-ca --from-file=ca.crt=/tmp/site-a-ca.crt \
  --dry-run=client -o yaml | kc site-b apply -f - >/dev/null
rm -f /tmp/site-a-repl.crt /tmp/site-a-repl.key /tmp/site-a-ca.crt

SITE_A_IP="$(docker inspect -f "{{(index .NetworkSettings.Networks \"$NETWORK_NAME\").IPAddress}}" k3d-site-a-server-0)"
kc site-b apply -f - >/dev/null <<YAML
apiVersion: discovery.k8s.io/v1
kind: EndpointSlice
metadata:
  name: site-a-pg
  namespace: $NS
  labels:
    kubernetes.io/service-name: site-a-pg
addressType: IPv4
ports:
  - name: postgres
    port: 30432
    protocol: TCP
endpoints:
  - addresses: ["$SITE_A_IP"]
YAML

log "Deploying site B (replica)"
kc site-b apply -k "$ROOT_DIR/deploy/site-b" >/dev/null
wait_for_pg site-b

for site in "${SITES[@]}"; do
  kc "$site" -n "$NS" rollout status deploy/hybrid-app --timeout=300s
done

log "Starting edge layer (ModSecurity WAF + HAProxy)"
docker compose -f "$ROOT_DIR/edge/docker-compose.yml" up -d

log "Waiting for the edge to serve traffic"
for _ in $(seq 1 60); do
  curl -fs "$EDGE_URL/" >/dev/null 2>&1 && break
  sleep 2
done
curl -fs "$EDGE_URL/" || fail "edge is not serving traffic"
echo
ok "Platform is up: app via WAF on $EDGE_URL, HAProxy stats on http://localhost:8404/stats"
