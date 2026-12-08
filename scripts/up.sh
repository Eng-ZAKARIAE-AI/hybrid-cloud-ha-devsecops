#!/usr/bin/env bash
# Bootstraps the whole MVP locally: 2 K3s "sites", CloudNativePG primary/replica,
# demo app, Zero-Trust policies and the edge layer (WAF + HAProxy failover).
# Load repository paths, cluster helpers and strict shell options.
source "$(dirname "$0")/lib.sh"
# Stop early if a required local infrastructure command is unavailable.
require docker k3d kubectl

# Create the shared Docker network only if it does not already exist.
if ! docker network inspect "$NETWORK_NAME" >/dev/null 2>&1; then
  # Announce the name and subnet of the inter-site Docker network.
  log "Creating inter-site network $NETWORK_NAME ($NETWORK_SUBNET)"
  # Create an isolated bridge network for the two local k3d sites.
  docker network create --subnet "$NETWORK_SUBNET" "$NETWORK_NAME" >/dev/null
fi

# Ensure that both site clusters exist.
for site in "${SITES[@]}"; do
  # Skip creation when k3d already reports this cluster.
  if ! k3d cluster list "$site" >/dev/null 2>&1; then
    # Announce which site cluster is about to be created.
    log "Creating K3s cluster $site"
    # Create one K3s server node on the shared network and wait for readiness.
    k3d cluster create "$site" --network "$NETWORK_NAME" --servers 1 --agents 0 --wait --timeout 300s
  fi
done

# Announce the application image build.
log "Building $APP_IMAGE"
# Build the application image from its Dockerfile without verbose progress output.
docker build -q -t "$APP_IMAGE" "$ROOT_DIR/app" >/dev/null
# Import the locally built image into each k3d cluster's container runtime.
for site in "${SITES[@]}"; do
  k3d image import "$APP_IMAGE" -c "$site" >/dev/null
done

# Reuse the existing database password when the primary cluster already has it.
DB_PASSWORD="$(kc site-a -n "$NS" get secret app-db-credentials -o jsonpath='{.data.password}' 2>/dev/null | base64 -d || true)"
# Otherwise generate a random hexadecimal password for this local deployment.
DB_PASSWORD="${DB_PASSWORD:-$(openssl rand -hex 16)}"

# Install CNPG and the policy resources into both site clusters.
for site in "${SITES[@]}"; do
  # Announce the operator version and destination site.
  log "Installing CloudNativePG $CNPG_VERSION and admission policy on $site"
  # Apply the pinned CloudNativePG release manifest on the server side.
  kc "$site" apply --server-side -f \
    "https://github.com/cloudnative-pg/cloudnative-pg/releases/download/v${CNPG_VERSION}/cnpg-${CNPG_VERSION}.yaml" >/dev/null
  # Apply the admission policy and its binding.
  kc "$site" apply -f "$ROOT_DIR/deploy/policies/" >/dev/null
  # Create the shared namespace and enable its policy labels.
  kc "$site" apply -f "$ROOT_DIR/deploy/base/namespace.yaml" >/dev/null
  # Create or update app database credentials without printing the secret value.
  kc "$site" -n "$NS" create secret generic app-db-credentials \
    --type kubernetes.io/basic-auth --from-literal=username=app --from-literal=password="$DB_PASSWORD" \
    --dry-run=client -o yaml | kc "$site" apply -f - >/dev/null
done
# Wait for the CNPG operator to become available on each site.
for site in "${SITES[@]}"; do
  # Do not continue until the operator controller rollout is complete.
  kc "$site" -n cnpg-system rollout status deploy/cnpg-controller-manager --timeout=300s
done

# Announce and deploy the primary site configuration.
log "Deploying site A (primary)"
# Render and apply the site-A Kustomize overlay.
kc site-a apply -k "$ROOT_DIR/deploy/site-a" >/dev/null
# Wait until the site-A PostgreSQL cluster reports Ready.
wait_for_pg site-a

# Announce transfer of the replication TLS material and endpoint configuration.
log "Linking site B to site A (replication certificates + endpoint)"
# Extract the site-A client certificate into a temporary file for transfer.
kc site-a -n "$NS" get secret pg-replication -o jsonpath='{.data.tls\.crt}' | base64 -d > /tmp/site-a-repl.crt
# Extract the matching private key into a temporary file for transfer.
kc site-a -n "$NS" get secret pg-replication -o jsonpath='{.data.tls\.key}' | base64 -d > /tmp/site-a-repl.key
# Extract the certificate authority used to validate the site-A endpoint.
kc site-a -n "$NS" get secret pg-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > /tmp/site-a-ca.crt
# Create or update the client TLS Secret in site B from the temporary certificate files.
kc site-b -n "$NS" create secret tls site-a-replication --cert=/tmp/site-a-repl.crt --key=/tmp/site-a-repl.key \
  --dry-run=client -o yaml | kc site-b apply -f - >/dev/null
# Create or update the CA Secret in site B for upstream certificate verification.
kc site-b -n "$NS" create secret generic site-a-ca --from-file=ca.crt=/tmp/site-a-ca.crt \
  --dry-run=client -o yaml | kc site-b apply -f - >/dev/null
# Remove the temporary certificate and private-key files after transfer.
rm -f /tmp/site-a-repl.crt /tmp/site-a-repl.key /tmp/site-a-ca.crt

# Read the Docker network address assigned to the site-A k3d server.
SITE_A_IP="$(docker inspect -f "{{(index .NetworkSettings.Networks \"$NETWORK_NAME\").IPAddress}}" k3d-site-a-server-0)"
# Apply an EndpointSlice in site B that points the upstream service at site A.
kc site-b apply -f - >/dev/null <<YAML
# Identify the Kubernetes API type for an EndpointSlice resource.
apiVersion: discovery.k8s.io/v1
# Create an EndpointSlice to provide endpoints for a Service.
kind: EndpointSlice
# Give this endpoint slice its namespace, name and owning service label.
metadata:
  name: site-a-pg
  namespace: $NS
  labels:
    kubernetes.io/service-name: site-a-pg
# Use IPv4 addresses for the endpoint.
addressType: IPv4
# Define the PostgreSQL port exposed by the site-A NodePort.
ports:
  - name: postgres
    port: 30432
    protocol: TCP
# Point the site-B service endpoint at the Docker IP of site A.
endpoints:
  - addresses: ["$SITE_A_IP"]
# End of the YAML document piped to kubectl.
YAML

# Announce and deploy the site-B replica configuration.
log "Deploying site B (replica)"
# Render and apply the site-B Kustomize overlay.
kc site-b apply -k "$ROOT_DIR/deploy/site-b" >/dev/null
# Wait until the site-B PostgreSQL replica reports Ready.
wait_for_pg site-b

# Wait for the app Deployment rollout in each site.
for site in "${SITES[@]}"; do
  # Continue only when all desired app pods are ready.
  kc "$site" -n "$NS" rollout status deploy/hybrid-app --timeout=300s
done

# Announce startup of the WAF and HAProxy edge containers.
log "Starting edge layer (ModSecurity WAF + HAProxy)"
# Start the Compose edge stack in the background.
docker compose -f "$ROOT_DIR/edge/docker-compose.yml" up -d

# Announce the bounded wait for HTTP traffic to become available.
log "Waiting for the edge to serve traffic"
# Poll up to sixty times, pausing two seconds between attempts.
for _ in $(seq 1 60); do
  # Stop polling as soon as the root endpoint responds successfully.
  curl -fs "$EDGE_URL/" >/dev/null 2>&1 && break
  # Wait before the next readiness request.
  sleep 2
done
# Verify that the edge is serving traffic and fail with a clear message otherwise.
curl -fs "$EDGE_URL/" || fail "edge is not serving traffic"
# Print a blank line after the JSON response.
echo
# Summarize the application and HAProxy statistics URLs for the operator.
ok "Platform is up: app via WAF on $EDGE_URL, HAProxy stats on http://localhost:8404/stats"
