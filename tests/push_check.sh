#!/bin/bash
# The hooks of a clone. commit-msg: tests/attribution.sh on the message. pre-push: tests/attribution.sh,
# then lint and the unit tests on the tip of every branch pushed, so that a mistake CI would report in
# minutes stops here in seconds. git push --no-verify goes around it; CI remains the authority.
# Usage: tests/push_check.sh --install     (tests/attribution.sh --install is the same) never replaces a
#                                          hook it did not write
#        tests/push_check.sh --uninstall   takes them out again
#        push_check.sh REMOTE              as the hook, git's lines on stdin (local-ref sha remote-ref remote-sha)
#
# The commit is checked, not the working tree, which may hold other changes. It may be a contributor's,
# and lint.sh, the scripts and the tests are its code: they run in bubblewrap, in a throwaway clone, with no
# network, no home folder, no /run, and nothing to write but that clone and a cache of its own. The tools
# are the ones --install found: nothing of the commit chooses them (a mise.toml can run commands), and no
# git command runs in the clone once the commit's code has. Without bubblewrap nothing of it runs.
set -u
top=$(git rev-parse --show-toplevel) || exit 2
common=$(cd "$(git rev-parse --git-common-dir)" && pwd) || exit 2
hooks=$common/hooks
own=$hooks/bawl       # what the hooks run. An older branch's lint compares its own attribution.sh with
                     # hooks/attribution.sh, so a copy there from the older installer stays as it is
state=$common/bawl-push # the cache and the throwaway clones; on this disk, since unit tests check locks on it

# shellcheck disable=SC2016 # the hook's text
body() { # the hook NAME as --install writes it
  case $1 in
  commit-msg) printf '#!/bin/sh\nexec "$(dirname "$0")/bawl/attribution.sh" --msg "$1"\n' ;;
  pre-push) printf '#!/bin/sh\nexec "$(dirname "$0")/bawl/push_check.sh" "$@"\n' ;;
  esac
}
ours() { # ours NAME: no hook is there, or one bawl wrote
  local f=$hooks/$1
  [ ! -L "$f" ] || return 1
  [ -e "$f" ] || return 0
  body "$1" | cmp -s - "$f" && return 0
  body "$1" | sed 's,/bawl/,/awl/,' | cmp -s - "$f" && return 0 # from when bawl was called awl
  case $(sha256sum <"$f") in # as attribution.sh --install wrote them before this script had the installer
  a92fc9d49596e2f6569a8fb76aac5ace1d9c54f194318edfe60d47474a314331* | bbd19a24daa28de39833ab84d4de5aa9f26f62445bc9620d029f3b2ce51d3c08*) ;;
  *) return 1 ;;
  esac
}

pin() { sed -n 's/^ *toolchain: "\([0-9A-Za-z.+-]*\)"$/\1/p' | head -n 1; } # the Blood version of a package.blood

case "${1:-}" in
--install)
  path=$(git config core.hooksPath || true)
  [ -z "$path" ] || [ "$path" = "$hooks" ] || {
    echo "push_check: nothing installed: core.hooksPath is $path, so git does not run this clone's own hooks. To have them here: git config core.hooksPath '$hooks', then install again" >&2
    exit 1
  }
  for h in commit-msg pre-push; do
    ours $h || { echo "push_check: nothing installed: $hooks/$h is not bawl's. Move it away, then install again" >&2; exit 1; }
  done
  mkdir -p "$own" || exit 1
  # the real files of the tools: a mise shim would read the mise.toml of wherever it is run
  for t in shellcheck ruff actionlint; do
    p=
    if command -v mise >/dev/null; then p=$(cd "$top" && mise which "$t" 2>/dev/null); fi
    p=${p:-$(command -v "$t")} && p=$(realpath "$p") && [ "$(basename "$p")" != mise ] && printf '%s\t%s\n' "$t" "$p"
  done >"$own/tools"
  blood=$HOME/.blood/toolchains/v$(pin <"$top/package.blood")
  [ ! -x "$blood/blood" ] || printf 'blood\t%s\n' "$blood" >>"$own/tools"
  for f in attribution push_check; do
    # by a rename: a hook that is running keeps reading the file it started with
    cp "$top/tests/$f.sh" "$own/$f.new" && chmod +x "$own/$f.new" && mv "$own/$f.new" "$own/$f.sh" || exit 1
  done
  for h in commit-msg pre-push; do
    { body $h >"$hooks/$h" && chmod +x "$hooks/$h"; } || exit 1
  done
  rm -rf "${hooks:?}/awl" "${common:?}/awl-push"
  echo "push_check: commit-msg and pre-push hooks installed in $hooks; a push runs lint and the unit tests"
  grep -q '^blood	' "$own/tools" || echo "push_check: but the Blood that package.blood pins was not found: install it (docs/development.md), then run this again"
  exit 0
  ;;
--uninstall)
  for h in commit-msg pre-push; do
    ! ours $h || rm -f "${hooks:?}/${h:?}"
  done
  rm -rf "${hooks:?}/bawl" "${common:?}/bawl-push"
  if grep -qs "^OWN='AstralDrift " "$hooks/attribution.sh"; then rm -f "${hooks:?}/attribution.sh"; fi
  echo "push_check: bawl's hooks are gone from $hooks"
  exit 0
  ;;
esac

T=
scrap() { [ -z "$T" ] || rm -rf "${T:?}"; } # the throwaway clone
stop() {
  # a write that fails says why, whatever the check made of it (df does not show a quota)
  if [ -n "$T" ] && ! head -c 32M /dev/zero 2>/dev/null >"$T/room"; then echo "pre-push: no space left for the check in $state (a full disk, or your quota): free some, then push again" >&2; fi
  echo "pre-push: STOPPED, nothing was pushed: $*" >&2
  echo "pre-push: git push --no-verify pushes anyway (CI runs the same checks)" >&2
  exit 1
}

refs=$(cat)
# git's open connection to the remote and whatever else the caller left open: not for the commit's code
fds=/proc/$$/fd
[ -d "$fds" ] || fds=/dev/fd # macOS
for f in "$fds"/*; do
  f=${f##*/}
  case $f in [012] | 255 | *[!0-9]*) ;; *) eval "exec $f>&-" ;; esac # 255: bash reads this script there
done
all=$(printf '%s\n' "$refs" | awk '$2 !~ /^0*$/ {print $2}') # all zeros: the ref is deleted
[ -n "$all" ] || exit 0
# shellcheck disable=SC2086 # one argument per pushed commit
"$own/attribution.sh" $all || exit 1

known=(--remotes)
if [ -n "${1:-}" ] && git config --get "remote.$1.url" >/dev/null; then known=("--remotes=$1"); fi
commits=$(printf '%s\n' "$refs" | while read -r _ sha ref _; do
  case $sha in ('' | *[!0]*) ;; (*) continue ;; esac
  case $ref in (refs/heads/*) ;; (*) continue ;; esac # a tag: the release gate asks CI about its commit
  [ -z "$(git rev-list -n 1 "$sha" --not "${known[@]}")" ] || echo "$sha"
done | sort -u)
[ -n "$commits" ] || exit 0

name=$(git config user.name)
mail=$(git config user.email)
main=$(git rev-parse --verify -q refs/remotes/origin/main || true)
has() { git cat-file -e "$sha:$1" 2>/dev/null; }
mkdir -p "$state/cache" || stop "cannot write in $state"
for d in "$state"/push.*; do # left by a check that was killed; the name holds its process id
  p=${d##*/push.}
  [ ! -d "$d" ] || kill -0 "${p%%.*}" 2>/dev/null || rm -rf "${d:?}"
done
if [ "$(du -sm "$state/cache" | cut -f1)" -ge 2000 ]; then rm -rf "${state:?}/cache" && mkdir "$state/cache"; fi # the compiler's store only grows
trap scrap EXIT
trap 'exit 130' INT TERM HUP

tool() { awk -F'\t' -v t="$1" '$1 == t {print $2}' "$own/tools" 2>/dev/null; }
tools=() # each tool's file, and Blood's own folder; none of the folders they are in
[ ! -x "$(tool blood)/blood" ] || tools+=(--ro-bind "$(tool blood)" /opt/blood)
for t in shellcheck ruff actionlint; do
  [ ! -x "$(tool $t)" ] || tools+=(--ro-bind "$(tool $t)" "/bawl-tools/$t")
done
# env -i, not --clearenv: bubblewrap is process 1 in there, and the commit's code can read what it was started with
box=(env -i "$(command -v bwrap)" --unshare-all --die-with-parent --new-session --ro-bind /usr /usr --ro-bind /etc /etc
  --ro-bind-try /nix /nix --proc /proc --dev /dev --tmpfs /tmp --tmpfs /var/tmp --tmpfs "$HOME") # /var/tmp: tests of folders outside /tmp
for d in /bin /sbin /lib /lib64; do
  if [ -L "$d" ]; then box+=(--symlink "$(readlink "$d")" "$d"); elif [ -d "$d" ]; then box+=(--ro-bind "$d" "$d"); fi
done
if ! command -v bwrap >/dev/null; then boxed="bubblewrap is not installed"
elif ! "${box[@]}" /usr/bin/env true 2>/dev/null; then boxed="bubblewrap cannot start here (docs/safety.md)"
else boxed=yes; fi

# git with none of the user's settings, which can name programs to run on the commit's files (a filter, a hook, a
# monitor), and none of a hook's GIT_DIR and the like, with which it would act on this clone
clean() { env -i PATH="$PATH" HOME="$T" GIT_CONFIG_NOSYSTEM=1 GIT_ATTR_NOSYSTEM=1 "$@"; }
inside() { # inside COMMAND...: in the throwaway clone, in the sandbox
  "${box[@]}" "${tools[@]}" "${borrowed[@]}" --bind "$T/bawl" "$T/bawl" --bind "$state/cache" "$state/cache" \
    --chdir "$T/bawl" --setenv HOME "$HOME" --setenv PATH "/opt/blood:/bawl-tools:/usr/local/bin:/usr/bin:/bin" --setenv LANG C.UTF-8 \
    --setenv BLOOD_DB "$state/cache/blood" \
    --setenv BAWL_LINT_TEST 1 "$@" # BAWL_LINT_TEST: without the lint rules' own tests, which run in CI
}
# no terminal escapes from a commit
plain() { LC_ALL=C tr -d '\000-\010\013-\037\177' <"$T/out" | LC_ALL=C sed 's/\xc2[\x80-\x9f]//g'; }
check() { # check WHAT HOW COMMAND...: silent when it passes, its output and how to run it when not
  local what=$1 how=$2 t0=$SECONDS
  shift 2
  if "$@" >"$T/out" 2>&1 </dev/null; then
    echo "pre-push: ok   $what ($((SECONDS - t0)) s)"
    plain | grep '^skip ' | grep -v '^skip lint self-test' | sed 's/^/pre-push:      /'
    return 0
  fi
  plain | tail -n 60 >&2
  stop "$what failed on commit $at (above). Run it yourself: $how"
}

for sha in $commits; do
  at=$(git rev-parse --short "$sha")
  blood=$(tool blood)/blood
  want=$(git show "$sha:package.blood" 2>/dev/null | pin)
  if [ -n "$want" ]; then
    [ -x "$blood" ] || stop "no Blood here, and this commit needs $want: \`blood toolchain install $want\`, then tests/push_check.sh --install"
    got=$(cd / && "$blood" --version 2>&1 | awk '{print $2}')
    [ "$got" = "$want" ] || stop "the Blood found at install says '$got', and this commit needs $want: \`blood toolchain install $want\`, then tests/push_check.sh --install"
  fi
  # a new clone for each commit: the last one's .git is whatever that commit's code left there
  scrap
  T=$(mktemp -d "$state/push.$$.XXXXXX") || stop "cannot write in $state"
  printf '[safe]\n\tdirectory = *\n' >"$T/.gitconfig" # this clone may belong to another user, as git push allowed
  (
    clean git clone -q --shared --no-checkout --template= "$common" "$T/bawl" && cd "$T/bawl" || exit 1
    clean git config user.name "$name"
    clean git config user.email "$mail"
    [ -z "$main" ] || clean git update-ref refs/remotes/origin/main "$main" || exit 1 # what lint compares with, as in this clone
    mkdir -p .git/hooks
    clean git checkout -qf "$sha"
  ) || stop "cannot check out $at in $state"
  borrowed=() # the objects of this clone, and of any it borrows from
  while read -r d; do borrowed+=(--ro-bind "$d" "$d"); done < <(clean git -C "$T/bawl" count-objects -v | sed -n 's/^alternate: //p')

  if [ "$boxed" != yes ]; then
    echo "pre-push: $boxed, so nothing of commit $at is run: lint and the unit tests are left to CI"
    continue
  fi
  echo "pre-push: checking commit $at: lint and unit tests, 2 to 3 minutes"
  if has tests/lint.sh; then
    # its own hooks first, for its lint to compare with
    # shellcheck disable=SC2016
    check lint "./dev lint" inside sh -c 'if grep -qs -- "^--install)" tests/attribution.sh; then bash tests/attribution.sh --install >/dev/null; fi; exec sh tests/lint.sh'
  else
    echo "pre-push: skip lint (commit $at has no tests/lint.sh)"
  fi
  if has dev; then
    check "unit tests" "./dev test" inside ./dev test
  else
    echo "pre-push: skip unit tests (commit $at has no ./dev)"
  fi
done
