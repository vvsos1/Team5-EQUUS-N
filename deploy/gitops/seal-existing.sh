#!/usr/bin/env bash
set -euo pipefail

if (( EUID != 0 )); then
  exec sudo -- bash "$0" "$@"
fi

umask 077
work_dir=$(mktemp -d)
trap 'rm -rf -- "$work_dir"' EXIT

version=0.41.2
archive="kubeseal-${version}-linux-amd64.tar.gz"
curl -fsSL --retry 3 "https://github.com/bitnami/sealed-secrets/releases/download/v${version}/${archive}" -o "$work_dir/$archive"
(
  cd "$work_dir"
  printf '%s  %s\n' '666b5db6788ad1dedb56e2d97064e1cc3779aa77bbd6f4b56b62beeb1941ed79' "$archive" | sha256sum --check >&2
  tar -xzf "$archive" kubeseal
)

kubeseal=("$work_dir/kubeseal" --kubeconfig /etc/rancher/k3s/k3s.yaml)
names=(app-secrets postgres-credentials grafana-credentials)
for name in "${names[@]}"; do
  k3s kubectl -n feedhanjum get secret "$name" -o json |
    python3 -c '
import json
import sys

secret = json.load(sys.stdin)
source = secret["metadata"]
metadata = {key: source[key] for key in ("name", "namespace")}
metadata["annotations"] = {
    "sealedsecrets.bitnami.com/managed": "true",
    "sealedsecrets.bitnami.com/skip-set-owner-references": "true",
}
json.dump({
    "apiVersion": "v1",
    "kind": "Secret",
    "metadata": metadata,
    "type": secret["type"],
    "data": secret["data"],
}, sys.stdout)
' |
    "${kubeseal[@]}" --scope strict --format yaml > "$work_dir/$name.yaml"
  "${kubeseal[@]}" --validate < "$work_dir/$name.yaml" >&2
done

tar -C "$work_dir" -cf - "${names[@]/%/.yaml}"
