#!/usr/bin/env bash
set -euo pipefail

source .github/scripts/release-versions.sh
hashes=packages/libghostty/lib/src/hook/asset_hashes.dart
git fetch --no-tags origin refs/heads/main:refs/remotes/origin/main
main=$(git rev-parse origin/main)

push_candidate() (
  set -e
  require_same_release_inputs "$signal" "$main"
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  export GIT_INDEX_FILE="$work/index"
  git read-tree "$main"
  git add -- "$hashes"
  tree=$(git write-tree)
  date=$(git show -s --format=%cI "$main")
  message=$(printf 'Release-Signal: %s\nFlterm-Version: %s\nRelease-Retry: %s' "$signal" "$flterm" "$retry")
  commit=$(GIT_AUTHOR_DATE="$date" GIT_COMMITTER_DATE="$date" \
    git -c user.name='github-actions[bot]' -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
      commit-tree "$tree" -p "$main" -m "chore(libghostty): record hashes for ${tag#libghostty-}" -m "$message")
  git push origin "$commit:refs/heads/release-check/$tag-$commit"
)

if [[ "$1" == prepare ]]; then
  tag=$2 signal=$GITHUB_SHA flterm=${3:-} retry=0
  push_candidate
  exit
fi

[[ "$1" == promote ]]
commit=$(git rev-parse HEAD)
parent=$(git rev-parse HEAD^)
branch=$GITHUB_REF_NAME
tag=${branch#release-check/}
tag=${tag%"-$commit"}
[[ "$branch" == "release-check/$tag-$commit" ]]
signal=$(git show -s --format='%(trailers:key=Release-Signal,valueonly)' HEAD)
flterm=$(git show -s --format='%(trailers:key=Flterm-Version,valueonly)' HEAD)
retry=$(git show -s --format='%(trailers:key=Release-Retry,valueonly)' HEAD)
require_same_release_inputs "$signal" "$parent"
git diff --quiet "$parent" HEAD -- . ":(exclude)$hashes"
bash .github/scripts/release-assets.sh "$tag" "$hashes"

tag_ref="refs/tags/$tag"
branch_ref="refs/heads/$branch"
tagged=$(git ls-remote --refs origin "$tag_ref" | cut -f1)
if [[ "$tagged" == "$commit" ]] && git merge-base --is-ancestor "$commit" "$main"; then
  exit 0
fi
[[ -z "$tagged" ]]
if [[ "$main" == "$parent" ]] &&
  git push --atomic origin "$commit:refs/heads/main" "$commit:$tag_ref" ":$branch_ref"; then
  exit 0
fi

git fetch --no-tags origin refs/heads/main:refs/remotes/origin/main
main=$(git rev-parse origin/main)
tagged=$(git ls-remote --refs origin "$tag_ref" | cut -f1)
if [[ "$tagged" == "$commit" ]] && git merge-base --is-ancestor "$commit" "$main"; then
  exit 0
fi
[[ -z "$tagged" && "$main" != "$parent" ]]
[[ "$retry" =~ ^[0-2]$ && "$retry" -lt 2 ]]
retry=$((retry + 1))
push_candidate
git push --force-with-lease="$branch_ref:$commit" origin ":$branch_ref"
