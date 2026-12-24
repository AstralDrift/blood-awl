#!/bin/sh
# One row for the table in docs/metrics.md: today, the commit, and what the program weighs and costs here.
# Usage: scripts/metrics.sh [path/to/awl]     (./dev metrics; needs hyperfine; on a quiet machine)
set -eu
cd "$(dirname "$0")/.."
awl=$(realpath "${1:-blood-out/awl}")
ms() { # ms COMMAND: the mean of 200 runs, in ms, in an empty home
  d=$(mktemp -d)
  (cd "$d" && HOME=$d hyperfine -N -w 20 -r 200 --export-json "$d/j" "$1" >/dev/null 2>&1)
  python3 -c 'import json, sys
r = json.load(open(sys.argv[1]))["results"][0]
print("%.2f" % (1000 * (r["summary"]["time_wall_clock"]["mean"] if "summary" in r else r["mean"])))' "$d/j"
  rm -rf "$d"
}
lines() { cat "$@" | grep -cvE '^[[:space:]]*(//.*)?$'; } # neither blank nor a comment
# shellcheck disable=SC2046 # one path per word
program=$(lines $(find src -name '*.blood' ! -name '*_tests.blood' ! -name 'xtls_*' ! -name buildinfo.blood))
# shellcheck disable=SC2046
tests=$(lines $(find src -name '*_tests.blood') $(git ls-files 'tests/*'))
echo "| $(date -u +%F) | $(git rev-parse --short HEAD) | $(($(stat -c %s "$awl") / 1000)) | $(ms "$awl --version") | $(ms "$awl --idle-rss") | $(bash tests/turns.sh "$awl" 200 true) | $("$awl" --idle-rss) | $(bash tests/peak.sh "$awl") | $program | $tests |"
