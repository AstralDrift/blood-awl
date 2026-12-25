#!/bin/bash
# tests/lint.sh fires on what it says it does: each case plants one mistake in a scratch copy of
# this tree and the lint must fail with that rule's message. A rule without a case here fails too.
# Usage: tests/lint_test.sh   (a few minutes: the compiler reads a changed tree again for each case)
set -u
# Under a git hook or `git --git-dir`, GIT_DIR and GIT_INDEX_FILE point at the repository lint was
# started from: with them set, the commits and resets below landed there, not in the scratch copy.
# shellcheck disable=SC2046 # one name per word
unset $(git rev-parse --local-env-vars)
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null # nor a global hooks path or commit signing
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
F=$(mktemp) # every LINT FAIL line the cases produce
B=$(mktemp -d)
trap 'rm -rf "$T" "$F" "$B"' EXIT
# Two thirds of a lint is shellcheck, on files no case touches: the lint of a case finds this shellcheck
# first on PATH, and it gives the real one every file but those that passed before, unchanged.
if real=$(command -v shellcheck); then
  cat >"$B/shellcheck" <<SHIM
#!/bin/bash
[ "\$1 \$2" = "-S warning" ] || exec "$real" "\$@"
mapfile -t new < <(sha256sum -- "\${@:3}" | grep -vxFf "$B/passed")
[ \${#new[@]} -gt 0 ] || exit 0
"$real" -S warning -- "\${new[@]#*  }" && printf '%s\n' "\${new[@]}" >>"$B/passed"
SHIM
  chmod +x "$B/shellcheck" && : >"$B/passed"
fi
# The same for the compiler: it answers for the unchanged sources without reading them again.
PATH=$PATH:$HOME/.blood/bin
real=$(command -v blood) || { echo "FAIL no blood"; exit 2; }
cat >"$B/blood" <<SHIM
#!/bin/bash
if [ -e "$B/clean" ] && git diff --quiet "\$(cat "$B/clean")" -- src package.blood && [ -z "\$(git ls-files -o --exclude-standard src)" ]; then exit 0; fi
exec "$real" "\$@"
SHIM
chmod +x "$B/blood"
rc=0
cd "$HERE/.." || exit 2
# The scratch copy is this working tree as one commit, and that commit is its origin/main: the
# rules that look at "what this branch changed over main" then see the planted mistake only.
git ls-files -co --exclude-standard -z | xargs -0 cp --parents -t "$T" 2>/dev/null
cd "$T" && git init -q . || exit 2
git config user.name AstralDrift
git config user.email "$(sed -n "s/^OWN='AstralDrift <\(.*\)>'$/\1/p" tests/attribution.sh)"
git add -A && git -c core.hooksPath=/dev/null commit -qm "tree" && tests/attribution.sh --install >/dev/null || exit 2
git update-ref refs/remotes/origin/main HEAD
base=$(git rev-parse HEAD)
: >.git/lint-test-copy
# BAWL_LINT_TEST=rules: every rule, and not the lint's other self-tests, which the first run below makes
lint() { PATH=$B:$PATH BAWL_LINT_TEST=${1:-rules} sh tests/lint.sh 2>&1; }
# fires NAME TEXT: after a mistake was planted, lint fails and one LINT FAIL line says TEXT (TEXT
# anywhere in the output passed "shellcheck" on the `ok  shellcheck` line of a lint that failed
# for another reason); then the tree is put back.
fires() {
  local out
  out=$(lint)
  if [ $? != 0 ] && echo "$out" | grep '^LINT FAIL: ' | grep -qF -- "$2"; then
    echo "ok  $1"
  else
    echo "FAIL $1: lint did not say '$2'"
    echo "$out" | grep 'LINT FAIL' | sed 's/^/     /'
    rc=1
  fi
  echo "$out" | grep 'LINT FAIL' >>"$F"
  git reset -q --hard "$base" && git clean -fdq
}
commit() { git add -A && git -c core.hooksPath=/dev/null commit -q "$@"; }

out=$(lint 1) || { echo "FAIL the scratch copy does not pass lint before any mistake is planted:"; echo "$out" | grep 'LINT FAIL'; exit 1; }
echo "ok  the unchanged copy passes"
git rev-parse HEAD >"$B/clean"

echo 'pub fn planted() -> u64 { "text" }' >>src/jint.blood
fires "a type error" "blood check"

printf 'test "nothing" {\n    let x: u64 = 1\n    let _ = x\n}\n' >>src/jint_tests.blood
fires "a unit test without an expectation" "blood lint has warnings"

echo 'priv fn planted(mut x: u64) { x += grown(mut x) }' >>src/jint.blood
fires "a form Blood compiles wrong" "a form Blood is known to compile wrong"

echo 'const x = 1;' >src/old.zig
git add src/old.zig
fires "a Zig source" "Zig sources are back"

echo '// Zig has this as a slice (ui.zig:12)' >>src/jint_tests.blood
fires "a comment that leans on the Zig program" "by the old Zig program"

sed -i 's/^namespace bawl.jint/namespace bawl.jints/' src/jint.blood
fires "a file with another module's name" "src/jint.blood has namespace bawl.jints"

echo 'priv fn planted(s: [u8], mut a: bawl.app.App) { () }' >>src/jint.blood
fires "the App after another parameter" "it comes first"

echo 'priv fn planted() fails { str } { fail "no" }' >>src/jint.blood
fires "a second error type" "the one error type is bawl.err.Err"

echo '// by hand' >>src/xtls_der.blood
fires "a vendored file edited by hand" "src/xtls_der.blood is not what scripts/xtls-vendor.sh wrote"

echo 'priv fn planted(mut b: [u8]) needs { bawl.os.Os } { let _ = bawl.os.L.getrandom(mut b, 0) }' >>src/dns.blood
fires "random bytes nobody checked" "getrandom outside src/sys.blood"

echo 'priv fn planted(s: [u8]) needs { bawl.os.Os } { let _ = try bawl.sys.write_all(bawl.sys.stdout, s) }' >>src/plan.blood
fires "text straight to the terminal" "bytes written straight to the terminal"

echo 'priv fn planted(s: [u8]) needs { bawl.os.Os } { bawl.sys.give(bawl.sys.stderr, s) }' >>src/ui.blood
fires "text for a person given as it is" "bytes written straight to the terminal"

echo 'priv fn planted(s: [u8]) -> [u8] { s[0..std.num.min(s.len(), 60)] }' >>src/plan.blood
fires "a text cut by hand" "a text cut by hand"

echo 'priv fn planted_line(mut o: bawl.buf.Buf, n: u64) { for _ in 0..n.wrapping_sub(4) { o.byte(1) } }' >>src/diff.blood
fires "a line drawn without an end" "drawn again and again"

fires_newcode() { fires "$1" "more comments or dropped errors in src"; }
echo '// the test is flaky' >>src/jint.blood
fires_newcode "one more comment"

printf 'priv fn planted() needs { bawl.os.Os } { let _ = try bawl.sys.write_all(1, "x") }\n' >>src/sys.blood
fires_newcode "one more dropped error"

git update-ref refs/remotes/origin/main "$(git commit-tree -m other "HEAD^{tree}")"
export CI=true
fires "nothing to compare with, on CI" "no commit shared with main"
rm .git/lint-test-copy
fires "tests left out on CI" "BAWL_LINT_TEST is set on CI"
: >.git/lint-test-copy
unset CI
git update-ref refs/remotes/origin/main "$base"

printf 'priv const planted: str = "https://a.b" // x\n' >>src/jint.blood
fires_newcode "a comment after a string that holds two slashes"

at=$(python3 - <<'PY'
import re
text = open("src/sandbox.blood").read().split("\n") # a comment with no code within four lines above it, nor below
print(next(n + 1 for n in range(4, len(text) - 4) if all(re.match(r" *//[/!]? *\w", x) for x in text[n - 4 : n + 5])))
PY
)
sed -i "${at}d" src/sandbox.blood
echo '// one for one' >>src/jint.blood
fires_newcode "a comment paid for with one where no code changed"

{ echo 'priv const planted: str = "https://a.b let _ = try"'; grep -m1 '^ *// ' src/sandbox.blood | sed 's/$/ reworded/'; } >>src/jint.blood
sed -i "$(grep -n -m1 '^ *// ' src/sandbox.blood | cut -d: -f1)d" src/sandbox.blood
if out=$(python3 tests/newcode.py "$base"); then echo "ok  a comment may move or change, and a string holds none"; else echo "FAIL a moved comment, or a string, counts: $out"; rc=1; fi
git reset -q --hard "$base"

# shellcheck disable=SC2016 # the text, not its value
echo 'x=$RAN''DOM' >>tests/embed.sh
fires "a scratch file named by a random number" "start the fake server with"

echo ': re.s''ub(r"\[time .*", "", s)' >>tests/embed.sh
fires "a local regex for the budget line" "strip the budget line with budget.strip"

sed -i 's/^    entry:/    deps: [Dep { name: "tls" }]\n&/' package.blood
fires "a package dependency" "a package dependency"

echo "token = gh""p_$(printf 'aB3dE5fG7h%.0s' 1 2 3 4)" >notes.txt
git add notes.txt
fires "a credential-shaped string" "a credential-shaped string is tracked"

echo 'README.md | a check that exists nowhere zz | a promise' >>tests/claims.txt
fires "a sandbox promise whose check is gone" "sandbox promise without a check"

sed -i 's/^# Safety$/# Safety\n\nCommands can never read anything.\n/' docs/safety.md
fires "a Safety promise with no claim" "docs/safety.md changed but tests/claims.txt did not"

echo '| 2020-01-01 | x | y | Kept. next: measure it |' >>arena/LOG.md
fires "an arena/LOG.md promise past 14 days" "stale promise in arena/LOG.md"

commit --allow-empty -m "feat" --author "Someone Else <someone@example.com>"
fires "another author" "attribution (tests/attribution.sh)"

echo '// bawl.sys.getenv(a, "BAWL_NOT_DOCUMENTED")' >>src/jint.blood
fires "an undocumented setting" "BAWL_NOT_DOCUMENTED is read by src/ but has no row"

echo '// bawl.sys.getenv(a, "BAWL_NOT_IN_HELP")' >>src/jint.blood
echo '| `BAWL_NOT_IN_HELP` | a row, but nothing in bawl -h |' >>docs/settings.md
fires "a setting bawl -h does not mention" "BAWL_NOT_IN_HELP is read by src/ but \`bawl -h\`"

echo '| `BAWL_NOT_READ` | a row, but nothing in src/ reads it |' >>docs/settings.md
fires "a settings row nothing reads" "BAWL_NOT_READ has a row in docs/settings.md but src/ does not read it"

sed -i 's/^pub const usage: str/pub const usage_text: str/' src/main.blood
fires "no usage text for lint to read" "no 'pub const usage' text in src/main.blood"

rm docs/safety.md
fires "no docs/safety.md" "no docs/safety.md"

sed -i 's|](docs/safety.md)|](docs/missing.md)|g' README.md
fires "README does not link docs/safety.md" "README does not link docs/safety.md"

mkdir -p arena/results && echo x >arena/results/planted.jsonl
git add -f arena/results/planted.jsonl
fires "a tracked file that .gitignore names" "tracked files that .gitignore names"

printf '#!/bin/sh\nunused=1\n' >tests/planted.sh
git add tests/planted.sh
fires "a shell warning" "shellcheck"

printf 'import os\n' >tests/planted.py
git add tests/planted.py
fires "an unused Python import" "ruff"

echo 'nonsense: true' >>.github/workflows/ci.yml
fires "a broken workflow" "actionlint"

sed -i 's/^| `retry` |/| `again` |/' docs/embedding.md
fires "a record the contract does not name" "a list in the docs is not the code's"

sed -i '/^ *\["\/theme"/d' src/tui.blood
fires "a command that runs but is not listed" "slash commands: the table and command() disagree"

sed -i 's|(text, "/theme")|(text, "/thme")|' src/tui_cmd.blood
fires "a command that is listed but does not run" "slash commands: the table and command() disagree"

for f in sandbox redact auth tls; do
  echo 'priv const PLANTED: u64 = 1' >>src/$f.blood
  fires "src/$f.blood changed with no test" "src/$f.blood changed over main with no test"
done

echo 'priv const PLANTED: u64 = 1' >>src/sandbox_run.blood
echo '# a change' >>tests/embed.sh
fires "a part of the sandbox changed with another suite's test" "src/sandbox_run.blood changed over main with no test"

# shellcheck disable=SC2016 # the text, not its value
echo 'See `tests/no_such_file.sh`.' >>README.md
fires "a doc that names a file that is gone" "stale or oversized text (tests/textlint.py)"

# Every rule has a case: each `fail "..."` in lint.sh must have been printed by a case above
# (its variables stand for anything). Not rules: a missing tool, and a self-test's own line (tests/*_test.sh).
python3 - "$HERE/lint.sh" "$F" <<'PY' || rc=1
import re, sys
fired = open(sys.argv[2], encoding="utf-8").read().splitlines()
bad = 0
for msg in re.findall(r'(?:^|[ ;{])fail "((?:[^"\\]|\\.)*)"', open(sys.argv[1], encoding="utf-8").read(), re.M):
    if re.match(r"\$1 not installed|\$1 does not pass|git ls-files found no scripts|tests/\w+_test\.sh", msg):
        continue
    parts = re.split(r"\$\([^)]*\)[^ ]*|\$\(.*|\$\{[^}]*\}|\$\w+|\\`[^`]*`", msg.replace("\\$", "$"))
    pat = ".*".join(re.escape(x) for x in parts)
    if not any(re.search(pat, line) for line in fired):
        print("FAIL no case plants a mistake for the rule that says: " + msg)
        bad = 1
sys.exit(bad)
PY
[ $rc = 0 ] && echo "LINT TEST PASS"
exit $rc
