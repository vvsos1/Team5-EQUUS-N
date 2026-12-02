#!/usr/bin/env bash
set -euo pipefail

if [[ $EUID != 0 ]]; then
  exec sudo bash "$0" "$@"
fi
cd "$(dirname "$0")"

tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

download() {
  local url=$1 sha=$2 target=$3
  curl --fail --silent --show-error --location --retry 3 "$url" -o "$target"
  printf '%s  %s\n' "$sha" "$target" | sha256sum --check --status
}

download https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.4/manifests/install.yaml \
  e26d1a14dac27b38af2929a6936954da00f00d4b9721acae37d2fd1c59b2f88d "$tmp/argocd.yaml"
download https://github.com/bitnami/sealed-secrets/releases/download/v0.41.2/controller.yaml \
  5973b18ef77ae91e464bac62542a12c48844a08da69d80e45a8fc7f0d67fe205 "$tmp/controller.yaml"

k3s kubectl create namespace argocd --dry-run=client -o yaml | k3s kubectl apply -f -
k3s kubectl apply --server-side -n argocd -f "$tmp/argocd.yaml"
k3s kubectl apply --server-side -f "$tmp/controller.yaml"
k3s kubectl rollout status -n kube-system deployment/sealed-secrets-controller --timeout=300s
k3s kubectl rollout status -n argocd deployment/argocd-server --timeout=300s
k3s kubectl rollout status -n argocd deployment/argocd-repo-server --timeout=300s
k3s kubectl rollout status -n argocd statefulset/argocd-application-controller --timeout=300s
k3s kubectl patch configmap -n argocd argocd-cm --type merge --patch-file sealed-secret-health.yaml
k3s kubectl apply -f project.yaml
