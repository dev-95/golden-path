#!/usr/bin/env bash
# Scaffold a new app: apps/<app>/values.yaml and envs/{dev,stage,prod}/<app>.yaml.
# It only writes files. See docs/onboarding.md for the rest of the steps.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

die() { echo "$*" >&2; exit 1; }

app=${1:-} team=${2:-}
[[ -n $app && -n $team ]] || die "Usage: make onboard APP=<app> TEAM=<team>"
# The app name becomes a Service name, so it must start with a letter. 40 characters leaves room
# for the suffixes Kubernetes and Argo CD add.
[[ $app =~ ^[a-z]([a-z0-9-]{0,38}[a-z0-9])?$ ]] ||
  die "Invalid app name '$app'. Use up to 40 lowercase letters, digits and dashes, starting with a letter."
# Same rule as values.schema.json.
[[ $team =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]] ||
  die "Invalid team name '$team'. Use up to 63 lowercase letters, digits and dashes."

# Check everything first, so a refusal never leaves half an app behind.
for path in "apps/$app" envs/{dev,stage,prod}/"$app.yaml"; do
  [[ ! -e $path ]] || die "$path already exists. Nothing was changed."
done

mkdir -p "apps/$app"
cat >"apps/$app/values.yaml" <<EOF
team: "$team"
image:
  repository: ghcr.io/dev-95/$app
EOF

for env in dev stage prod; do
  # Argo CD skips an environment while its tag is "not-built" (platform/appsets/apps.yaml).
  {
    echo "image:"
    echo '  tag: "not-built"'
    if [[ $env == prod ]]; then
      echo "replicas: 2"
    fi
    echo "ingress:"
    echo "  enabled: true"
    echo "  host: $app.$env.localhost"
  } >"envs/$env/$app.yaml"
done

cat <<EOF
Created:
  apps/$app/values.yaml
  envs/dev/$app.yaml
  envs/stage/$app.yaml
  envs/prod/$app.yaml

Next:
  1. Add your code and a Dockerfile to apps/$app/. It must listen on port 8080 and answer /healthz.
  2. Run make test.
  3. Open one pull request with apps/$app/ and envs/. Merging it builds the image and deploys dev.

Leave the "not-built" tags alone: the build sets dev, and make promote sets stage and prod.
Full guide: docs/onboarding.md
EOF
