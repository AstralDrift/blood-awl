#!/bin/sh
# Keeps bawl on the newest release of Blood. package.blood pins the version; nothing else names it.
#
#   scripts/blood-latest.sh --check    says whether there is a newer one; exit 1 when there is
#   scripts/blood-latest.sh            moves to it: the pin, and the copy of its TLS package (./dev blood)
#
# Then ./dev verify --all, and tests/push_check.sh --install, so that the hook has the new compiler too.
# .github/workflows/blood.yml runs both several times a day.
set -eu
cd "$(dirname "$0")/.."
repo=https://github.com/anomalyco/blood
have=$(sed -n 's/^ *toolchain: "\([0-9.]*\)"$/\1/p' package.blood)
tags=$(git ls-remote --tags "$repo" 'v*') || { echo "blood-latest: cannot read the releases of $repo" >&2; exit 2; }
new=$(echo "$tags" | sed -n 's#.*refs/tags/v\([0-9]*\.[0-9]*\.[0-9]*\)$#\1#p' | sort -V | tail -n 1)
[ -n "$have" ] && [ -n "$new" ] || { echo "blood-latest: no version in package.blood, or no release found" >&2; exit 2; }
if [ "$(printf '%s\n%s\n' "$have" "$new" | sort -V | tail -n 1)" = "$have" ]; then
  echo "Blood $have is the newest release"
  exit 0
fi
echo "Blood $new is out; package.blood pins $have"
[ "${1:-}" != --check ] || exit 1

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
git -c advice.detachedHead=false clone -q --depth 1 --branch "v$new" "$repo" "$T/blood"
scripts/xtls-vendor.sh "$T/blood"
sed -i "s/^\( *toolchain: \)\"$have\"\$/\1\"$new\"/" package.blood
if command -v blood >/dev/null; then (cd / && blood toolchain install "$new"); fi
echo "moved to Blood $new. What changed: $repo/releases/tag/v$new"
