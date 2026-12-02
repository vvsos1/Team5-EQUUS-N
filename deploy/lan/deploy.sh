#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID != 0 ]]; then
  exec sudo bash "$0" "$@"
fi
exec 9>/run/lock/feedhanjum-deploy.lock
flock -n 9 || { echo "Another Feedhanjum deployment is in progress" >&2; exit 1; }

cd "$(dirname "$0")/../.."

# Build local images and import them into K3s's containerd.
docker build -t feedhanjum-backend:lan back-end
docker build -t feedhanjum-frontend:lan front-end
docker save feedhanjum-backend:lan feedhanjum-frontend:lan |
  k3s ctr images import -

k3s kubectl apply -f deploy/lan/namespace.yaml
kubectl=(k3s kubectl -n feedhanjum)
app_secret=$("${kubectl[@]}" get secret app-secrets --ignore-not-found -o name)
if [[ -z "$app_secret" ]]; then
  vapid=$(docker run --rm node:26.14.0-bookworm-slim node -e '
    const key = require("node:crypto").createECDH("prime256v1");
    console.log(key.generateKeys().toString("base64url"), key.getPrivateKey().toString("base64url"));
  ')
  read -r vapid_public vapid_private <<< "$vapid"
  printf 'VAPID_PUBLIC_KEY=%s\nVAPID_PRIVATE_KEY=%s\n' "$vapid_public" "$vapid_private" |
    "${kubectl[@]}" create secret generic app-secrets --from-env-file=/dev/stdin
fi

database_secret=$("${kubectl[@]}" get secret postgres-credentials --ignore-not-found -o name)
if [[ -z "$database_secret" ]]; then
  postgres_admin_password=$(openssl rand -hex 24)
  app_db_password=$(openssl rand -hex 24)
  printf 'POSTGRES_ADMIN_PASSWORD=%s\nAPP_DB_PASSWORD=%s\n' "$postgres_admin_password" "$app_db_password" |
    "${kubectl[@]}" create secret generic postgres-credentials --from-env-file=/dev/stdin
fi

grafana_secret=$("${kubectl[@]}" get secret grafana-credentials --ignore-not-found -o name)
if [[ -z "$grafana_secret" ]]; then
  grafana_admin_password=$(openssl rand -hex 24)
  printf 'admin-password=%s\n' "$grafana_admin_password" |
    "${kubectl[@]}" create secret generic grafana-credentials --from-env-file=/dev/stdin
fi

"${kubectl[@]}" apply -k deploy/lan/data
"${kubectl[@]}" apply -k deploy/lan/observability
"${kubectl[@]}" apply -k deploy/lan/runtime
"${kubectl[@]}" rollout status deployment/postgres --timeout=300s
"${kubectl[@]}" rollout status deployment/pgbouncer --timeout=180s
"${kubectl[@]}" delete job feedhanjum-schema-manual --ignore-not-found
schema_job=$("${kubectl[@]}" create -k deploy/lan -l feedhanjum-deploy-phase=schema -o name)
if ! "${kubectl[@]}" wait --for=condition=complete "$schema_job" --timeout=210s; then
  "${kubectl[@]}" logs "$schema_job" --all-containers --tail=100 || true
  exit 1
fi

# Retire every pre-upgrade API pod before starting the scheduler on a separate pod.
previous_backends=$("${kubectl[@]}" get pods -l app=backend -o name)
"${kubectl[@]}" apply -k deploy/lan -l feedhanjum-deploy-phase=web
"${kubectl[@]}" rollout restart deployment/backend deployment/frontend
"${kubectl[@]}" rollout status deployment/backend --timeout=300s
"${kubectl[@]}" rollout status deployment/frontend --timeout=180s
while IFS= read -r pod; do
  if [[ -n "$pod" && -n "$("${kubectl[@]}" get "$pod" --ignore-not-found -o name)" ]]; then
    "${kubectl[@]}" wait --for=delete "$pod" --timeout=70s
  fi
done <<< "$previous_backends"
"${kubectl[@]}" apply -k deploy/lan -l feedhanjum-deploy-phase=worker
"${kubectl[@]}" rollout restart deployment/backend-worker
for deployment in backend-worker otel-collector loki mimir tempo grafana; do
  "${kubectl[@]}" rollout status "deployment/$deployment" --timeout=300s
done
