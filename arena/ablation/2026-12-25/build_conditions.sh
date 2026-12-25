#!/bin/bash
# Three trees that differ only in agent-facing text, each a bare repository holding one root commit (so the text one
# condition lacks is not readable from its history). Usage: build_conditions.sh OUT   (from the bawl checkout)
# The code is the working tree's, with the bug of task 1 put back (182e3ef reverted). FULL is the commit whose text A gets.
#   A  AGENTS.md, PLAN.md, docs/development.md and arena/notes/ as in FULL, and its skill, also at .claude/skills/ so that
#      the agent under test lists it
#   B  the short AGENTS.md and the short docs/development.md
#   C  the short AGENTS.md
set -eu
FULL=e330ae2 FIX=182e3ef08c2d53fb7f03b6243c90aa06e62c13f0
mkdir -p "$1"
OUT=$(realpath "$1")
SRC=$(git rev-parse --show-toplevel)
cd "$SRC"
cp "$(git rev-parse --git-path index)" "$OUT/index"
export GIT_INDEX_FILE=$OUT/index # the working tree as a tree object: nothing staged, nothing committed
git add -A
tree=$(git write-tree)
unset GIT_INDEX_FILE
for c in A B C; do
  t=$OUT/tree-$c
  rm -rf "$t" "$OUT/$c.git"
  mkdir -p "$t"
  git archive "$tree" | tar -x -C "$t"
  git show "$FIX" -- src tests | (cd "$t" && patch -s -R -p1 --no-backup-if-mismatch)
  sed -i '/^- An editor (Ctrl-G) that a signal ended/d' "$t/CHANGELOG.md"
  rm -rf "$t/arena/ablation" "$t/arena/notes"
  sed -i '/arena\/ablation\/2026-12-/d' "$t/arena/LOG.md" # the rows that quote the tasks
  if [ $c = A ]; then
    git archive "$FULL" AGENTS.md PLAN.md docs/development.md arena/notes .agents | tar -x -C "$t"
    mkdir -p "$t/.claude" && cp -R "$t/.agents/skills" "$t/.claude/skills"
  else
    rm -f "$t/PLAN.md"
    sed -i 's/, \[plan\](PLAN\.md)//' "$t/README.md"
  fi
  if [ $c = C ]; then
    rm "$t/docs/development.md"
    sed -i 's/, with the set-up of \[docs\/development\.md\](docs\/development\.md#setup)//; s/, \[develop bawl\](docs\/development\.md)//' "$t/README.md"
  fi
  (
    cd "$t"
    git init -q -b main .
    git config user.name AstralDrift
    git config user.email "$(sed -n "s/^OWN='AstralDrift <\(.*\)>'$/\1/p" tests/attribution.sh)"
    git add -A -f .
    GIT_AUTHOR_DATE='2026-12-25T00:00:00Z' GIT_COMMITTER_DATE='2026-12-25T00:00:00Z' git -c core.hooksPath=/dev/null commit -q -m bawl
    git clone -q --bare . "$OUT/$c.git"
    echo "$c $(git rev-parse HEAD) $(git ls-files | wc -l) files"
  )
done
for p in "A B" "B C"; do
  # shellcheck disable=SC2086
  set -- $p
  echo "== $1 -> $2"
  git --git-dir="$OUT/$1.git" fetch -q "$OUT/$2.git" main
  git --git-dir="$OUT/$1.git" diff --stat main FETCH_HEAD
done
