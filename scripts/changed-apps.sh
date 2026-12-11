#!/usr/bin/env bash
# Print a JSON list of apps whose image needs building at HEAD.
#
# An app's dev tag is the commit its image was built from, so an app needs a build
# when apps/<app>/ differs between that commit and HEAD. Comparing with the deployed
# commit, not the previous push, means a failed or skipped run is picked up next time.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

apps=()
for dockerfile in apps/*/Dockerfile; do
  app=$(basename "$(dirname "$dockerfile")")
  [[ -f envs/dev/$app.yaml ]] || continue
  tag=$(scripts/image-tag.sh get "envs/dev/$app.yaml")
  # A tag that is not a known commit (a new app, or the old 0.1.0) always builds.
  if [[ $tag =~ ^[0-9a-f]{40}$ ]] && git cat-file -e "$tag^{commit}" 2>/dev/null &&
    git diff --quiet "$tag" HEAD -- "apps/$app"; then
    continue
  fi
  apps+=("\"$app\"")
done

(IFS=,; echo "[${apps[*]-}]")
