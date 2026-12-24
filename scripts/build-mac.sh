#!/bin/sh
# Build bawl for a Mac with an M-series chip, on Linux: blood-out/bawl-mac (macOS 15 or later).
#
#   scripts/build-mac.sh [-o FILE]
#
# Blood compiles for macOS anywhere; Apple's headers, link stubs and the signature come from Zig's `cc`
# (pip install ziglang, or ZIG=FILE). On the Mac itself no script is needed: blood build -o bawl.
set -eu
cd "$(dirname "$0")/.."
PATH="$HOME/.blood/bin:$PATH"; export PATH
out=blood-out/bawl-mac
[ "${1:-}" != -o ] || out=$2
if [ -z "${ZIG:-}" ]; then ZIG="python3 -m ziglang"; fi
export ZIG
$ZIG version >/dev/null 2>&1 || { echo "build-mac.sh: no Zig: pip install ziglang, or ZIG=/path/to/zig" >&2; exit 1; }
scripts/build.sh --gen
mkdir -p "$(dirname "$out")"
BLOOD_CC=$PWD/scripts/mac-cc.sh blood ${BLOOD_DB:+--db "$BLOOD_DB"} build --target aarch64-apple-darwin -o "$out"
wc -c "$out"
