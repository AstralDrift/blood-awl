#!/bin/bash
# What bawl does without a working sandbox: it never runs the model's commands unsandboxed on
# its own. With BAWL_SANDBOX unset, bawl -p stops before its first request (exit 2) and says why;
# BAWL_SANDBOX=on runs anyway and refuses each command. Usage: tests/nosandbox.sh [path/to/bawl] [off blocked missing]
#   off      BAWL_SANDBOX=off: the user's choice; commands run, the env allowlist still applies
#   blocked  bwrap is there but cannot start (user namespaces refused): -p stops, or commands are refused
#   missing  no /usr/bin/bwrap (run this one on a host without bubblewrap): -p stops, or commands are refused
# Default: off blocked.
set -u
BAWL=$(realpath "${1:-blood-out/bawl}")
HERE=$(cd "$(dirname "$0")" && pwd)
shift
[ $# -gt 0 ] || set -- off blocked
mkdir -p "$HERE/../blood-out/tmp"
W=$(mktemp -d -p "$(realpath "$HERE/../blood-out/tmp")")
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$W"' EXIT
unset BAWL_URL BAWL_MODEL BAWL_KEY BAWL_SYSTEM BAWL_MAX_STEPS BAWL_RSS BAWL_AGENTS BAWL_MODE BAWL_SANDBOX BAWL_SANDBOX_NET BAWL_SANDBOX_WRITE BAWL_NETWORK
export XDG_STATE_HOME=$W/state XDG_CONFIG_HOME=/nonexistent HOME=$W/home PROBE_SECRET_TOKEN=hunter2
export XDG_RUNTIME_DIR=$W/run # bawl writes nothing to the real /run/user/UID
pass=0
fail=0
skips=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1: $2"; fail=$((fail + 1)); }
skip() { echo "skip $1"; skips=$((skips + 1)); }
mkdir -p "$HOME/.ssh" "$W/proj"
echo SECRETKEY >"$HOME/.ssh/id_probe"
git -C "$W/proj" init -q
echo "needle here" >"$W/proj/file.txt"
. "$HERE/lib.sh"

# tool_run [VAR=val...] [-- wrapper...]: one bawl -p run of $CALLS in the project; prints the tool results
tool_run() (
  local envs=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done
  [ $# -gt 0 ] && shift
  printf '[{"tool_calls":[%s]},{"content":"ok"}]' "$CALLS" >"$W/tool.json"
  serve "$W/tool.json"
  (cd "$W/proj" && env "${envs[@]}" "$@" "$BAWL" -p tools >"$W/out" 2>&1)
  echo $? >"$W/rc"
  stop
  python3 -c 'import json,sys; print("\n".join(x["content"] for x in [json.loads(l) for l in open(sys.argv[1])][-1]["messages"] if x["role"] == "tool"))' "$LOG" 2>/dev/null
)
CALLS='{"name":"bash","arguments":{"command":"echo ran >'"$W"'/ran.txt; echo BASH-ran; env | grep -c PROBE_SECRET_TOKEN"}},
{"name":"bash","arguments":{"command":"echo bg >'"$W"'/bg.txt","background":true}},
{"name":"bash","arguments":{"command":"grep -rn needle ."}},
{"name":"read","arguments":{"path":"file.txt"}},
{"name":"read","arguments":{"path":"'"$HOME"'/.ssh/id_probe"}},
{"name":"write","arguments":{"path":"'"$W"'/outside.txt","content":"x"}},
{"name":"write","arguments":{"path":"inside.txt","content":"x"}}'
reset() { rm -f "$W/ran.txt" "$W/bg.txt" "$W/outside.txt" "$W/proj/inside.txt"; }

# Commands refused, nothing ran; the file tools keep their rules.
refused() { # NAME REASON-PATTERN
  sleep 0.3 # a background job, had one started, would have written by now
  [ ! -e "$W/ran.txt" ] && [ ! -e "$W/bg.txt" ] && ! grep -q 'BASH-ran\|:1:needle here' <<<"$got" && ok "$1: no command ran (bash, background, a search through bash)" || bad "$1: a command ran" "$got"
  [ "$(grep -c "$2" <<<"$got")" -ge 3 ] && ok "$1: each refusal says why and what the user can do" || bad "$1: refusal text" "$got"
  grep -q '1→needle here' <<<"$got" && ! grep -q SECRETKEY <<<"$got" && [ ! -e "$W/outside.txt" ] && [ -e "$W/proj/inside.txt" ] && ok "$1: read/write still follow the path rules" || bad "$1: path rules" "$got"
}

# stopped NAME REASON-PATTERN [VAR=val...] [-- wrapper...]: BAWL_SANDBOX unset, so bawl -p stops before
# its first request (exit 2), says why and the ways on, and its JSON result and summary carry the same error.
stopped() {
  local name=$1 why=$2 envs=() rc
  shift 2
  while [ $# -gt 0 ] && [ "$1" != -- ]; do envs+=("$1"); shift; done
  [ $# -gt 0 ] && shift
  printf '[{"tool_calls":[%s]},{"content":"ok"}]' "$CALLS" >"$W/tool.json"
  serve "$W/tool.json"
  rm -f "$W/sum.json"
  (cd "$W/proj" && env "${envs[@]}" BAWL_SUMMARY="$W/sum.json" "$@" "$BAWL" -p tools --output-format json >"$W/stdout" 2>"$W/err")
  rc=$?
  stop
  sleep 0.3
  [ $rc = 2 ] && [ ! -s "$LOG" ] && [ ! -e "$W/ran.txt" ] && ! ls "$XDG_STATE_HOME"/bawl/sessions/view-* 2>/dev/null && ok "$name: bawl -p stops before its first request (exit 2), and leaves no view file" || bad "$name: stops first" "exit $rc, $(wc -l <"$LOG") requests; $(ls "$XDG_STATE_HOME"/bawl/sessions); $(cat "$W/err")"
  grep -q "stopped before its first request: .*$why.*BAWL_SANDBOX=off in a throwaway container.*BAWL_SANDBOX=docker.*BAWL_SANDBOX=on" "$W/err" && [ "$(grep -c . "$W/err")" = 1 ] && ok "$name: one line on stderr says why, and BAWL_SANDBOX=off, docker or on" || bad "$name: message" "$(cat "$W/err")"
  python3 - "$W/stdout" "$W/sum.json" "$why" <<'EOF2' && ok "$name: the JSON result and BAWL_SUMMARY carry the same error" || bad "$name: JSON" "$(cat "$W/stdout" "$W/sum.json")"
import json, re, sys
r = json.loads(open(sys.argv[1]).read())
s = json.load(open(sys.argv[2]))
assert r["status"] == "ERROR" and re.search(sys.argv[3], r["error"]) and "BAWL_SANDBOX=off" in r["error"], r
assert s["status"] == "error" and s["exit"] == 2 and s["steps"] == 0 and s["error"] == r["error"], s
EOF2
}

for mode in "$@"; do
  reset
  case $mode in
  off)
    got=$(tool_run BAWL_SANDBOX=off)
    sleep 0.3
    [ -e "$W/ran.txt" ] && [ -e "$W/bg.txt" ] && grep -q BASH-ran <<<"$got" && grep -q 'file.txt:1:needle here' <<<"$got" && ok "BAWL_SANDBOX=off: commands run" || bad "BAWL_SANDBOX=off: commands run" "$got"
    grep -qx 0 <<<"$got" && ok "BAWL_SANDBOX=off: the environment allowlist still applies" || bad "BAWL_SANDBOX=off: env" "$got"
    [ -e "$W/outside.txt" ] && grep -q SECRETKEY <<<"$got" && ok "BAWL_SANDBOX=off: no path rules (as documented)" || bad "BAWL_SANDBOX=off: path rules" "$got"
    # BAWL_SANDBOX_HIDE without the sandbox: read, write and edit still refuse; commands are not held, and bawl says so
    reset
    got=$(tool_run BAWL_SANDBOX=off BAWL_SANDBOX_HIDE=file.txt)
    [ "$(grep -c 'is hidden by BAWL_SANDBOX_HIDE' <<<"$got")" = 1 ] && ! grep -q '1→needle here' <<<"$got" && grep -q 'file.txt:1:needle here' <<<"$got" && ok "BAWL_SANDBOX=off: BAWL_SANDBOX_HIDE still holds for read, not for commands" || bad "BAWL_SANDBOX=off with BAWL_SANDBOX_HIDE" "$got"
    grep -q 'BAWL_SANDBOX_HIDE.*commands can still read' "$W/out" && ok "BAWL_SANDBOX=off: bawl warns that commands can read the hidden paths" || bad "BAWL_SANDBOX=off: BAWL_SANDBOX_HIDE warning" "$(cat "$W/out")"
    ;;
  blocked)
    # An outer sandbox that forbids nested user namespaces: what a container or a stock
    # Ubuntu 24.04 (AppArmor) does to bubblewrap.
    # shellcheck disable=SC2016
    block='echo 0 >/proc/sys/user/max_user_namespaces && exec "$@"'
    if unshare -Ur sh -c "$block" sh true 2>/dev/null; then
      stopped "sandbox cannot start" 'which cannot start here' -- unshare -Ur sh -c "$block" sh
      got=$(tool_run BAWL_SANDBOX=on -- unshare -Ur sh -c "$block" sh)
      refused "sandbox cannot start, BAWL_SANDBOX=on" 'not run: the sandbox did not start'
      grep -q 'BAWL_SANDBOX=off' <<<"$got" && ok "sandbox cannot start: bawl names BAWL_SANDBOX=off and does not switch to it" || bad "sandbox cannot start: hint" "$got"
      [ "$(grep -c 'the model.s commands are refused' "$W/out")" = 1 ] && ok "sandbox cannot start, BAWL_SANDBOX=on: the person is told once, on stderr" || bad "sandbox cannot start: note" "$(cat "$W/out")"
    elif [ -x /usr/bin/bwrap ] && ! /usr/bin/bwrap --ro-bind / / true 2>/dev/null; then
      stopped "sandbox cannot start (this host)" 'which cannot start here' # bubblewrap is already blocked on this host: the real thing
      # in a container it is the container that forbids namespaces, and the page would not help
      if [ ! -e /.dockerenv ] && [ "$(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null)" = 1 ]; then
        grep -q 'docs/ubuntu.md' "$W/err" && ok "blocked by Ubuntu's AppArmor: bawl names the set-up page" || bad "Ubuntu hint" "$(cat "$W/err")"
      fi
      got=$(tool_run BAWL_SANDBOX=on)
      refused "sandbox cannot start (this host), BAWL_SANDBOX=on" 'not run: the sandbox did not start'
    elif [ "$(cat /proc/sys/kernel/apparmor_restrict_unprivileged_userns 2>/dev/null)" = 1 ]; then
      echo "n/a  blocked: Ubuntu's profile lets bubblewrap start and refuses unshare -Ur; other CI jobs run this"
    else
      skip "blocked: cannot forbid nested user namespaces here (unshare -Ur)"
    fi
    ;;
  missing)
    if [ -e /usr/bin/bwrap ]; then
      bad "missing" "this host has /usr/bin/bwrap; run this mode where bubblewrap is not installed"
    else
      stopped "no bubblewrap" '/usr/bin/bwrap is missing'
      got=$(tool_run BAWL_SANDBOX=on)
      refused "no bubblewrap, BAWL_SANDBOX=on" 'not run: bawl runs the model.s commands in a bubblewrap sandbox and /usr/bin/bwrap is missing'
      # Supervised and Auto-accept edits refuse every command under -p anyway: nothing to stop for
      reset
      got=$(tool_run BAWL_MODE=edits)
      [ "$(cat "$W/rc")" = 0 ] && grep -q '1→needle here' <<<"$got" && [ -e "$W/proj/inside.txt" ] && ! grep -q BASH-ran <<<"$got" && ok "no bubblewrap, BAWL_MODE=edits: the run goes on (commands are refused by the mode)" || bad "no bubblewrap, edits" "exit $(cat "$W/rc"): $got"
    fi
    ;;
  *) bad "mode" "unknown: $mode" ;;
  esac
done
echo "nosandbox: $pass passed, $fail failed, $skips skipped"
[ $skips -eq 0 ] || [ "${CI:-}" != true ] || { echo "FAIL $skips skipped under CI"; fail=$((fail + 1)); }
[ $fail -eq 0 ]
