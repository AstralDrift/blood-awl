#!/bin/bash
# The proof for a change: runs the suites the changed files call for, one at a time, and prints
# one result line per suite plus the size / startup / RSS figures.
# Usage: tests/verify.sh          the suites for what this branch changed over main (uncommitted too)
#        tests/verify.sh --all    every suite, the lint self-test too
# One at a time on purpose: the end-to-end and TUI checks time Ctrl-C and startup, and two suites
# on a busy machine fail checks that pass alone. Ends VERIFY PASS, or VERIFY FAIL and exit 1.
set -u
cd "$(dirname "$0")/.." || exit 2
base=$(git rev-parse --verify -q origin/main || git rev-parse --verify -q main || true)
[ -z "$base" ] || base=$(git merge-base "$base" HEAD 2>/dev/null || true)
if [ "${1:-}" = --all ] || [ -z "$base" ]; then
  changed=$(git ls-files)
  echo "verify: every suite"
else
  changed=$({ git diff --name-only "$base"; git ls-files -o --exclude-standard; } | sort -u)
  echo "verify: $(echo "$changed" | grep -c .) files changed over main"
fi
touched() { echo "$changed" | grep -qE "$1"; }

out=$(mktemp -d)
rc=0
run() { # run NAME COMMAND...: one line saying how it went; the full output stays in $out/NAME.log
  local name=$1 t0=$SECONDS line
  shift
  if "$@" >"$out/$name.log" 2>&1 </dev/null; then
    line=$(grep -E '^(LINT PASS|CHECK PASS|(e2e|sandbox|embed|nosandbox): [0-9]+ passed)|passed=[0-9]+|^(PUSH CHECK TEST|ARENA) PASS' "$out/$name.log" | tr '\n' ';' | sed 's/;$//; s/;/; /g')
    printf 'ok   %-8s %4d s  %s\n' "$name" $((SECONDS - t0)) "${line:-$(tail -n 1 "$out/$name.log")}"
  else
    printf 'FAIL %-8s %4d s  %s   (full output: %s)\n' "$name" $((SECONDS - t0)) "$*" "$out/$name.log"
    grep -E '^(FAIL|LINT FAIL|CHECK FAIL)|error:' "$out/$name.log" | head -20 | sed 's/^/     /'
    rc=1
  fi
  grep -hE '^skip ' "$out/$name.log" | sed 's/^/     /'
}

if [ "${1:-}" = --all ]; then
  run lint env BAWL_LINT_TEST=1 ./dev lint # without its self-test, which is the next line
  run lintself bash tests/lint_test.sh
else
  run lint ./dev lint # runs the self-test when the lint files changed
fi
code='^(src/|package\.blood|scripts/(build\.sh|no-unwind\.c))'
if touched "$code"; then
  run test ./dev test
  run proof bash tests/proof.sh # the new tests fail without the change
  run build ./dev build # the suites below run blood-out/bawl
fi
if touched "$code" || touched '^tests/(check|peak)\.sh'; then
  run check ./dev check
  grep -E '^    (size|idle RSS)|startup|peak RSS' "$out/check.log" | sed 's/^ *\(ok  \)\{0,1\}/     /'
fi
if touched "$code" || touched '^tests/((e2e|embed|lib)\.sh|(tui|tui_part|context|fake_sse|budget|ctx_check|ctx_script)\.py)'; then
  run e2e ./dev e2e
fi
if touched '^tests/(push_check|push_check_test|attribution)\.sh'; then
  run hooks bash tests/push_check_test.sh
fi
if touched "$code" || touched '^tests/((sandbox|nosandbox|lib)\.sh|claims\.txt|fake_sse\.py)'; then
  run sandbox ./dev sandbox
fi
if touched "$code" || touched '^(arena/|tests/(e2e|arena)\.sh)'; then
  run arena bash tests/arena.sh
fi
tasks=$(echo "$changed" | sed -n 's|^arena/tasks/\([^/]*\)/.*|\1|p' | sort -u)
# shellcheck disable=SC2086 # one task per word
if [ -n "$tasks" ] && [ "${1:-}" != --all ]; then run tasks arena/verify_tasks.sh $tasks; fi
if touched "$code" || touched '^tests/docker\.sh'; then echo "     skip docker (tests/docker.sh, the sandbox with BAWL_SANDBOX=docker: CI's sandbox job runs it)"; fi
if [ $rc = 0 ]; then
  rm -rf "$out"
  echo "VERIFY PASS"
else
  echo "VERIFY FAIL"
fi
exit $rc
