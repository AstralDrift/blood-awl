#!/bin/bash
# The facts for the weekly round (docs/weekly.md), one section per task. Changes nothing.
# Usage: scripts/weekly.sh [SECONDS of fuzzing, 300]     (./dev weekly)
# CI's part needs `gh`, logged in. Exit 1 when the fuzzer found something; the rest is for reading.
set -u
cd "$(dirname "$0")/.." || exit 2
PATH="$PATH:$HOME/.blood/bin"
rc=0
[ -x blood-out/bawl ] || scripts/build.sh >/dev/null || exit 2

echo "## Dead code"
dead=$(blood lint --dead 2>&1 | grep -E '^ +bawl\.' || true)
echo "$(echo "$dead" | grep -c .) definitions nothing uses:"
echo "$dead" | head -60

echo; echo "## Crashes"
python3 tests/fuzz.py blood-out/bawl --seconds "${1:-300}" || rc=1

echo; echo "## Experiments still behind a switch"
grep -nE '^ +--no-[a-z]+\)' scripts/build.sh
grep -niE '^\| `BAWL_[A-Z_]+` .*(experiment|variant|for now|temporar)' docs/settings.md

echo; echo "## Flaky tests and CI speed, the last 7 days"
repo=$(git config --get remote.origin.url | sed -E 's#(\.git)?$##; s#.*[:/]([^/]+/[^/]+)$#\1#')
since=$(date -u -d '7 days ago' +%F)
if command -v gh >/dev/null && runs=$(gh api "repos/$repo/actions/runs?per_page=60&created=>=$since" --jq '.workflow_runs[] | select(.name == "CI" and .status == "completed" and .conclusion != "cancelled") | "\(.id) \(.head_sha[0:7])"' 2>/dev/null); then
  echo "$runs" | while read -r id sha; do
    [ -z "$id" ] || gh api "repos/$repo/actions/runs/$id/jobs?per_page=50" --jq ".jobs[] | [\"$sha\", .id, .name, .conclusion, ((.completed_at | fromdate) - (.started_at | fromdate))] | @tsv" 2>/dev/null
  done >/tmp/weekly.$$
  python3 - /tmp/weekly.$$ <<'PY'
import collections, sys
rows = [line.rstrip("\n").split("\t") for line in open(sys.argv[1])]
took = collections.defaultdict(list)
for sha, job, name, end, sec in rows:
    took[name].append(int(sec))
for name, t in sorted(took.items(), key=lambda x: -sorted(x[1])[len(x[1]) // 2]):
    print("%-16s median %4d s, worst %4d s, %d runs" % (name, sorted(t)[len(t) // 2], max(t), len(t)))
PY
  echo "failed:"
  awk -F'\t' '$4 == "failure" && $3 != "test"' /tmp/weekly.$$ | while IFS=$'\t' read -r sha job name _; do
    echo "- $sha $name: $(gh api "repos/$repo/actions/jobs/$job/logs" 2>/dev/null | sed 's/^[0-9TZ:.-]* //' | grep -E '^FAIL|LINT FAIL|CHECK FAIL|^FOUND|fail cases' | head -2 | cut -c1-200 | tr '\n' ' ')"
  done
  rm -f /tmp/weekly.$$
else
  echo "skip (no gh, or it is not logged in)"
fi

echo; echo "## Size and speed"
grep -E '^\| (Day|20)' docs/metrics.md | (head -1; tail -3)
if command -v hyperfine >/dev/null; then
  new=$(scripts/metrics.sh)
  echo "$new"
  { grep -E '^\| 20' docs/metrics.md | tail -1; echo "$new"; } |
    awk -F'|' '{ was = kb; kb = $4 } END { if (was > 0 && kb > was * 1.02) printf "GREW %.1f%% since the last row: a reason, or smaller\n", 100 * (kb / was - 1) }'
else echo "skip (no hyperfine)"; fi
echo "longest functions:"
# shellcheck disable=SC2046 # one path per word
awk '/^(pub |priv )?fn /{ name = $0; start = NR; f = FILENAME } /^}/{ if (name != "" && f == FILENAME) print NR - start, f, substr(name, 1, 90); name = "" }' $(find src -name '*.blood' ! -name '*_tests.blood' ! -name 'xtls_*') | sort -rn | head -8

echo; echo "## Docs"
python3 tests/textlint.py && echo "paths, settings and commands in the docs exist"
echo "docs untouched for 60 days or more:"
for f in README.md PLAN.md docs/*.md; do
  t=$(git log -1 --format=%ct -- "$f"); [ -z "$t" ] || [ $(($(date +%s) - t)) -lt 5184000 ] || echo "- $f ($(git log -1 --format=%cs -- "$f"))"
done

echo; echo "## Blood"
scripts/blood-latest.sh --check || true
echo; echo "## Known defects"
echo "$(grep -c '^| ' docs/known-defects.md) rows with the headings in docs/known-defects.md"
exit $rc
