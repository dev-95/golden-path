#!/usr/bin/env bash
# Run every policy against every rendered app in .build/ (see scripts/render.sh).
# Any violation fails, including while the policies are in Audit mode.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

shopt -s nullglob
# Name the files. Given the directory, kyverno 1.20 finds the test files in policies/tests/,
# skips the whole directory, applies nothing and still exits 0.
policies=(policies/*.yaml)
manifests=(.build/*/*.yaml)
if ((${#policies[@]} == 0 || ${#manifests[@]} == 0)); then
  echo "Nothing to check: ${#policies[@]} policies, ${#manifests[@]} rendered manifests" >&2
  exit 1
fi

failed=0
for manifest in "${manifests[@]}"; do
  output=$(kyverno apply "${policies[@]}" --resource "$manifest" 2>&1)
  status=$?
  # kyverno also skips a policy file it cannot parse, so check that all of them were used.
  if [[ $output != *"Applying ${#policies[@]} policy rule(s)"* ]]; then
    echo "FAIL $manifest: expected ${#policies[@]} policies to be applied" >&2
    echo "$output" >&2
    failed=1
  elif ((status != 0)); then
    echo "FAIL $manifest" >&2
    grep -v '^$' <<<"$output" >&2
    failed=1
  else
    echo "ok   $manifest (${#policies[@]} policies)"
  fi
done
exit "$failed"
