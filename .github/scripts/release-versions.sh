#!/usr/bin/env bash
set -euo pipefail

package_version() {
  local version
  version=$(awk '/^version:/ { sub(/\r$/, ""); print $2 }')
  case "$version" in
    \"*\") version=${version#\"}; version=${version%\"} ;;
    \'*\') version=${version#\'}; version=${version%\'} ;;
  esac
  if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?(\+[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$ ]]; then
    echo "Invalid package version: $version" >&2
    return 1
  fi
  printf '%s\n' "$version"
}

release_notes() {
  local package=$1 version=$2 changelog notes=
  changelog="packages/$package/CHANGELOG.md"
  if [[ -f "$changelog" ]]; then
    notes=$(awk -v version="$version" '
      /^## / {
        if (found) exit
        heading = $2
        sub(/\r$/, "", heading)
        sub(/^\[/, "", heading)
        sub(/\]$/, "", heading)
        sub(/^v/, "", heading)
        found = (heading == version)
        next
      }
      found && (body || NF) { body = 1; print }
    ' "$changelog")
  fi
  if [[ -n "${notes//[[:space:]]/}" ]]; then
    printf '%s\n' "$notes"
  else
    printf 'Release %s v%s.\n' "$package" "$version"
  fi
}

libghostty_hash_version() {
  git show "$1:packages/libghostty/lib/src/hook/asset_hashes.dart" |
    sed -n "s/^const releaseTag = 'libghostty-v\([^']*\)';$/\1/p"
}

release_inputs_match() {
  git diff --quiet "$1" "$2" -- packages .github .gitignore pubspec.yaml pubspec.lock analysis_options.yaml all_lint_rules.yaml
}

release_base_is_ready() {
  local base=$1 candidate=$2 active recorded next
  active=$(git show "$base:packages/libghostty/pubspec.yaml" | package_version) || return 1
  recorded=$(libghostty_hash_version "$base") || return 1
  if [[ "$active" == "$recorded" ]] || release_inputs_match "$base" "$candidate"; then
    return 0
  fi
  next=$(git show "$candidate:packages/libghostty/pubspec.yaml" | package_version) || return 1
  [[ "$next" == "$recorded" ]]
}

require_same_release_inputs() {
  local signal=$1 parent=$2
  if git merge-base --is-ancestor "$signal" "$parent" && release_inputs_match "$signal" "$parent"; then
    return
  fi
  echo "Release inputs at $parent differ from the signal commit $signal. Publication stopped." >&2
  return 1
}

if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then
  return
fi

before=$1
if [[ "$before" =~ ^0+$ ]]; then
  exit 0
fi

restoring_libghostty=false
for package in libghostty flterm; do
  pubspec="packages/$package/pubspec.yaml"
  previous=$(git show "$before:$pubspec" | package_version)
  current=$(package_version < "$pubspec")
  if [[ "$previous" == "$current" ]]; then
    continue
  fi
  if [[ "$package" == libghostty && "$current" == "$(libghostty_hash_version "$before")" ]]; then
    restoring_libghostty=true
    continue
  fi
  if [[ "$restoring_libghostty" == true ]] && git show-ref --verify --quiet "refs/tags/$package-v$current"; then
    continue
  fi
  printf '%s=%s\n' "$package" "$current"
done
