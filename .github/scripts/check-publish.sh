#!/usr/bin/env bash
set -euo pipefail

source .github/scripts/release-versions.sh
package_dir=$1
version=$(package_version < "$package_dir/pubspec.yaml")
log=$(mktemp)
trap 'rm -f "$log"' EXIT

status=0
dart pub publish --dry-run --directory="$package_dir" > "$log" 2>&1 || status=$?
cat "$log"
if [[ "$status" == 0 ]]; then
  exit 0
fi

# Keep every pub validation except the single warning for optional release notes.
if [[ "$status" == 65 ]] &&
  grep -Eq '^Package has 1 warning( and [0-9]+ hints?)?\.$' "$log" &&
  { grep -Fq "CHANGELOG.md doesn't mention current version ($version)." "$log" ||
    grep -Fq 'Please add a `CHANGELOG.md` to your package.' "$log"; }; then
  exit 0
fi
exit "$status"
