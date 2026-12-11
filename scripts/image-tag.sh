#!/usr/bin/env bash
# Read or change the image tag in an envs/<env>/<app>.yaml file, leaving the rest alone.
#   image-tag.sh get FILE
#   image-tag.sh set FILE TAG
set -euo pipefail

usage() { echo "Usage: image-tag.sh get FILE | set FILE TAG" >&2; exit 2; }
[[ $# -ge 2 ]] || usage
action=$1 file=$2

[[ -f $file ]] || { echo "$file does not exist" >&2; exit 1; }
# The tag must be the one line '  tag: "<value>"' so that edits stay one-line diffs.
if [[ $(grep -cE '^  tag: "[^"]+"$' "$file") != 1 ]]; then
  echo "$file must contain exactly one line of the form:   tag: \"<value>\"" >&2
  exit 1
fi

case $action in
  get)
    sed -nE 's/^  tag: "([^"]+)"$/\1/p' "$file"
    ;;
  set)
    tag=${3:-}
    if [[ ! $tag =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ || $tag == latest ]]; then
      echo "Invalid image tag: '$tag'" >&2
      exit 1
    fi
    sed -i -E "s/^  tag: \"[^\"]+\"$/  tag: \"$tag\"/" "$file"
    ;;
  *) usage ;;
esac
