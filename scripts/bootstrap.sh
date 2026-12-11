#!/usr/bin/env bash
# Install Argo CD, then hand the cluster over to the root app. Safe to re-run.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Always name the context. Never rely on the current one, which may be a cloud cluster.
context=k3d-golden-path
kubectl=(kubectl --context "$context")

# The chart version has one home: the Application that Argo CD later uses to manage itself.
chart_version=$(awk '$1 == "chart:" { found = 1 } found && $1 == "targetRevision:" { print $2; exit }' \
  platform/argocd/application.yaml)
if [[ ! $chart_version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Could not read the argo-cd chart version from platform/argocd/application.yaml" >&2
  exit 1
fi

if ! "${kubectl[@]}" get nodes >/dev/null; then
  echo "Cannot reach $context. Run 'make cluster-up' first." >&2
  exit 1
fi

echo "Installing Argo CD (chart $chart_version)..."
# --force-conflicts lets a re-run succeed after Argo CD has taken ownership of these fields.
helm upgrade --install argocd argo-cd \
  --repo https://argoproj.github.io/argo-helm \
  --version "$chart_version" \
  --kube-context "$context" \
  --namespace argocd --create-namespace \
  --values platform/argocd/values.yaml \
  --force-conflicts \
  --wait --timeout 5m >/dev/null

"${kubectl[@]}" -n argocd get pods
"${kubectl[@]}" apply -f platform/root-app.yaml

cat <<EOF

Argo CD is ready. To open the UI:

  1. kubectl --context $context -n argocd port-forward svc/argocd-server 8443:443
  2. Open https://localhost:8443 (self-signed certificate, so expect a browser warning)
  3. Log in as "admin". This prints the initial password to your terminal:
     kubectl --context $context -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo

Root app status:

  kubectl --context $context -n argocd get applications
EOF
