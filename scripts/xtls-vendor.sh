#!/bin/sh
# Vendor Blood's TLS 1.3 package (anomalyco/blood pkg/tls, MIT, "early pre-alpha and unaudited")
# into src/xtls_*.blood. The files keep `namespace tls`, so bawl code writes `tls.Session`,
# `tls.TlsHandshake.client(..)` exactly as with the package; pkg/tls/io and the tests stay out.
#
#   scripts/xtls-vendor.sh BLOOD_REPO      (a checkout of the release package.blood pins)
#
# Why a copy and not `deps: [Dep { name: "tls" }]`, with three patches (each checked below):
#   1. `tls.Session` holds a linear guard, and a linear value anywhere in bawl.app.App makes the
#      App linear, which refuses the whole tree. The guards lose `linear`, so the one TLS
#      connection can live in `a.tls`.
#   2. A leaf certificate that says cA is refused (`CaAsLeaf`). tests/e2e.sh serves a self-signed
#      certificate that is its own trust anchor, as people run at home: a leaf that says cA
#      skips the leaf policy.
# Proof: src/xtls_tests.blood (a handshake against `openssl s_server` with the e2e certificate).
set -eu
REPO=${1:?usage: scripts/xtls-vendor.sh BLOOD_REPO}
T=$REPO/pkg/tls
HERE=$(cd "$(dirname "$0")/.." && pwd)
[ -f "$T/types.blood" ] || { echo "xtls-vendor: no $T/types.blood" >&2; exit 1; }
rm -f "$HERE"/src/xtls_*.blood.new
for f in $(cd "$T" && find . -name '*.blood' ! -name '*_tests.blood' ! -name package.blood ! -path './io/*' | sort); do
    n=$(echo "$f" | sed 's|^\./||; s|/|_|g')
    cp "$T/$f" "$HERE/src/xtls_$n"
done
python3 - "$HERE" <<'PY'
import sys
here = sys.argv[1]
def patch(name, old, new):
    p = here + "/src/" + name
    s = open(p).read()
    if old not in s:
        sys.exit("xtls-vendor: " + name + " no longer has the text to patch: " + old.splitlines()[0])
    open(p, "w").write(s.replace(old, new, 1))
patch("xtls_types.blood", "priv linear struct SessionGuard", "priv struct SessionGuard")
patch("xtls_ct.blood", "pub linear struct WipeGuard", "pub struct WipeGuard")
patch("xtls_x509_verify.blood",
      "    if x509_leaf_policy(leaf) is .Some(fault) { return .Some(fault) }\n    x509_out_of_date(leaf, when)",
      "    // bawl: a leaf that says cA is not held to the leaf policy (people serve them at home, and\n"
      "    // tests/e2e.sh serves a self-signed certificate that is its own trust anchor).\n"
      "    if !leaf.ca { if x509_leaf_policy(leaf) is .Some(fault) { return .Some(fault) } }\n    x509_out_of_date(leaf, when)")
PY
# tests/layout.py holds the files to this list
(cd "$HERE" && find src -name 'xtls_*.blood' ! -name '*_tests.blood' | LC_ALL=C sort | xargs sha256sum >src/xtls.sha256)
echo "vendored $(find "$HERE/src" -name 'xtls_*.blood' ! -name '*_tests.blood' | wc -l) files from $T"
