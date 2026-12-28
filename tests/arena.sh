#!/bin/bash
# The offline tests of the benchmark scripts (arena/test_*), every one there is. No model, no GPU.
# Usage: tests/arena.sh [path/to/bawl]
# On a Mac: the tests of what arena/mac.sh runs there; the others need Linux (mount namespaces, GNU tools) or Harbor.
# arena/test_atif.py also reads the session tests/e2e.sh left in blood-out/tmp, and under CI=true Harbor's own
# validator has to accept what comes out.
set -u
cd "$(dirname "$0")/.." || exit 2
bawl=$(realpath "${1:-blood-out/bawl}")
rc=0
run() {
  if out=$("$@" 2>&1); then echo "ok   $*"; else echo "FAIL $*"; echo "$out" | tail -30; rc=1; fi
}
tests='arena/test_*'
[ "$(uname)" != Darwin ] || tests='arena/test_mac.py arena/test_proxy.py arena/test_stats.py arena/test_frontier.py'
session=blood-out/tmp/atif-e2e-session.jsonl
harbor=
[ "${CI:-}" != true ] || [ "$(uname)" = Darwin ] || harbor=1
if [ -n "$harbor" ]; then
  venv=$(mktemp -d)
  trap 'rm -rf "$venv"' EXIT
  python3 -m venv "$venv" && "$venv/bin/pip" install -q 'harbor==0.30.0' || exit 1
  export PATH="$venv/bin:$PATH"
  [ -f "$session" ] || { echo "FAIL no $session: run tests/e2e.sh first"; rc=1; }
fi
for t in $tests; do
  case $t in
  */test_atif.py) if [ -f "$session" ]; then run python3 "$t" "$session"; else run python3 "$t"; fi ;;
  */test_proxy.py | */test_mac.py) run python3 "$t" "$bawl" ;;
  *.sh) run bash "$t" ;;
  *.py) run python3 "$t" ;;
  esac
done
if [ -n "$harbor" ]; then
  run python3 arena/atif.py "$session" -o "$venv/atif.json"
  run python3 -m harbor.utils.trajectory_validator "$venv/atif.json"
fi
[ $rc = 0 ] && echo "ARENA PASS"
exit $rc
