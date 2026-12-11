#!/usr/bin/env bash
# Build an app image and import it into the k3d cluster, using the repository and
# tag that dev deploys. A stand-in until CI pushes images to GHCR in M3.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

app=${1:-}
if [[ -z $app || ! -f apps/$app/Dockerfile || ! -f envs/dev/$app.yaml ]]; then
  echo "Usage: make load-image APP=<app>  (needs apps/<app>/Dockerfile and envs/dev/<app>.yaml)" >&2
  exit 1
fi

image=$(helm template "$app" charts/golden-path --show-only templates/deployment.yaml \
  --values "apps/$app/values.yaml" --values "envs/dev/$app.yaml" --set env=dev |
  awk '$1 == "image:" { gsub(/"/, "", $2); print $2; exit }')

docker build --build-arg "VERSION=${image##*:}" --tag "$image" "apps/$app"
k3d image import "$image" --cluster golden-path
