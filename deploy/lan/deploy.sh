#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/../.."

# Use K3s's local containerd image store rather than publishing registry images.
sudo -v
sudo docker build -t feedhanjum-backend:lan back-end
sudo docker build -t feedhanjum-frontend:lan front-end
sudo docker save feedhanjum-backend:lan feedhanjum-frontend:lan |
  sudo k3s ctr images import -

sudo k3s kubectl apply -f deploy/lan/namespace.yaml
app_secret=$(sudo k3s kubectl -n feedhanjum get secret app-secrets --ignore-not-found -o name)
if [[ -z "$app_secret" ]]; then
  vapid=$(sudo docker run --rm node:26.14.0-bookworm-slim node -e '
    const key = require("node:crypto").createECDH("prime256v1");
    console.log(key.generateKeys().toString("base64url"), key.getPrivateKey().toString("base64url"));
  ')
  read -r vapid_public vapid_private <<< "$vapid"
  mysql_password=$(openssl rand -hex 24)
  printf 'MYSQL_PASSWORD=%s\nVAPID_PUBLIC_KEY=%s\nVAPID_PRIVATE_KEY=%s\n' \
    "$mysql_password" "$vapid_public" "$vapid_private" |
    sudo k3s kubectl -n feedhanjum create secret generic app-secrets --from-env-file=/dev/stdin
fi

root_secret=$(sudo k3s kubectl -n feedhanjum get secret mysql-root --ignore-not-found -o name)
if [[ -z "$root_secret" ]]; then
  mysql_root_password=$(openssl rand -hex 24)
  printf 'MYSQL_ROOT_PASSWORD=%s\n' "$mysql_root_password" |
    sudo k3s kubectl -n feedhanjum create secret generic mysql-root --from-env-file=/dev/stdin
fi

sudo k3s kubectl apply -k deploy/lan
sudo k3s kubectl -n feedhanjum rollout restart deployment/backend deployment/frontend
sudo k3s kubectl -n feedhanjum rollout status deployment/mysql --timeout=300s
sudo k3s kubectl -n feedhanjum rollout status deployment/backend --timeout=300s
sudo k3s kubectl -n feedhanjum rollout status deployment/frontend --timeout=180s
