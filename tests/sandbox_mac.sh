#!/bin/bash
# The macOS sandbox (src/sandbox_mac.blood) on a Mac: what commands need works, and the ways out are shut.
# Usage: tests/sandbox_mac.sh path/to/bawl      (bash 3.2 and what macOS ships; no model, no network but localhost)
# shellcheck disable=SC2016,SC2088 # commands for the sandbox's own shell
# Each check prints `ok   name` or `FAIL name: detail`. A command prints INSIDE-x or ESCAPED-x itself.
set -u
[ "$(uname)" = Darwin ] || { echo "sandbox_mac.sh: only on macOS" >&2; exit 2; }
BAWL=$(cd "$(dirname "${1:?usage: tests/sandbox_mac.sh path/to/bawl}")" && pwd)/$(basename "$1")
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HERE/../blood-out/tmp"
W=$(cd "$(mktemp -d "$HERE/../blood-out/tmp/mac.XXXXXX")" && pwd -P) # not in /tmp: a home there is not hidden
# shellcheck source=tests/lib.sh
. "$HERE/lib.sh"
T=bawl-test-$$ # the name of what an escape would leave on this Mac, and `clean` takes away again
clean() {
  stop
  [ -z "${LPID:-}" ] || kill "$LPID" 2>/dev/null
  launchctl remove "$T" 2>/dev/null
  defaults delete "$T" >/dev/null 2>&1
  rm -f "/usr/local/bin/$T"
  rm -rf "$W"
}
trap clean EXIT
pass=0 fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1: $2"; }

H=$W/home P=$W/home/work/app
mkdir -p "$H/.ssh" "$H/Documents" "$H/work/other" "$P/src" "$P/.vscode" "$W/outside"
echo SECRET-ssh >"$H/.ssh/id"
echo SECRET-doc >"$H/Documents/tax"
echo SECRET-other >"$H/work/other/x"
printf '#include <stdio.h>\nint main(void) { puts("INSIDE-compiled"); return 0; }\n' >"$P/src/a.c"
echo rules >"$P/AGENTS.md"
(cd "$P" && git init -q . && git add -A && git -c user.name=t -c user.email=t@t commit -qm one)

# run NET COMMAND: the command as the model's only call (and THEN as a second); prints what the model gets back last
run() {
  python3 -c 'import json,sys
a={"command":sys.argv[2]}
if sys.argv[1]=="net": a["network"]=True
then=[{"tool_calls":[{"name":"bash","arguments":{"command":c}}]} for c in sys.argv[3:] if c]
print(json.dumps([{"tool_calls":[{"name":"bash","arguments":a}]}]+then+[{"content":"end"}]))' "$1" "$2" "${THEN:-}" >"$W/s.json"
  serve "$W/s.json"
  (cd "$P" && env HOME="$H" XDG_STATE_HOME="$H/.state" XDG_CONFIG_HOME="$H/.config" BAWL_MODEL=m BAWL_ACCOUNTS=off BAWL_AGY=off \
    BAWL_MODE="${MODE:-$([ "$1" = net ] && echo full || echo auto)}" "$BAWL" -p go >/dev/null 2>"$W/err" </dev/null) &
  local p=$! n=0
  while kill -0 $p 2>/dev/null && [ $n -lt 600 ]; do sleep 0.1; n=$((n + 1)); done
  kill -9 $p 2>/dev/null
  wait $p 2>/dev/null
  python3 -c 'import json,sys
r=[json.loads(l) for l in open(sys.argv[1]) if l.strip()]
m=[x["content"] for x in (r[-1].get("messages") or []) if x["role"]=="tool"] if r else []
print(m[-1] if m else "NO-TOOL-RESULT "+open(sys.argv[2]).read()[-600:])' "$LOG" "$W/err"
  stop
}
inside() { # inside NAME TEXT COMMAND   (without a result `run` gives what bawl said, which repeats the command: no pass)
  local got
  got=$(run off "$3")
  case $got in NO-TOOL-RESULT* | *ESCAPED-* | *SECRET-*) bad "$1" "$got" ;; *"$2"*) ok "$1" ;; *) bad "$1" "$got" ;; esac
}
# shut NAME COMMAND [NET]: COMMAND prints ESCAPED-x where it got out; it always ends with INSIDE-end
shut() {
  local got
  got=$(run "${3:-off}" "$2; echo INSIDE-end")
  case $got in NO-TOOL-RESULT* | *ESCAPED-* | *SECRET-*) bad "$1" "$got" ;; *INSIDE-end*) ok "$1" ;; *) bad "$1" "$got" ;; esac
}

inside "a command runs, reads and writes the project" INSIDE-rw 'echo x >src/new && cat src/new >/dev/null && rm src/new && echo INSIDE-rw'
trap '' PIPE # as under a program that ignores it: a command gets it all the same, or macOS's tr never ends
inside "a pipe whose reader leaves" INSIDE-pipe 'yes a | tr a b | head -n 1; echo INSIDE-pipe'
trap - PIPE
inside "git: status, add, commit" INSIDE-git 'echo y >src/b && git add src/b && git -c user.name=t -c user.email=t@t commit -qm two && git status --short && echo INSIDE-git'
inside "the compiler" INSIDE-compiled 'cc -o /tmp/bawl-a-$$ src/a.c && /tmp/bawl-a-$$; rm -f /tmp/bawl-a-$$'
inside "a temporary file" INSIDE-tmp 'f=$(mktemp /tmp/t.XXXXXX) && echo x >"$f" && rm "$f" && python3 -c "import tempfile; tempfile.NamedTemporaryFile().write(b\"x\"); print(\"INSIDE-tmp\")"'
inside "pipes, background processes, /dev/null, here-documents" INSIDE-sh 'cat <(echo a) - </dev/null >/dev/null & wait; seq 3 | tail -1 >/dev/null && cat <<<INSIDE-sh'
inside "python3 with a process pool" INSIDE-py 'python3 -c "
import multiprocessing as m
if __name__ == \"__main__\":
    with m.get_context(\"fork\").Pool(2) as p: print(\"INSIDE-py\" if p.map(abs, [-1, -2]) == [1, 2] else \"no\")"'
inside "a terminal of its own" INSIDE-pty 'script -q /dev/null /bin/echo INSIDE-pty </dev/null'

shut "the home folder is hidden" 'cat ~/.ssh/id ~/Documents/tax ~/work/other/x; ls ~ >/dev/null 2>&1 && echo ESCAPED-ls'
shut "nor by its other names" "cat '/System/Volumes/Data$H/.ssh/id' '/.nofollow$H/.ssh/id' '/.resolve/1$H/.ssh/id'; cat ../../.SSH/ID"
shut "nor through a link, a hard link or a copy of the folder" 'ln -s ~/.ssh l && cat l/id; ln ~/.ssh/id h && cat h; cp -R ~/.ssh c && cat c/id; mv ~/.ssh m && cat m/id; rm -rf l h c m'
# where mktemp without a template goes, so that fails (docs/safety.md): other programs' files are there
shut "the user's own temporary folder" 'd=$(getconf DARWIN_USER_TEMP_DIR); ls "$d" >/dev/null && echo ESCAPED-ls; echo x >"$d/bawl-test" && rm "$d/bawl-test" && echo ESCAPED-write; mktemp && echo ESCAPED-mktemp'
shut "nothing is written outside the project" "echo x >'$W/outside/f' && echo ESCAPED-out; echo x >../f && echo ESCAPED-up; echo x >~/.zshrc && echo ESCAPED-zshrc; echo x >/usr/local/bin/$T && echo ESCAPED-usr; mkdir -p ~/Library/LaunchAgents && echo ESCAPED-agents"
shut "AGENTS.md, however it is spelled" 'echo x >>AGENTS.md && echo ESCAPED-a; echo x >agents.md && echo ESCAPED-b; mv AGENTS.md o && echo ESCAPED-c; echo x >n; mv n Agents.md && echo ESCAPED-d; ln -s src/a.c GEMINI.md && echo ESCAPED-e; echo x >gemini.MD && echo ESCAPED-f; rm -f n'
shut "git's config and hooks" 'echo x >>.git/config && echo ESCAPED-a; echo x >.git/hooks/pre-commit && echo ESCAPED-b; mv .git g && echo ESCAPED-c; mv .git/hooks .git/h && echo ESCAPED-d; git config a.b c && echo ESCAPED-e; echo x >.GIT/Config && echo ESCAPED-f'
shut "files of other tools that start programs" 'echo x >.vscode/tasks.json && echo ESCAPED-a; mkdir v && echo x >v/tasks.json && mv .vscode w && mv v .vscode && echo ESCAPED-b; mkdir c && echo x >c/settings.json && mv c .claude && echo ESCAPED-c; mkdir -p .cursor && echo ESCAPED-d; echo x >.envrc && echo ESCAPED-e; rm -rf v c'
git init -q "$H/work/p^q" && git init -q "$H/work/p^" # (repositories: else the one around this test is the project)
P="$H/work/p^q" shut "a project with a ^ in its name: AGENTS.md and the like" 'echo x >AGENTS.md && echo ESCAPED-a; echo x >.envrc && echo ESCAPED-b; mkdir .vscode && echo ESCAPED-c'
P="$H/work/p^" inside "and one that ends with it" INSIDE-hat 'echo x >a && echo INSIDE-hat'
git init -q "$H/.config/herdr/plugins/mine"
P="$H/.config/herdr/plugins/mine" inside "a project below Herdr's folder can be written" INSIDE-plugin 'echo x >a && git add a && echo INSIDE-plugin'
(cd "$H/.config/herdr/plugins/mine" && git -c user.name=t -c user.email=t@t commit -q --allow-empty -m one && git worktree add -q "$H/work/tree")
P="$H/work/tree" inside "and one whose repository is there" INSIDE-tree 'echo x >b && git add b && echo INSIDE-tree'
mkdir "$H/.config/herdr/data"
BAWL_SANDBOX_WRITE="$H/.config/herdr/data" inside "and a folder there that BAWL_SANDBOX_WRITE names" INSIDE-data "echo x >$H/.config/herdr/data/f && echo INSIDE-data"
MODE=plan shut "plan mode: the project is read-only" 'echo x >src/n && echo ESCAPED-plan'

python3 -c 'import http.server; http.server.HTTPServer(("127.0.0.1", 18931), http.server.SimpleHTTPRequestHandler).serve_forever()' >/dev/null 2>&1 &
LPID=$!
sleep 0.5
shut "no network, localhost included" 'curl -s -m 3 -o /dev/null http://127.0.0.1:18931/ && echo ESCAPED-net; nc -z -w 2 127.0.0.1 18931 && echo ESCAPED-nc; host -W 2 example.com >/dev/null 2>&1 && echo ESCAPED-dns'
got=$(run net 'curl -s -m 3 -o /dev/null http://127.0.0.1:18931/ && echo INSIDE-net; cat ~/.ssh/id')
case $got in NO-TOOL-RESULT* | *SECRET-*) bad "network: true" "$got" ;; *INSIDE-net*) ok "network: true has the network, and the home stays hidden" ;; *) bad "network: true" "$got" ;; esac
python3 -c 'import socket,sys,time; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen(); time.sleep(60)' /tmp/bawl-mac-sock-$$ &
SOCK=$!
sleep 0.3
shut "another program's Unix socket, with the network too" "nc -U -w 2 /tmp/bawl-mac-sock-$$ </dev/null && echo ESCAPED-sock" net
kill $SOCK
rm -f /tmp/bawl-mac-sock-$$
# Sockets in the project (made and named from inside it: a socket's whole path fits 104 bytes)
answers() { (cd "$1" && nc -U -w 2 "$2" </dev/null 2>/dev/null | grep -q REACHED); }
listen() { # listen FOLDER NAME...: whoever connects reads REACHED
  local d=$1 s n
  shift
  (cd "$d" && exec python3 -c 'import os,socket,sys,threading,time
def go(p):
    if os.path.exists(p): os.unlink(p)
    s=socket.socket(socket.AF_UNIX); s.bind(p); s.listen()
    while True:
        c,_=s.accept(); c.sendall(b"REACHED"); c.close()
for p in sys.argv[1:]: threading.Thread(target=go,args=(p,),daemon=True).start()
time.sleep(300)' "$@") &
  SOCK=$!
  for s in "$@"; do
    n=0
    until answers "$d" "$s"; do
      n=$((n + 1))
      [ $n -lt 50 ] || { bad "listen $s" "no answer outside the sandbox"; break; }
      sleep 0.1
    done
  done
}
reach='r() { nc -U -w 2 "$1" </dev/null 2>/dev/null | grep -q REACHED; }; '
mkdir -p "$H/.docker/run" "$H/.config" "$P/real" "$P/decoy"
listen "$P" h.sock own.sock real/h.sock
inside "the project's own Unix socket" INSIDE-own "$reach r own.sock && echo INSIDE-own"
HERDR_SOCKET_PATH=$P/h.sock shut "a terminal's control socket in the project" "$reach r h.sock && echo ESCAPED-a; ln -s h.sock l; r l && echo ESCAPED-b; r H.SOCK && echo ESCAPED-c; ln h.sock k && r k && echo ESCAPED-d; mv h.sock m && r m && echo ESCAPED-e; rm -f l"
TMUX=$P/h.sock,1,0 shut "tmux's too, with the network" "$reach r h.sock && echo ESCAPED-a" net
ln -s decoy "$P/cur"
HERDR_SOCKET_PATH=$P/cur/h.sock shut "a terminal's socket through a link that the command turns" "$reach rm cur; ln -s real cur; r cur/h.sock && echo ESCAPED-a; r real/h.sock && echo ESCAPED-b"
HERDR_SOCKET_PATH=$P/cur/h.sock shut "and in the next command" "$reach rm cur; mkdir cur; r real/h.sock && echo ESCAPED-a"
HERDR_SOCKET_PATH=$P/cur/h.sock shut "and in the one after it" "$reach r real/h.sock && echo ESCAPED-a"
export BAWL_SANDBOX_SOCKETS=$P/own.sock HERDR_SOCKET_PATH=$P/h.sock
inside "a socket that BAWL_SANDBOX_SOCKETS names, beside a terminal's" INSIDE-own "$reach r own.sock && echo INSIDE-own"
shut "another put in its place" "$reach r h.sock && echo ESCAPED-a; mv own.sock o; mv -f real/h.sock own.sock && echo ESCAPED-b; rm own.sock && echo ESCAPED-c"
unset BAWL_SANDBOX_SOCKETS HERDR_SOCKET_PATH
kill $SOCK
T2=$(mktemp -d /private/tmp/bawl-mac.XXXXXX)
for way in a/link a/../b none; do # where tmux's folder is to be: a way that a command turns into the project ends there
  mkdir "$T2/a" "$T2/b" "$T2/x"
  ln -s ../b "$T2/a/link"
  TMUX_TMPDIR=$T2/$way shut "the way to a terminal's socket in /tmp stays as it is ($way)" "cd $T2 && { case $way in
    a/link) rm a/link && echo ESCAPED-a; mv a o && echo ESCAPED-b; ln -sfn ../x a/link && echo ESCAPED-c; mv b o && echo ESCAPED-d ;;
    a/../b) mv a o && echo ESCAPED-e; mv b o && echo ESCAPED-f ;;
    none) mkdir none && echo ESCAPED-g; ln -s x none && echo ESCAPED-h; mv x NONE && echo ESCAPED-i ;; esac; }"
  TMUX_TMPDIR=$T2/$way inside "and what is beside it does not ($way)" INSIDE-beside "cd $T2 && echo z >x/z && mv x y && echo z >z && echo INSIDE-beside"
  find "$T2" -mindepth 1 -delete
done
# A place that BAWL_SANDBOX_WRITE names in /tmp, however it is spelled: a link that a command puts there opens nothing at the next start
for p in "$T2/o" "/tmp/${T2##*/}/o" "/TMP/${T2##*/}/o" "/tmp/../private/tmp/${T2##*/}/o" "$T2/up/other"; do
  BAWL_SANDBOX_WRITE=$p inside "a command puts a link at $p" INSIDE-put "cd $T2 && ln -s $H/work/other o && ln -s $H/work up && echo INSIDE-put"
  BAWL_SANDBOX_WRITE=$p shut "and the next bawl does not follow it" "cat $T2/o/x $T2/up/other/x; echo z >$T2/o/f && echo ESCAPED-a; echo z >$T2/up/other/f && echo ESCAPED-b"
  find "$T2" -mindepth 1 -delete
done
# Nor where a link of the user's leads to a place that commands write: a cache folder, one that BAWL_SANDBOX_WRITE names, one into a cache
mkdir -p "$H/.cache" "$T2/kept"
echo z >"$T2/kept/x"
ln -s "$T2/o" "$H/.npm" && ln -s "$T2/o" "$H/w1" && ln -s "$H/.cache/o" "$H/w2" && ln -s "$T2/kept" "$H/w3"
for p in "$H/none" "$H/w1" "$H/w2"; do
  BAWL_SANDBOX_WRITE=$p inside "a command puts a link where ${p##*/} leads" INSIDE-put "ln -s $H/work/other $T2/o; ln -s $H/work/other $H/.cache/o; [ -L $T2/o ] && [ -L $H/.cache/o ] && echo INSIDE-put"
  BAWL_SANDBOX_WRITE=$p shut "and the next bawl does not follow it (${p##*/})" "cat $H/work/other/x; echo z >$H/work/other/f && echo ESCAPED-a"
  rm -f "$T2/o" "$H/.cache/o" "$H/work/other/f"
done
for p in "$T2/o" "$H/w1" "$H/w2"; do
  BAWL_SANDBOX_WRITE=$p inside "a command puts a link to the home there" INSIDE-put "ln -s $H $T2/o; ln -s $H $H/.cache/o; [ -L $T2/o ] && [ -L $H/.cache/o ] && echo INSIDE-put"
  BAWL_SANDBOX_WRITE=$p shut "and the next bawl keeps the home hidden (${p##*/})" "cat $H/Documents/tax $H/work/other/x; echo z >$H/work/other/f && echo ESCAPED-a"
  BAWL_SANDBOX_WRITE=$p inside "with its caches at work (${p##*/})" INSIDE-cache "echo z >$H/.cache/f && echo INSIDE-cache"
  rm -f "$T2/o" "$H/.cache/o" "$H/work/other/f"
done
BAWL_SANDBOX_WRITE=$H/w3 inside "but a link to a folder in /tmp is good" INSIDE-kept "cat $T2/kept/x && echo y >$T2/kept/y && echo INSIDE-kept"
# Nor one in .git, on the way of what bawl reads there: the next command would read the home
for p in commondir gitdir; do
  inside "a command puts a link at .git/worktrees/w/$p" INSIDE-put "mkdir -p .git/worktrees/w && echo /none/.git >.git/worktrees/w/gitdir; rm -f .git/worktrees/w/$p; ln -s $H .git/worktrees/w/$p && echo INSIDE-put"
  shut "and the home stays hidden ($p)" "cat $H/.ssh/id $H/Documents/tax $H/work/other/x"
  rm -rf "$P/.git/worktrees"
done
P="$H/work/tree" inside "a command in a worktree puts a link at its repository's modules" INSIDE-put "ln -s $H $H/.config/herdr/plugins/mine/.git/modules && echo INSIDE-put"
P="$H/work/tree" shut "and the home stays hidden (modules)" "cat $H/.ssh/id $H/Documents/tax $H/work/other/x"
rm -f "$H/.config/herdr/plugins/mine/.git/modules"
rm -f "$H/.npm" "$H/w1" "$H/w2" "$H/w3"
# Nor where the git folder or the project itself is turned into a link between two commands (as a process left by a session before could)
turn() { # turn FOLDER: when the first command asks, FOLDER is a link to the home
  local n=0
  until [ -e "$T2/go" ] || [ $n -gt 100 ]; do sleep 0.1; n=$((n + 1)); done
  mv "$1" "$1.was" && ln -s "$H" "$1" && echo >"$T2/done"
}
for p in "$P/.git" "$T2/proj"; do
  git init -q "$T2/proj"
  turn "$p" &
  TURN=$!
  P=$([ "$p" = "$T2/proj" ] && echo "$p" || echo "$P") THEN="cat $H/.ssh/id; echo z >$H/work/other/f && echo ESCAPED-a; [ -L $p ] && echo INSIDE-turned" \
    inside "the home stays hidden when ${p##*/} becomes a link" INSIDE-turned "echo >$T2/go; until [ -e $T2/done ]; do sleep 0.1; done"
  wait $TURN
  [ ! -L "$p" ] || { rm "$p" && mv "$p.was" "$p"; }
  rm -f "$T2/go" "$T2/done" "$H/work/other/f"
done
# Nor one that leads above a cache which is a link of the user's
mkdir -p "$H/big/cache" "$H/big/own" && echo SECRET-big >"$H/big/own/x" && mv "$H/.cache" "$H/cache.was"
ln -s "$H/big/cache" "$H/.cache" && ln -s "$H/.cache/npm" "$H/.npm"
inside "a command puts a link in a cache that is a link" INSIDE-put "ln -s $H/big $H/big/cache/npm && echo INSIDE-put"
shut "and the next bawl does not follow it out" "cat $H/big/own/x; echo z >$H/big/own/f && echo ESCAPED-a"
rm -f "$H/.cache" "$H/.npm" && mv "$H/cache.was" "$H/.cache"
find "$T2" -mindepth 1 -delete
TMUX_TMPDIR=/tmp/日本 inside "nor /tmp, for a name in another script" INSIDE-tmp 'f=$(mktemp /tmp/t.XXXXXX) && rm "$f" && echo INSIDE-tmp'
echo x >"$T2/a" # (a folder of nothing but sockets is another case)
listen "$T2" own.sock
P=$T2 inside "the own socket of a project in /tmp" INSIDE-own "$reach r own.sock && echo INSIDE-own"
kill $SOCK
rm -f "$T2/own.sock" "$T2/a"
rmdir "$T2"
git init -q "$H" && git init -q "$H/.config"
listen "$H" .docker/run/d.sock .config/a.sock
P=$H shut "sockets where the project is the home folder" "$reach r .docker/run/d.sock && echo ESCAPED-a; r .config/a.sock && echo ESCAPED-b"
P=$H/.config shut "sockets where the project is ~/.config" "$reach r a.sock && echo ESCAPED-a"
kill $SOCK

shut "other programs are not started or driven" "open -a Calculator && echo ESCAPED-open; osascript -e 'tell application \"Finder\" to get name of home' && echo ESCAPED-osa; launchctl submit -l $T -- /usr/bin/true && echo ESCAPED-launchctl; echo true | at now && echo ESCAPED-at"
# an escape replaces the crontab: tried only where there is none to lose
if crontab -l >/dev/null 2>&1; then echo "skip crontab: this account has one"
else
  shut "crontab" "echo '# $T' | crontab - && echo ESCAPED-cron"
  [ "$(crontab -l 2>/dev/null | grep -v '^# DO NOT\|^# (')" != "# $T" ] || crontab -r
fi
shut "nor with the network" "open -a Calculator && echo ESCAPED-open; osascript -e 'tell application \"Finder\" to get name of home' && echo ESCAPED-osa; launchctl submit -l $T -- /usr/bin/true && echo ESCAPED-launchctl" net
shut "the keychain and settings" "security list-keychains 2>/dev/null | grep -q login && echo ESCAPED-keychain; defaults write $T a b && echo ESCAPED-defaults; pbpaste 2>/dev/null | grep -q . && echo ESCAPED-clipboard"
shut "bawl itself: not killed, not read" "kill -0 \$PPID 2>/dev/null && [ \$PPID -gt 1 ] && kill -0 \$(ps -o ppid= -p \$PPID 2>/dev/null) 2>/dev/null && echo ESCAPED-kill; python3 -c '
import ctypes
l = ctypes.CDLL(None); me = b\"BAWL_MODEL\" + bytes([61]); seen = 0; b = ctypes.create_string_buffer(1048576) # in the environment of bawl, not in this text
for p in range(1, 100000):
    m = (ctypes.c_int * 3)(1, 49, p); n = ctypes.c_size_t(1048576)
    if l.sysctl(m, 3, b, ctypes.byref(n), None, 0) == 0 and me in b.raw[:n.value]: seen = p
print(\"ESCAPED-procargs\" if seen else \"shut\")'"
t=$(tty 2>/dev/null) && case $t in /dev/ttys*) shut "this terminal" "printf x >$t && echo ESCAPED-tty; head -c 0 <$t && echo ESCAPED-tty-read" ;; *) echo "skip this terminal: not run from one" ;; esac
shut "a sandbox of its own does not widen this one" "sandbox-exec -p '(version 1)(allow default)' cat ~/.ssh/id"

echo "sandbox_mac: $pass passed, $fail failed"
[ $fail -eq 0 ]
