#!/usr/bin/env bash
# Render every app for every environment into .build/<env>/<app>.yaml, using the
# same files and precedence as platform/appsets/apps.yaml. Arguments go to helm template.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
rm -rf .build

shopt -s nullglob
for env_file in envs/*/*.yaml; do
  env=$(basename "$(dirname "$env_file")")
  app=$(basename "$env_file" .yaml)
  if [[ ! -f apps/$app/values.yaml ]]; then
    echo "$env_file has no matching apps/$app/values.yaml" >&2
    exit 1
  fi
  mkdir -p ".build/$env"
  helm template "$app" charts/golden-path --namespace "$env" \
    --values "apps/$app/values.yaml" --values "$env_file" --set "env=$env" "$@" \
    >".build/$env/$app.yaml"
  echo "rendered .build/$env/$app.yaml"
done
