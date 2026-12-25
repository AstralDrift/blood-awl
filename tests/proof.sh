#!/bin/bash
# Do this branch's unit tests show its change? They run on the code of main, and one has to fail there: a test
# that passes without the change proves nothing about it. tests/verify.sh runs this when src/ changed.
# Usage: tests/proof.sh     exit 1: every changed test file passes on the old code (say why, or test the change)
set -u
cd "$(dirname "$0")/.." || exit 2
PATH="$HOME/.blood/bin:$PATH"
base=$(git rev-parse --verify -q origin/main || git rev-parse --verify -q main) && base=$(git merge-base "$base" HEAD) || { echo "skip proof (no main to compare with)"; exit 0; }
files() { { git diff --name-only --diff-filter=d "$base" -- "$@"; git ls-files -o --exclude-standard -- "$@"; } | sort -u; }
mapfile -t tests < <(files 'src/*_tests.blood')
code=$(files 'src/*.blood' 'src/*.c' ':!src/*_tests.blood')
[ -n "$code" ] || { echo "skip proof (only tests changed)"; exit 0; }
[ ${#tests[@]} -gt 0 ] || { echo "skip proof (src/ changed and no unit test did: show the failure on main's code another way)"; exit 0; }
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
git archive "$base" | tar -x -C "$T" || exit 2
git ls-files -co --exclude-standard -- 'src/*_tests.blood' | while read -r f; do [ ! -e "$f" ] || cp "$f" "$T/$f"; done
cd "$T" && scripts/build.sh --gen || exit 2
blood --db "$T/db" test "${tests[@]}" >"$T/out" 2>&1
sum=$(grep -E '(^| )executed=[0-9]+' "$T/out" | tail -1)
case "$sum" in
*" failed=0 "* | *" executed=0 "* | "") ;;
*)
  grep -m 3 -E '^ *fail |!=' "$T/out" | cut -c1-200 | sed 's/^ */     /'
  echo "ok   proof: on main's code ${tests[*]} fails, as it should"
  exit 0
  ;;
esac
# A test that names something new does not compile there. That says nothing about the change.
if [ -z "$sum" ] || echo "$sum" | grep -qE ' executed=0 | refused=[1-9]'; then
  grep -m 3 -E 'error' "$T/out" | cut -c1-200 | sed 's/^ */     /'
  echo "skip proof (the tests do not compile on main's code, so none ran: take the change out of the function by hand and see them fail)"
  exit 0
fi
echo "FAIL proof: ${tests[*]}: every test passes on main's code too, so none shows what this branch changes"
exit 1
