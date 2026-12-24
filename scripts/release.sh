#!/bin/sh
# Build a release the way the Release workflow does, so anyone can compare checksums:
#   git checkout v0.7.0 && scripts/release.sh          (or ./dev arch ./dev release: in a container)
# The bytes depend on the source, on the Blood that package.blood pins, and on clang and musl. The workflow
# takes those two from the Arch Linux packages of ARCH_DATE, below; `tests/arch.sh --release` does the same.
# Output: blood-out/release/{bawl-linux-x86_64,SHA256SUMS}
set -eu
cd "$(dirname "$0")/.."
[ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || { echo "release.sh: builds on Linux x86_64 only" >&2; exit 2; }
[ -z "$(git status --porcelain --untracked-files=no 2>/dev/null)" ] ||
  echo "release.sh: warning: uncommitted changes; these bytes will not match the release" >&2
mkdir -p blood-out/release
scripts/build.sh -o blood-out/release/bawl-linux-x86_64
cd blood-out/release
sha256sum bawl-linux-x86_64 >SHA256SUMS
cat SHA256SUMS
