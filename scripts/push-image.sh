#!/usr/bin/env bash
# Push an image, retrying when the registry fails. GHCR sometimes answers "unknown blob" after
# every layer was uploaded. Pushing again is safe: the tag is a commit, so the image is the same,
# and layers that already arrived are skipped.
set -uo pipefail

image=${1:?Usage: push-image.sh IMAGE}
attempts=4
delay=${PUSH_RETRY_DELAY:-10}

for ((attempt = 1; attempt <= attempts; attempt++)); do
  docker push "$image" && exit 0
  echo "Push attempt $attempt of $attempts failed" >&2
  if ((attempt < attempts)); then
    sleep "$delay"
    delay=$((delay * 2))
  fi
done
exit 1
