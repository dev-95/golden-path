#!/usr/bin/env bash
# Create the local k3d cluster, or start it if it already exists.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=../versions.env
source versions.env

if k3d cluster get golden-path >/dev/null 2>&1; then
  echo "Cluster golden-path already exists, making sure it is running."
  k3d cluster start golden-path --wait
else
  # Ports bind to localhost only. The current kubectl context is left alone, so
  # a context pointing at another cluster is not silently replaced.
  k3d cluster create golden-path \
    --image "$K3S_IMAGE" \
    --servers 1 \
    --agents 2 \
    --port "127.0.0.1:8080:80@loadbalancer" \
    --api-port 127.0.0.1:6550 \
    --kubeconfig-switch-context=false \
    --wait --timeout 180s
fi

kubectl --context k3d-golden-path wait node --all --for=condition=Ready --timeout=120s
kubectl --context k3d-golden-path get nodes
