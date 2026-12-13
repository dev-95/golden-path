#!/usr/bin/env bash
# Open a PR that copies an app's image tag from one environment to the next.
# Works from origin/main in a temporary worktree, so your checkout is not touched.
# It never merges: a person reviews and merges the PR. See docs/promotion.md.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
scripts=$PWD/scripts

die() { echo "$*" >&2; exit 1; }

app=${1:-} from=${2:-} to=${3:-}
[[ -n $app && -n $from && -n $to ]] || die "Usage: make promote APP=<app> FROM=dev TO=stage"
[[ $app =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]] || die "Invalid app name: $app"
case "$from-$to" in
  dev-stage | stage-prod) ;;
  *) die "Cannot promote from $from to $to. Allowed: dev to stage, stage to prod." ;;
esac
gh auth status >/dev/null 2>&1 || die "gh is not logged in. Run: gh auth login"

git fetch --quiet origin main
tmp=$(mktemp -d)
trap 'git worktree remove --force "$tmp/repo" 2>/dev/null || true; rmdir "$tmp" 2>/dev/null || true' EXIT
git worktree add --quiet --detach "$tmp/repo" origin/main
cd "$tmp/repo"

target=envs/$to/$app.yaml
new=$("$scripts/image-tag.sh" get "envs/$from/$app.yaml")
old=$("$scripts/image-tag.sh" get "$target")
[[ $new != not-built ]] || die "$app has no image in $from yet. Wait for the build-image workflow."
[[ $new != "$old" ]] || die "$app in $to already runs $new. Nothing to promote."

branch=promote/$app-$to-${new:0:12}
if [[ -n $(git ls-remote --heads origin "$branch") ]]; then
  die "Branch $branch already exists on GitHub. Use its PR, or delete the branch and retry."
fi

"$scripts/image-tag.sh" set "$target" "$new"
git commit --quiet --message "promote($app): $to to ${new:0:12}" \
  --message "Copy the image tag from $from to $to.
Old: $old
New: $new" -- "$target"
git push --quiet origin "HEAD:refs/heads/$branch"

gh pr create --base main --head "$branch" \
  --title "promote($app): $to to ${new:0:12}" \
  --body "Promotes \`$app\` from **$from** to **$to**.

| | Image tag |
|---|---|
| Now in $to | \`$old\` |
| After merge | \`$new\` |

Before approving, check that \`$app-$from\` is Synced and Healthy in Argo CD.
Merging deploys to $to. To roll back, revert the promotion commit (see docs/promotion.md)."
