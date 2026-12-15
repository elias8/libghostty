#!/usr/bin/env bash
set -euo pipefail

targets=.github/native-targets.json
expected=$(jq -er '.[] | "libghostty-\(.target).\(.ext)"' "$targets" | LC_ALL=C sort)
if [[ $# == 1 ]]; then
  cd "$1"
  diff -u <(printf '%s\n' "$expected") <(printf '%s\n' libghostty-* | LC_ALL=C sort)
  for asset in libghostty-*; do
    [[ -f "$asset" && -s "$asset" && ! -L "$asset" ]]
  done
else
  tag=$1
  hashes=$2
  grep -Fxq "const releaseTag = '$tag';" "$hashes"
  entries=$(sed -nE "s/^  '([^']+)': '([0-9a-f]{64})',$/\1 sha256:\2/p" "$hashes" | LC_ALL=C sort)
  diff -u <(printf '%s\n' "$expected") <(printf '%s\n' "$entries" | cut -d' ' -f1)
  id=$(gh release view "$tag" --json databaseId --jq .databaseId)
  gh api "repos/$GITHUB_REPOSITORY/releases/$id/assets" --paginate |
    jq -r '.[] | select(.name | startswith("libghostty-")) | "\(.name) \(.digest)"' |
    LC_ALL=C sort | diff -u <(printf '%s\n' "$entries") -
fi
