#!/bin/bash
# tests/proof.sh in a throwaway repository, with a stand-in for Blood that says what the case is about.
# Usage: tests/proof_test.sh   (a second; tests/lint.sh runs it)
set -u
# shellcheck disable=SC2046 # under a hook GIT_DIR names the real repository
unset $(git rev-parse --local-env-vars)
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HOME=$T/home GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
rc=0
mkdir -p "$HOME/.blood/bin" "$T/r/src" "$T/r/tests" "$T/r/scripts" && cd "$T/r" || exit 2
# It "runs" the tests on the code it is given: NEW in a test does not compile without NEW in the code, and a test that
# says WANT fails unless the code says it too.
cat >"$HOME/.blood/bin/blood" <<'STUB'
#!/bin/bash
code=$(cat src/a.blood) tests=$(cat src/a_tests.blood)
case "$tests" in *NEW*) case "$code" in *NEW*) ;; *) echo "error: no NEW"; echo "listed=0 picked=0 executed=0 passed=0 failed=0 skipped=0 refused=1"; exit 1 ;; esac ;; esac
case "$tests" in *WANT*) case "$code" in *WANT*) ;; *) echo "  fail cases=1"; echo "listed=0 picked=2 executed=2 passed=1 failed=1 skipped=0 refused=0"; exit 1 ;; esac ;; esac
echo "ok listed=0 picked=2 executed=2 passed=2 failed=0 skipped=0 refused=0"
STUB
chmod +x "$HOME/.blood/bin/blood"
cp "$HERE/proof.sh" tests/
printf '#!/bin/sh\n' >scripts/build.sh && chmod +x scripts/build.sh
echo old >src/a.blood
echo old >src/a_tests.blood
git init -q -b main . && git add -A && git -c user.name=t -c user.email=t@example.com commit -qm one
says() { # says NAME EXIT TEXT CODE TESTS
  echo "$4" >src/a.blood
  echo "$5" >src/a_tests.blood
  local out got
  out=$(bash tests/proof.sh 2>&1)
  got=$?
  if [ $got = "$2" ] && case "$out" in *"$3"*) true ;; *) false ;; esac; then echo "ok   $1"; else echo "FAIL $1: exit $got: $out"; rc=1; fi
}
says "a test that fails without the change is a proof" 0 "ok   proof: on main's code src/a_tests.blood fails" WANT WANT
says "a test that passes without it is none" 1 "FAIL proof: src/a_tests.blood: every test passes" WANT other
says "a test that does not compile there says nothing" 0 "skip proof (the tests do not compile" "NEW WANT" "NEW WANT"
says "code without a test" 0 "skip proof (src/ changed and no unit test did" WANT old
says "a test without code" 0 "skip proof (only tests changed)" old WANT
[ $rc = 0 ] && echo "PROOF TEST PASS"
exit $rc
