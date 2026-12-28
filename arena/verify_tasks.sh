#!/bin/sh
# Each task's check must fail on the untouched setup and pass after its solve.sh.
# Usage: arena/verify_tasks.sh [task or tier...]      (t1, t2, ...: the tasks arena/tiers.txt names; none: every task)
# Needs no model. Tiers t1 and t2 work with macOS's own tools too.
cd "$(dirname "$0")/tasks" || exit
T=$(pwd)
rc=0
# Sandboxes live outside the repo (like arena runs); zig comes from arena/mise.toml's pin.
Z=$(cd "$T/.." && mise where zig 2>/dev/null) && export PATH="$Z:$PATH"
mkdir -p /tmp/bawl-arena
[ $# -gt 0 ] || set -- */
names=
for t in "$@"; do
  t=${t%/}
  tier=$(sed -n "s/^$t: *//p" "$T/../tiers.txt")
  names="$names ${tier:-$t}"
done
for p in python3 cc; do
  command -v "$p" >/dev/null || { echo "FAIL no $p: the tasks need it"; exit 1; }
done
judge() { # the check of task $t in $w; on a Mac under the profile that a run's check gets
  if [ "$(uname)" = Darwin ]; then python3 "$T/../macos.py" check "$TASK" "$w"; else (cd "$w" && sh "$TASK/check.sh"); fi
}
for t in $names; do
  if [ -f "$t/expected.json" ] && ! python3 -c 'import json, sys; d = json.load(open(sys.argv[1])); assert all(isinstance(d.get(k, 0), int) and d.get(k, 0) >= 0 for k in ("turns", "tool_calls"))' "$t/expected.json" 2>/dev/null; then
    echo "FAIL $t: expected.json is not {\"turns\": N, \"tool_calls\": M}"; rc=1
  fi
  w=$(mktemp -d /tmp/bawl-arena/verify.XXXXXX) || exit
  cp -R "$t/setup/." "$w/"
  export SETUP="$T/$t/setup" TASK="$T/$t"
  [ -f "$t/setup.sh" ] && (cd "$w" && sh "$TASK/setup.sh" >/dev/null 2>&1)
  if judge >/dev/null 2>&1; then echo "FAIL $t: passes unsolved"; rc=1; fi
  (cd "$w" && sh "$TASK/solve.sh" >/dev/null 2>&1)
  if out=$(judge 2>&1); then echo "ok   $t"; else echo "FAIL $t: solve does not pass: $(echo "$out" | tail -1)"; rc=1; fi
  rm -rf "$w"
done
exit $rc
