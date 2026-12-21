#!/usr/bin/env bash
#
# Regenerate flterm golden test images in a pinned Linux environment. Flutter
# comes from the container image, while Zig is installed into a reusable Docker
# volume the first time the script runs.
#
# Why a container: Skia text rasterization on Linux depends on the system
# libfreetype/libpng build, which differs across distros, security updates,
# and macOS hosts. Running `flutter test --update-goldens` directly on
# macOS or vanilla Linux produces slightly different anti-aliasing and
# breaks CI.
#
# Usage:
#   packages/flterm/tool/update_goldens.sh             # update all goldens
#   packages/flterm/tool/update_goldens.sh path/...    # update a subset
#
# Requires Docker. The image, Zig installation, and Pub cache are reused across
# runs. Run from anywhere inside the repo; the script resolves the workspace
# root from its own location.

set -euo pipefail

repo_root="$(cd "$(dirname "$0")/../../.." && pwd)"
readonly flutter_version='3.50.3'
readonly flutter_image="ghcr.io/gmeligio/flutter-linux:${flutter_version}"
readonly flutter_image_digest='sha256:4e04c0a5f25f85ef20ca3f675f06c0fc5c7efc0a57cc4211695bf26a2d5a190c'
readonly platform='linux/amd64'
readonly pub_cache='flterm-pub-cache'
readonly zig_cache='flterm-zig-cache'
readonly zig_version='0.17.0'
readonly zig_archive_sha256='1cbe9df9f27e6b78d14ccbca43b6703a404ef79ef1c463de901d7f088d4e2026'

if ! docker image inspect "$flutter_image" >/dev/null 2>&1; then
  docker pull --platform "$platform" "$flutter_image"
fi

if ! docker image inspect \
  --format '{{range .RepoDigests}}{{println .}}{{end}}' \
  "$flutter_image" \
  | grep -Fx "ghcr.io/gmeligio/flutter-linux@${flutter_image_digest}" \
    >/dev/null; then
  echo "Unexpected digest for $flutter_image" >&2
  exit 1
fi

if ! docker run --rm \
  --platform "$platform" \
  --entrypoint test \
  -v "$zig_cache:/zig" \
  "$flutter_image" \
  -x "/zig/zig-${zig_version}/zig"; then
  docker run --rm \
    --platform "$platform" \
    --user root \
    --entrypoint sh \
    -v "$zig_cache:/cache" \
    "$flutter_image" \
    -euc '
      version=$1
      archive=$(mktemp)
      staging=$(mktemp -d /cache/.zig-XXXXXXXX)
      cleanup() { rm -f "$archive"; rm -rf "$staging"; }
      trap cleanup EXIT
      curl --fail --location --silent --show-error \
        "https://ziglang.org/download/$version/zig-x86_64-linux-$version.tar.xz" \
        --output "$archive"
      printf "%s  %s\n" "$2" "$archive" | sha256sum --check --status
      tar -xJf "$archive" --strip-components=1 -C "$staging"
      test "$("$staging/zig" version)" = "$version"
      chmod 755 "$staging"
      mv -T "$staging" "/cache/zig-$version"
    ' sh "$zig_version" "$zig_archive_sha256"
fi

docker run --rm -i \
  --platform "$platform" \
  -v "$repo_root:/repo" \
  -v "$pub_cache:/home/flutter/.pub-cache" \
  -v "$zig_cache:/zig:ro" \
  -w /repo \
  "$flutter_image" \
  bash -c '
    set -euo pipefail
    export PATH="/zig/zig-$1:$PATH"
    shift
    flutter pub get
    cd packages/flterm
    flutter test --update-goldens --tags golden "$@"
  ' bash "$zig_version" "$@"
