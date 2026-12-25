#!/bin/sh
# Lint gate: blood check and lint, project rules, arena/LOG.md promises, then the shell, Python and
# workflow linters. A mistake someone corrects twice becomes a rule here, not a sentence in AGENTS.md.
# Usage: tests/lint.sh   (./dev lint)
# Lint tools come from mise.toml. A missing one is skipped locally and fails under CI=true.
set -eu
cd "$(dirname "$0")/.."
rc=0
fail() { echo "LINT FAIL: $*"; rc=1; }
ok() { echo "ok  $*"; }
# BAWL_LINT_TEST leaves tests out (1: tests/lint_test.sh; rules: the other self-tests too). On CI that is for
# lint_test.sh alone, which marks the .git of its scratch copy.
if [ "${CI:-}" = true ] && [ -n "${BAWL_LINT_TEST:-}" ] && [ ! -e "$(git rev-parse --git-dir)/lint-test-copy" ]; then
  fail "BAWL_LINT_TEST is set on CI: it leaves tests out"
fi
# selftest SCRIPT WHAT: the test of a check below
selftest() {
  if [ "${BAWL_LINT_TEST:-}" = rules ]; then echo "skip $1 (BAWL_LINT_TEST=rules)"
  elif bash "$1" >/dev/null 2>&1; then ok "$2"
  else fail "$1 does not pass: run it"; fi
}
have() {
  command -v "$1" >/dev/null && return 0
  [ "${CI:-}" = true ] && fail "$1 not installed (mise.toml pins it)" || echo "skip $1 (not installed; mise install)"
  return 1
}

# The compiler's own rules. Its warnings fail (dead code, a dropped error, a test that asserts nothing);
# its advice is advice.
PATH="$PATH:$HOME/.blood/bin"
db=
[ -z "${BLOOD_DB:-}" ] || db="--db $BLOOD_DB"
scripts/build.sh --gen
# shellcheck disable=SC2086
if blood $db check; then ok "blood check"; else fail "blood check"; fi
# shellcheck disable=SC2086
if out=$(blood $db lint 2>&1 || true) && ! echo "$out" | grep -E 'warning lint\[|^error|rejected'; then ok "blood lint: no warning"
else fail "blood lint has warnings"; fi

# What Blood compiles and then runs wrong (its open issues): not here.
# shellcheck disable=SC2046 # one path per word
if python3 tests/bloodbugs.py $(find src -name '*.blood' ! -name buildinfo.blood); then ok "none of the forms Blood is known to compile wrong"
else fail "a form Blood is known to compile wrong (tests/bloodbugs.py)"; fi

# bawl was written in Zig before (up to commit b41f3d0). Nothing here is explained by code nobody can open:
# agents copy such comments. A user's Zig project and arena/tasks are another matter.
z=0
if git ls-files | grep -v '^arena/tasks/' | grep -E '(^|/)build\.zig|\.(zig|zon)$'; then fail "Zig sources are back"; z=1; fi
if grep -nE '//.*([a-z_]+\.zig:[0-9]|\bZig('"'"'s)? (has|does|code|program|release|wraps|std)|^[^:]*// *[Zz]ig:)' src/*.blood; then
  fail "a comment in src explains the code by the old Zig program: say what this code does"; z=1
fi
[ $z = 1 ] || ok "no trace of the Zig program"

# Names, parameter order, the error type, the vendored files (tests/layout.py says which rules).
if out=$(python3 tests/layout.py); then ok "src/ is laid out as tests/layout.py says"
else echo "$out"; fail "src/ layout (tests/layout.py): $(echo "$out" | head -1)"; fi

# One way to get random bytes: bawl.sys.random, which ends bawl when there are none. A call whose result was
# dropped made a TLS key of zeros.
if grep -n 'getrandom(' src/*.blood | grep -v '^src/\(sys\|os\|os_tests\)\.blood:\|^src/xtls_'; then fail "getrandom outside src/sys.blood: call bawl.sys.random"
else ok "random bytes come from bawl.sys.random only"; fi

# Text for a person is cleaned by what prints it (bawl.text): bawl.ui.note, warn, err, raw, and bawl.sys.show. Bytes go
# out as they are only from what draws frames, and as data for a program.
s=0
src=$(find src -name '*.blood' ! -name '*_tests.blood' ! -name 'xtls_*' | sort)
# shellcheck disable=SC2086
if grep -nE 'write_all\((bawl\.sys\.)?(stdout|stderr|1|2),' $src | grep -vE '^src/(docker|log_cli)\.blood:[0-9]+: +(let r = try )?bawl\.sys\.write_all\('; then s=1; fi
# shellcheck disable=SC2086
if grep -nE 'give\((bawl\.sys\.)?(stderr|2),' $src | grep -v '^src/sys\.blood:'; then s=1; fi
# shellcheck disable=SC2086
if grep -nE 'give\((bawl\.sys\.)?(stdout|1),' $src | grep -vE '^src/(sys|ui|tui|dash|screen|docker|main|quota|tools_agents)(_[a-z]+)?\.blood:'; then s=1; fi
if [ $s = 1 ]; then fail "bytes written straight to the terminal: bawl.sys.show or bawl.ui.note clean them"; else ok "what a person sees is cleaned by what prints it"; fi
# Cut first and masked after, half of a key shows; cut anywhere, half of a character does.
# shellcheck disable=SC2086
if grep -nE '\[0?\.\.std\.num\.min\([a-z_.]+\.len\(\), ' $src | grep -vE '^src/(bytes|text|redact)\.blood:'; then
  fail "a text cut by hand: bawl.text.brief (masks, then cuts), bawl.text.cut (whole characters), bawl.bytes.first (bytes)"
else ok "texts are cut by bawl.text and bawl.bytes.first only"; fi
# A subtraction that wrapped made such a loop endless, and a zero in such a division ended bawl.
# shellcheck disable=SC2086
if grep -nE 'for _[a-z]* in .*\{ ([a-z]+\.(byte|add)|put)\(|mul\(100\) / ' $src | grep -vE '^src/(buf|ui)\.blood:'; then
  fail "drawn again and again, or a percent by hand: Buf.times and put_times take bawl.num.Columns, bawl.num.percent a Positive"
else ok "what is drawn many times has an end, and no percent is of nothing"; fi

# One way to start the fake model server: serve in tests/lib.sh. Each script had its own copy,
# and a log named by $RANDOM (two servers sharing one log) was fixed in one copy at a time.
if grep -n 'fake_sse\.py"\|\$RANDOM' tests/*.sh | grep -v '^tests/lib\.sh:\|^tests/lint\.sh:'; then
  fail "start the fake server with \`serve\` from tests/lib.sh, and name scratch files with mktemp, not \$RANDOM"
else ok "the fake server starts only through tests/lib.sh; no \$RANDOM names"; fi

# One place strips the budget line from a tool result: tests/budget.py. Three scripts each grew
# their own regex for it, one failing CI run at a time, when the line became the default.
if grep -n 're\.sub(.*\\\[time ' tests/*.sh tests/*.py | grep -v '^tests/budget\.py:'; then
  fail "strip the budget line with budget.strip (PYTHONPATH=\$HERE, tests/budget.py), not a local regex"
else ok "the budget line is stripped only by tests/budget.py"; fi

# No package dependency: what bawl is made of is in this repository and in Blood's std.
if grep -nE '^[[:space:]]*deps:' package.blood; then
  fail "a package dependency (copy what is needed into src, as scripts/xtls-vendor.sh does)"
else ok "no package dependency"; fi

# Never in the repository: gateway keys, sessions, raw arena transcripts (.gitignore names them
# and keeps them out of `git add .`; this catches `git add -f`), or anything shaped like a live
# credential.
s=0
if git ls-files -ci --exclude-from=.gitignore | grep .; then
  fail "tracked files that .gitignore names (keys, sessions, raw transcripts): git rm --cached them"
  s=1
fi
# shellcheck disable=SC2046
if grep -nIE 'sk-or-v1-[A-Za-z0-9]{20,}|sk-ant-[A-Za-z0-9-]{20,}|gh[pousr]_[A-Za-z0-9]{30,}|AKIA[0-9A-Z]{16}|BEGIN [A-Z ]*PRIVATE KEY' $(git ls-files ':!arena/tasks'); then
  fail "a credential-shaped string is tracked (a test value: build it from pieces)"
  s=1
fi
[ $s = 1 ] || ok "no keys, sessions, raw transcripts or credentials tracked"

# The text that tells agents and maintainers what to do still matches the tree, and AGENTS.md
# stays under its byte cap (tests/textlint.py; its own test feeds it each thing it must reject).
if python3 tests/textlint.py; then ok "text: AGENTS.md under its cap; paths, settings and build steps in the docs exist"; else fail "stale or oversized text (tests/textlint.py)"; fi
selftest tests/textlint_test.sh "text check rejects what it should"

# What the code holds as a list or a number (tools, modes, keys, events, defaults), its page names, and no other.
if out=$(python3 tests/doclists.py --selftest 2>&1); then ok "lists in the docs are the code's: $out"
else echo "$out"; fail "a list in the docs is not the code's (tests/doclists.py)"; fi

# A new test has to fail without the change it is for (tests/proof.sh, in ./dev verify).
selftest tests/proof_test.sh "a test that proves nothing is told from one that does"

# CI runs the end-to-end suite as parts, in jobs of their own: every check is in one, and every part is a
# job that the merge and the release wait for.
selftest tests/parts_test.sh "every end-to-end check is in a CI part, every part in a job"

# tests/claims.txt: every sandbox promise in the docs names the check that proves it.
if python3 - <<'PY'
import sys
gone = []
n = 0
for i, line in enumerate(open("tests/claims.txt"), 1):
    if not line.strip() or line.startswith("#"):
        continue
    parts = [p.strip() for p in line.split(" | ")]
    if len(parts) != 3 or not all(parts):
        gone.append("  line %d: want 'file | check text | promise'" % i)
        continue
    n += 1
    try:
        found = parts[1] in open(parts[0], encoding="utf-8").read()
    except OSError:
        found = False
    if not found:
        gone.append("  line %d: no '%s' in %s (promise: %s)" % (i, parts[1], parts[0], parts[2]))
if gone or n == 0:
    print("tests/claims.txt: a sandbox promise has lost its check:\n" + "\n".join(gone))
sys.exit(1 if gone or n == 0 else 0)
PY
then ok "every sandbox promise in tests/claims.txt has its check"; else fail "sandbox promise without a check (tests/claims.txt)"; fi

# docs/safety.md is where bawl makes its promises: a change to it comes with a line in
# tests/claims.txt naming the check (3 of 9 agent runs on 2026-12-09 added a promise and no claim).
# Against the commit this branch left main at, so a later change on main is not held against it.
cbase=$(git rev-parse --verify -q origin/main || git rev-parse --verify -q main || true)
[ -z "$cbase" ] || cbase=$(git merge-base "$cbase" HEAD 2>/dev/null || true)

# No more comments and no more dropped errors in src/ than before: agents copy both (tests/newcode.py).
if [ -z "$cbase" ] && [ "${CI:-}" = true ]; then fail "no commit shared with main: tests/newcode.py has nothing to compare with"
elif [ -z "$cbase" ]; then echo "skip comments and dropped errors (no commit shared with main)"
elif out=$(python3 tests/newcode.py "$cbase" 2>&1); then ok "comments and dropped errors do not grow: $out"
else echo "$out"; fail "more comments or dropped errors in src (tests/newcode.py)"; fi

if [ ! -s docs/safety.md ]; then
  fail "no docs/safety.md (tests/lint.sh compares it with tests/claims.txt)"
elif ! grep -q '](docs/safety.md)' README.md; then
  fail "README does not link docs/safety.md"
elif [ -z "$cbase" ]; then
  echo "skip docs/safety.md vs claims (no main ref)"
elif [ "$(git show "$cbase:docs/safety.md" 2>/dev/null)" != "$(cat docs/safety.md)" ] && git diff --quiet "$cbase" -- tests/claims.txt; then
  fail "docs/safety.md changed but tests/claims.txt did not: name the check that proves the new promise"
else ok "docs/safety.md and tests/claims.txt move together"; fi

# arena/LOG.md: a decision that says "next: X" is a promise (the row is a Keep on condition that X
# gets measured). Four October promises were never followed up. After 14 days the row fails lint:
# edit its decision cell to say what happened (done: the row that measured it; dropped: why).
# From day 10 it is named here without failing: twice the deadline passed on main with no
# commit and main's CI went red; the warning lands in whatever branch runs lint that week.
if python3 - <<'PY'
import datetime, re, sys
today = datetime.date.today()
stale, soon = [], []
for n, line in enumerate(open("arena/LOG.md"), 1):
    if not line.startswith("| 20"):
        continue
    cells = line.strip().strip("|").split("|")
    try:
        day = datetime.date.fromisoformat(cells[0].strip()[:10])
    except ValueError:
        continue
    age = (today - day).days
    if re.search(r"\bnext:", cells[-1], re.I) and age >= 10:
        (stale if age > 14 else soon).append("  line %d (%s, %d days): %s" % (n, day, age, cells[-1].strip()[:100]))
if soon:
    print("WARN arena/LOG.md promises that fail lint after day 14 (measure it, or edit the decision cell now):\n" + "\n".join(soon))
if stale:
    print("arena/LOG.md promises older than 14 days (edit the decision cell: what happened?):\n" + "\n".join(stale))
sys.exit(1 if stale else 0)
PY
then ok "no arena/LOG.md promise older than 14 days"; else fail "stale promise in arena/LOG.md"; fi

# One author: no commit, tag or commit message names anyone but the project's own identity (GitHub's
# contributors list is built from them, and only a history rewrite takes a name back out). The same
# script is the commit-msg and pre-push hook; its own test feeds it each thing it must reject.
if bash tests/attribution.sh; then ok "attribution"; else fail "attribution (tests/attribution.sh)"; fi
selftest tests/attribution_test.sh "attribution check rejects what it should"

if [ "${CI:-}" != true ] && ! cmp -s tests/push_check.sh "$(git rev-parse --git-common-dir)/hooks/bawl/push_check.sh"; then
  echo "skip lint and unit tests before a push (not installed, or out of date, in this clone; tests/attribution.sh --install)"
fi

# Every BAWL_* setting the code reads is documented twice: a row in docs/settings.md's table and a
# mention in `bawl -h` (main.blood's usage text). Five drifted before this check existed.
# BAWL_RSS is the budget probe's own switch (tests/peak.sh), not a setting.
d=0
# A setting is any "BAWL_NAME" string of the program, whichever helper reads it.
read_vars=$(find src -name '*.blood' ! -name '*_tests.blood' -exec grep -ohE '"BAWL_[A-Z_]*[A-Z]"' {} + | tr -d '"' | sort -u)
# The usage text alone: all of main.blood also holds the lines that read the settings, which would
# make this half pass for them, whatever `bawl -h` said.
usage=$(sed -n '/^pub const usage: str = /,/^"#$/p' src/main.blood)
[ -n "$usage" ] || { fail "no 'pub const usage' text in src/main.blood (tests/lint.sh reads \`bawl -h\` from it)"; d=1; }
for v in $read_vars; do
  [ "$v" = BAWL_RSS ] && continue
  grep -q "^| \`$v\` |" docs/settings.md || { fail "$v is read by src/ but has no row in docs/settings.md"; d=1; }
  echo "$usage" | grep -qw "$v" || { fail "$v is read by src/ but \`bawl -h\` (main.blood usage) does not mention it"; d=1; }
done
# And the other way: a row for a setting nothing reads is a setting that was removed or misspelled.
for v in $(sed -n 's/^| `\(BAWL_[A-Z_]*\)` |.*/\1/p' docs/settings.md); do
  echo "$read_vars" | grep -qx "$v" || { fail "$v has a row in docs/settings.md but src/ does not read it"; d=1; }
done
[ $d = 1 ] || ok "every BAWL_* setting is in docs/settings.md and in bawl -h, and every row is a setting"

# arena/tasks and arena/qa hold task fixtures with planted bugs; they are not linted.
sh_files=$(git ls-files '*.sh' ':!arena/tasks' ':!arena/qa')
py_files=$(git ls-files '*.py' ':!arena/tasks')
[ -n "$sh_files" ] && [ -n "$py_files" ] || { fail "git ls-files found no scripts"; exit 1; }
if have shellcheck; then
  # shellcheck disable=SC2086
  if shellcheck -S warning $sh_files; then ok shellcheck; else fail shellcheck; fi
fi
if have ruff; then
  # Pyflakes and syntax errors only: unused names, undefined names, bad imports.
  # shellcheck disable=SC2086
  if ruff check --no-cache --quiet --select F,E9 $py_files; then ok ruff; else fail ruff; fi
fi
if have actionlint; then
  if actionlint; then ok actionlint; else fail actionlint; fi
fi

# The slash commands are written twice: the `commands` table in tui.blood (/help, the Tab picker, the
# did-you-mean note) and the if-chain of command() in tui_cmd.blood that runs them. A command in one and not
# the other is listed and does nothing, or works and is never shown. An alias is in a row's "(also /x, /y)".
if python3 - <<'PY'
import re, sys
table = re.search(r"^pub const commands: \[.*?\] = \[\n(.*?)^\]", open("src/tui.blood", encoding="utf-8").read(), re.S | re.M)
chain = re.search(r"^priv fn command\(.*?\{\n(.*?)^\}", open("src/tui_cmd.blood", encoding="utf-8").read(), re.S | re.M)
if not table or not chain:
    print("  no `pub const commands` table in tui.blood or no `priv fn command(` in tui_cmd.blood")
    sys.exit(1)
listed = set(re.findall(r'^ *\["(/[a-z]+)', table.group(1), re.M)) | {a for g in re.findall(r"also (/[a-z]+(?:, /[a-z]+)*)", table.group(1)) for a in g.split(", ")}
run = set(re.findall(r'(?:eql|starts_with|is_cmd)\(text, "(/[a-z]+)', chain.group(1)))
bad = ["  %s is in the commands table but command() does not run it" % c for c in sorted(listed - run)]
bad += ["  %s is run by command() but is not in the commands table" % c for c in sorted(run - listed)]
if bad or not listed:
    print("\n".join(bad))
sys.exit(1 if bad or not listed else 0)
PY
then ok "every slash command is both listed and run"; else fail "slash commands: the table and command() disagree (see above)"; fi

# The files a mistake in costs most: the sandbox, credential redaction, auth and TLS. A branch that
# changes one also changes its proof: its unit tests, or the suite that probes it. (A reviewer reads
# these diffs first; this puts a check beside each.) A change of comments alone needs none.
if [ -z "$cbase" ]; then
  echo "skip high-risk files vs tests (no main ref)"
else
  h=0
  for pair in "sandbox:tests/sandbox.sh tests/nosandbox.sh tests/claims.txt" "redact:tests/e2e.sh" "auth:tests/e2e.sh" "tls:tests/e2e.sh"; do
    m=${pair%%:*}
    for f in src/"$m".blood src/"$m"_*.blood; do
      case $f in *_tests.blood) continue ;; esac
      [ -e "$f" ] || continue
      git diff "$cbase" -- "$f" | grep -E '^[-+]' | grep -vE '^(\+\+\+|---)|^[-+][[:space:]]*(//.*)?$' | grep -q . || continue
      # shellcheck disable=SC2086 # one path per word
      git diff --quiet "$cbase" -- "src/$m*_tests.blood" ${pair#*:} || continue
      fail "$f changed over main with no test: change src/${m}*_tests.blood or ${pair#*:}"
      h=1
    done
  done
  [ $h = 1 ] || ok "high-risk files (sandbox, redact, auth, tls) change only with a test"
fi

# Each rule above fires on the mistake it names: tests/lint_test.sh plants one per rule in a
# scratch copy. It takes about a minute, so it runs in CI and when the lint itself has changed.
if [ -n "${BAWL_LINT_TEST:-}" ]; then
  echo "skip lint self-test (BAWL_LINT_TEST=$BAWL_LINT_TEST)"
elif [ "${CI:-}" = true ] || [ -z "$cbase" ] || ! git diff --quiet "$cbase" -- tests/lint.sh tests/lint_test.sh; then
  if bash tests/lint_test.sh >/dev/null 2>&1; then ok "every lint rule fires on its mistake"; else fail "tests/lint_test.sh (run it to see which rule no longer fires)"; fi
else
  echo "skip lint self-test (tests/lint.sh unchanged over main; CI runs it)"
fi

[ $rc = 0 ] && echo "LINT PASS"
exit $rc
