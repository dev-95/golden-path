#!/usr/bin/env bash
# Install the pinned test tools into .tools/, inside the repo. Nothing system-wide changes.
# Skips the work when .tools/ already matches versions.env.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=../versions.env
source versions.env

stamp="kubeconform=$KUBECONFORM_VERSION unittest=$HELM_UNITTEST_VERSION pytest=$PYTEST_VERSION"
if [[ -f .tools/stamp && $(<.tools/stamp) == "$stamp" ]]; then
  exit 0
fi

echo "Installing test tools into .tools/ ($stamp)"
rm -rf .tools
mkdir -p .tools/bin .tools/helm-plugins/unittest

fetch() { # fetch URL SHA256 FILE
  curl -fsSL "$1" -o "$3"
  echo "$2  $3" | sha256sum --check --quiet
}

fetch "https://github.com/yannh/kubeconform/releases/download/v$KUBECONFORM_VERSION/kubeconform-linux-amd64.tar.gz" \
  "$KUBECONFORM_SHA256" .tools/kubeconform.tgz
tar -xzf .tools/kubeconform.tgz -C .tools/bin kubeconform

# Unpacked directly because the release archive already holds the binary, and
# "helm plugin install" from Git cannot verify it on Helm 4.
fetch "https://github.com/helm-unittest/helm-unittest/releases/download/v$HELM_UNITTEST_VERSION/helm-unittest-linux-amd64-$HELM_UNITTEST_VERSION.tgz" \
  "$HELM_UNITTEST_SHA256" .tools/unittest.tgz
tar -xzf .tools/unittest.tgz -C .tools/helm-plugins/unittest
rm .tools/*.tgz

python3 -m venv .tools/venv
.tools/venv/bin/pip install --quiet --disable-pip-version-check "pytest==$PYTEST_VERSION"

echo "$stamp" >.tools/stamp
