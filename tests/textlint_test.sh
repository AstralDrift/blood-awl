#!/bin/bash
# tests/textlint.py rejects what it says it rejects: each case is a throwaway tree holding one
# stale or oversized piece of text. Usage: tests/textlint_test.sh
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
rc=0
tree() { # a small tree every rule passes on, cwd inside it
  rm -rf "$T/r" && mkdir -p "$T/r/src" "$T/r/docs" "$T/r/tests" && cd "$T/r" || exit 2
  printf 'let k = getenv(a, "BAWL_URL")\nlet n = num(a, "BAWL_CTX", 0)\n' >src/main.blood
  printf 'case "$cmd" in\ncheck | e2e) build ;;\ntest) exec x ;;\nesac\n' >dev
  echo '- Commit or push only when the user asks.' >AGENTS.md
  # shellcheck disable=SC2016 # the backticks are markdown
  printf 'Set `BAWL_URL` and `BAWL_CTX`, run `./dev test`. See `src/main.blood:1` and [the guide](docs/guide.md).\n' >README.md
  echo 'Back to [the README](../README.md#top).' >docs/guide.md
  printf 'o.add("{\\"version\\":1,\\"steps\\":");\n' >src/summary.blood
  # shellcheck disable=SC2016
  printf '# Embedding\n\n## Run summary\n\n| Field | Meaning |\n|---|---|\n| `version` | 1 |\n| `steps` | replies |\n\n## Next\n\n`other`\n' >docs/embedding.md
}
expect() { # expect pass|fail NAME [TEXT the output must hold]
  local out got
  out=$(python3 "$HERE/textlint.py" 2>&1)
  got=$?
  if { [ "$1" = pass ] && [ $got = 0 ]; } || { [ "$1" = fail ] && [ $got != 0 ] && case "$out" in *"${3:-}"*) true ;; *) false ;; esac; }; then
    echo "ok  $2"
  else
    echo "FAIL $2: exit $got, output: $out"
    rc=1
  fi
}

tree
expect pass "a tree whose text matches it passes"

tree
head -c 129 /dev/zero | tr '\0' 'x' >AGENTS.md
expect fail "an AGENTS.md over the cap is rejected" "AGENTS.md is 129 B, over the 128 B cap"

tree
head -c 128 /dev/zero | tr '\0' 'x' >AGENTS.md
expect pass "an AGENTS.md at the cap passes"

tree
# shellcheck disable=SC2016
echo 'The loop lives in `src/gone.blood`.' >PLAN.md
expect fail "a path to a file that is gone is rejected" 'PLAN.md names `src/gone.blood`, which does not exist'

tree
echo 'See [setup](setup.md).' >>docs/guide.md
expect fail "a relative link to nothing is rejected" "docs/guide.md links to setup.md, which does not exist"

tree
# shellcheck disable=SC2016
echo 'Set `BAWL_COMPACT=summary` for the old path.' >>docs/guide.md
expect fail "a setting src/ does not read is rejected" "docs/guide.md names BAWL_COMPACT, which src/ does not read"

tree
# shellcheck disable=SC2016
echo 'Run `./dev bench` first.' >>README.md
expect fail "a command that does not exist is rejected" 'README.md names `./dev bench`, which ./dev does not have'

tree
# shellcheck disable=SC2016
echo 'Results go to `arena/results/<ts>/` under `arena/results/`; see https://example.com/x.md and `tests/*.sh`.' >>README.md
expect pass "placeholders, globs, web links and run output folders are not paths"

tree
echo 'o.add(",\"duration_ms\":");' >>src/summary.blood
expect fail "a summary field the contract does not name is rejected" 'src/summary.blood writes "duration_ms", which docs/embedding.md'"'"'s Run summary does not name'

tree
# shellcheck disable=SC2016
sed -i 's/^## Next/| `model` | the model |\n\n## Next/' docs/embedding.md
expect fail "a documented summary field the code does not write is rejected" 'lists `model`, which src/summary.blood does not write'

tree
printf '%s\n' 'See [the site](https://example.com/x.md), [mail](mailto:a@example.com) and [below](#here).' '## Here' >>README.md
expect pass "web, mail and same-page links are not files"

tree
# shellcheck disable=SC2016
echo 'Once per clone: `bash tests/gone.sh --install`.' >>README.md
expect fail "a path inside a command is checked" 'README.md names `tests/gone.sh`, which does not exist'

tree
# shellcheck disable=SC2016
echo 'See `docs/gone.md`.' >>README.md
expect fail "a path under docs/ is checked" 'README.md names `docs/gone.md`, which does not exist'

tree
# shellcheck disable=SC2016
echo 'See `src/main.blood:12:5`, `src/main.blood:3-9`, `src/main.blood#L3`, `tests/te?t.sh`, `tests/[a-z].sh` and (`src/main.blood`).' >>README.md
expect pass "line and column numbers, anchors and globs are not part of a path"

tree
# shellcheck disable=SC2016
echo 'Every `BAWL_C*` setting. `HEARTH_BAWL_CHECK` is not ours.' >>README.md
expect pass "a prefix some setting has, and another program's variable, are not settings"

tree
# shellcheck disable=SC2016
echo 'Every `BAWL_GONE_*` setting.' >>README.md
expect fail "a prefix no setting has is rejected" "README.md names BAWL_GONE_, which src/ does not read"

tree
# shellcheck disable=SC2016
echo 'Set `BAWL_H2`.' >>README.md
expect fail "a setting with a digit in its name is checked" "README.md names BAWL_H2, which src/ does not read"

tree
echo 'let v = flag("BAWL_H2")' >>src/main.blood
# shellcheck disable=SC2016
echo 'Set `BAWL_H2`.' >>README.md
expect pass "a setting read through any helper counts as read"

tree
# shellcheck disable=SC2016
echo 'Run `./dev test-all`.' >>README.md
expect fail "a command with a hyphen is checked whole" 'README.md names `./dev test-all`, which ./dev does not have'

tree
sed -i 's/^## Run summary/## Summary/' docs/embedding.md
expect fail "a contract with no Run summary section is rejected" 'docs/embedding.md has no "## Run summary" section'

tree
echo 'o.add(",\"p50_ms\":");' >>src/summary.blood
expect fail "a summary field with a digit in its name is checked" 'src/summary.blood writes "p50_ms"'

tree
printf '\n## The `x` part, twice\n\nSee [it](#the-x-part-twice) and [the summary](docs/embedding.md#run-summary).\n' >>README.md
expect pass "a link to a heading that is there"

tree
echo 'See [it](docs/embedding.md#run-sumary).' >>README.md
expect fail "a link to a heading that is gone" "README.md links to #run-sumary, a heading docs/embedding.md does not have"

tree
# shellcheck disable=SC2016
echo '| ui | `noSuchName` slices out of range. |' >docs/known-defects.md
expect fail "a defect in code that is gone" 'docs/known-defects.md names `noSuchName`, which is not in src/'

tree
# shellcheck disable=SC2016
echo 'See `env_ok` in `src/main.blood`.' >>README.md
expect fail "a function that moved to another file" 'README.md says `env_ok` is in src/main.blood, which does not name it'

tree
mkdir -p .agents/skills/x
# shellcheck disable=SC2016
echo 'Run `tests/gone.sh`.' >.agents/skills/x/SKILL.md
expect fail "a skill that names a file that is gone" '.agents/skills/x/SKILL.md names `tests/gone.sh`, which does not exist'

# A rule whose source moved or changed shape fails; it does not pass having checked nothing.
tree
mv src/summary.blood src/report.blood
expect fail "a summary writer that moved is rejected" "src/summary.blood is missing"

tree
rm docs/embedding.md
expect fail "a contract that moved is rejected" "docs/embedding.md is missing"

tree
echo 'writeFields(o, fields);' >src/summary.blood
expect fail "a summary writer in which no key is found is rejected" "no summary key found in src/summary.blood"

tree
echo 'const k = env.get(.url);' >src/main.blood
expect fail "a src/ in which no setting is found is rejected" "no BAWL_* setting found in src/"

tree
echo ':' >dev
expect fail "a ./dev in which no command is found is rejected" "no command found in ./dev"

tree
rm dev
expect fail "a missing ./dev is rejected" "no command found in ./dev"

exit $rc
