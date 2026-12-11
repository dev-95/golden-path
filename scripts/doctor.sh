#!/usr/bin/env bash
# Check that every required tool is installed at the version pinned in versions.env.
# Install hints target Ubuntu on amd64. Exits 1 if anything is missing or off-version.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=../versions.env
source versions.env

problems=0

# check NAME WANTED MATCH HINT COMMAND...
# MATCH is how much of the version must agree: "major" or "minor" (major.minor).
check() {
  local name=$1 want=$2 match=$3 hint=$4
  shift 4
  local output found="" want_key found_key

  if command -v "$1" >/dev/null 2>&1; then
    # A tool only counts as found if it reports a version. This catches the
    # Docker Desktop stub that is on PATH when WSL integration is off.
    output=$("$@" 2>/dev/null) || output=""
    if [[ $output =~ ([0-9]+\.[0-9]+(\.[0-9]+)?) ]]; then
      found=${BASH_REMATCH[1]}
    fi
  fi

  if [[ -z $found ]]; then
    printf '%-9s %-9s want %-8s\n          install: %s\n' "$name" MISSING "$want" "$hint"
    problems=$((problems + 1))
    return
  fi

  if [[ $match == major ]]; then
    want_key=${want%%.*} found_key=${found%%.*}
  else
    want_key=$(cut -d. -f1,2 <<<"$want") found_key=$(cut -d. -f1,2 <<<"$found")
  fi

  if [[ $found_key == "$want_key" ]]; then
    printf '%-9s %-9s found %s (pinned %s)\n' "$name" OK "$found" "$want"
  else
    printf '%-9s %-9s found %s, want %s\n          install: %s\n' "$name" MISMATCH "$found" "$want" "$hint"
    problems=$((problems + 1))
  fi
}

check docker "$DOCKER_VERSION" major \
  "Docker Desktop > Settings > Resources > WSL integration > enable this distro" \
  docker --version
check k3d "$K3D_VERSION" minor \
  "curl -fsSL https://raw.githubusercontent.com/k3d-io/k3d/v$K3D_VERSION/install.sh | TAG=v$K3D_VERSION bash" \
  k3d version
check kubectl "$KUBECTL_VERSION" minor \
  "curl -fsSL https://dl.k8s.io/release/v$KUBECTL_VERSION/bin/linux/amd64/kubectl -o /tmp/kubectl && sudo install -m 0755 /tmp/kubectl /usr/local/bin/kubectl" \
  kubectl version --client
check helm "$HELM_VERSION" minor \
  "curl -fsSL https://get.helm.sh/helm-v$HELM_VERSION-linux-amd64.tar.gz -o /tmp/helm.tar.gz && tar -xzf /tmp/helm.tar.gz -C /tmp linux-amd64/helm && sudo install -m 0755 /tmp/linux-amd64/helm /usr/local/bin/helm" \
  helm version --short
check argocd "$ARGOCD_VERSION" minor \
  "curl -fsSL https://github.com/argoproj/argo-cd/releases/download/v$ARGOCD_VERSION/argocd-linux-amd64 -o /tmp/argocd && sudo install -m 0755 /tmp/argocd /usr/local/bin/argocd" \
  argocd version --client --short
check kyverno "$KYVERNO_VERSION" minor \
  "curl -fsSL https://github.com/kyverno/kyverno/releases/download/v$KYVERNO_VERSION/kyverno-cli_v${KYVERNO_VERSION}_linux_x86_64.tar.gz -o /tmp/kyverno.tar.gz && tar -xzf /tmp/kyverno.tar.gz -C /tmp kyverno && sudo install -m 0755 /tmp/kyverno /usr/local/bin/kyverno" \
  kyverno version
check make "$MAKE_VERSION" minor \
  "sudo apt-get install -y make" \
  make --version
check yamllint "$YAMLLINT_VERSION" minor \
  "sudo apt-get install -y pipx && pipx install yamllint==$YAMLLINT_VERSION && pipx ensurepath" \
  yamllint --version
check gh "$GH_VERSION" major \
  "sudo apt-get install -y gh && gh auth login" \
  gh --version

echo
if ((problems > 0)); then
  echo "$problems tool(s) need attention."
  exit 1
fi
echo "All tools OK."
