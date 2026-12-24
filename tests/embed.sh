#!/bin/bash
# What programs that run bawl rely on (docs/embedding.md), held in place against
# tests/fake_sse.py. Usage: tests/embed.sh [path/to/bawl]
set -u
BAWL=$(realpath "${1:-blood-out/bawl}")
HERE=$(cd "$(dirname "$0")" && pwd)
W=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$W"' EXIT
unset BAWL_URL BAWL_MODEL BAWL_KEY BAWL_SYSTEM BAWL_MAX_STEPS BAWL_RSS BAWL_AGENTS BAWL_MODE BAWL_SUMMARY BAWL_NETWORK
pass=0
fail=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1: $2"; fail=$((fail + 1)); }

# --version: one line on stdout, exit 0, the package.blood version and a 7-digit commit
# (or "unknown" for a build without git).
ver=$(sed -n 's/^ *version: "\(.*\)"$/\1/p' "$HERE/../package.blood")
out=$("$BAWL" --version 2>"$W/err")
rc=$?
[[ $rc -eq 0 && $out =~ ^bawl\ ${ver//./\\.}\ \(([0-9a-f]{7}|unknown)\)$ && $(printf '%s\n' "$out" | wc -l) -eq 1 && ! -s $W/err ]] &&
  ok "--version: '$out'" || bad "--version" "rc=$rc out='$out' want 'bawl $ver (<commit>)' err=$(cat "$W/err")"

. "$HERE/lib.sh"

# run [VAR=value...] -- TASK: bawl -p TASK the way an embedder runs it: no terminal, a cleared
# environment, BAWL_KEY always set (empty here), a scratch HOME and state dir. A key file
# planted where bawl's fallback would look must never be read. Sets RC, OUT, SESSION.
H=$W/home
mkdir -p "$H/.local/state/omarchy/local-ai" "$W/proj"
echo planted-key >"$H/.local/state/omarchy/local-ai/gateway.key"
run() {
  local envs=()
  while [ "$1" != -- ]; do envs+=("$1") && shift; done
  shift
  rm -rf "$W/state"
  OUT=$(cd "$W/proj" && env -i XDG_RUNTIME_DIR="$W" PATH=/usr/local/bin:/usr/bin:/bin HOME="$H" XDG_STATE_HOME="$W/state" \
    BAWL_URL="http://127.0.0.1:$PORT" BAWL_KEY= BAWL_MODE=auto BAWL_MODEL=m "${envs[@]}" \
    "$BAWL" -p "$1" </dev/null 2>"$W/err")
  RC=$?
  SESSION=$(ls "$W"/state/bawl/sessions/*.jsonl 2>/dev/null | tail -n 1)
}
# py CODE: run a python check with LOG and SESSION as argv[1], argv[2]
# results: tool results without the budget line fresh mode (the default) ends each one with; raw keeps it.
py() { PYTHONPATH=$HERE python3 -c "import budget, json, re, sys
reqs = [json.loads(l) for l in open(sys.argv[1])]
lines = [json.loads(l) for l in open(sys.argv[2])] if sys.argv[2] else []
msgs = [m for m in lines if 'role' in m]
raw = [m['content'] for m in msgs if m['role'] == 'tool']
results = [budget.strip(r) for r in raw]
$1" "$LOG" "${SESSION:-}"; }

# 1. A -p run: exit 0, empty BAWL_KEY sent as is (no key file fallback), the session file in
#    $XDG_STATE_HOME/bawl/sessions, OpenAI-style messages, and the bash result endings.
cat >"$W/one.json" <<'EOF'
[{"content":"Working.","tool_calls":[{"name":"bash","arguments":{"command":"printf hi"}},{"name":"bash","arguments":{"command":"echo out; exit 3"}},{"name":"bash","arguments":{"command":"true"}}]},
 {"tool_calls":[{"name":"write","arguments":{"path":"new.txt","content":"x\n"}},{"name":"nope","arguments":{}},{"name":"bash","arguments":{"cmdline":"ls"}},{"name":"bash","arguments":"{\"command\": \"ls"}]},
 {"content":"All done."}]
EOF
serve "$W/one.json"
run -- "do it"
[ $RC -eq 0 ] && ok "-p: exit 0 when the model finishes" || bad "-p exit" "rc=$RC $(cat "$W/err")"
[ "$OUT" = $'Working.\nAll done.' ] && ok "-p: stdout is the model's text, one reply per line, the final reply last" || bad "-p stdout" "$OUT"
[[ $SESSION == "$W"/state/bawl/sessions/*.jsonl ]] && ok "session file in \$XDG_STATE_HOME/bawl/sessions/" || bad "session path" "'$SESSION' $(find "$W/state" "$H/.local/state" -name '*.jsonl')"
py '
assert len(reqs) == 3, len(reqs)  # with no request at all, "never sent the key" would hold too
assert all(r["_auth"].strip() == "Bearer" for r in reqs), [r["_auth"] for r in reqs]  # the server trims the space
' && ok "BAWL_KEY set but empty: sent as is, the key file is never read" || bad "empty BAWL_KEY" "see above"
py '
meta = lines[0]
assert set(meta) >= {"awl", "model", "cwd"} and meta["model"] == "m", meta
assert [m["role"] for m in msgs] == ["user", "assistant", "tool", "tool", "tool", "assistant", "tool", "tool", "tool", "tool", "assistant"], [m["role"] for m in msgs]
a = msgs[1]
assert a["content"] == "Working." and len(a["tool_calls"]) == 3, a
c = a["tool_calls"][1]
assert c["type"] == "function" and c["function"]["name"] == "bash", c
assert json.loads(c["function"]["arguments"]) == {"command": "echo out; exit 3"}, c
assert [m["tool_call_id"] for m in msgs[2:5]] == [x["id"] for x in a["tool_calls"]], msgs[2:5]
assert msgs[-1] == {"role": "assistant", "content": "All done."} or msgs[-1]["content"] == "All done.", msgs[-1]
' && ok "session lines: meta first, assistant tool_calls, tool messages with tool_call_id" || bad "session format" "see above"
py '
assert results[0] == "hi", repr(results[0])
assert all(re.search(r"\n\[time \d+s(, context \S+ of \S+)?\]\Z", r) for r in raw), raw  # docs/embedding.md: the budget line
assert results[1] == "out\n\n[exit 3]", repr(results[1])
assert results[2] == "(no output)", repr(results[2])
assert results[3].startswith("wrote ") or "new.txt" in results[3], repr(results[3])
assert results[4].startswith("unknown tool: nope. The tools are read, write, edit, bash"), repr(results[4])
assert results[5].startswith("invalid arguments for bash: missing command"), repr(results[5])
assert results[6] == "invalid arguments for bash: not valid JSON (was the call cut off?)", repr(results[6])
' && ok "bash results: output, [exit N] last line, (no output); refusals: unknown tool:, invalid arguments for; budget line last" || bad "result endings" "see above"
py '
recs = [l for l in lines[1:] if "awl" in l]
assert all(re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z", r["t"]) for r in recs), [r.get("t") for r in recs]
assert [r["awl"] for r in recs] == ["start", "prompt", "request", "tool", "tool", "tool", "request", "tool", "tool", "tool", "tool", "request", "end"], [r["awl"] for r in recs]
# each record about a message is the line before it
for i, l in enumerate(lines):
    if l.get("awl") in ("prompt", "request", "tool"):
        assert lines[i + 1].get("role") == {"prompt": "user", "request": "assistant", "tool": "tool"}[l["awl"]], (l, lines[i + 1])
st = recs[0]
assert st["how"] == "new" and st["ui"] == "print" and st["model"] == "m" and st["mode"] == "auto" and re.fullmatch(r"http://127\.0\.0\.1:\d+", st["endpoint"]), st
assert st["version"] == lines[0]["awl"] and re.fullmatch(r"[0-9a-f]{7}|unknown", st["commit"]) and st["pid"] > 0 and st["sandbox"] in ("on", "off", "missing"), st
assert recs[1]["by"] == "user", recs[1]
rq = recs[2]
assert rq["model"] == "m" and rq["in"] > 0 and rq["out"] > 0 and rq["cached"] == 0 and rq["ms"] >= 0, rq
tools = [(r["tool"], r["status"], r.get("exit")) for r in recs if r["awl"] == "tool"]
assert tools == [("bash", "ok", 0), ("bash", "failed", 3), ("bash", "ok", 0), ("write", "ok", None), ("nope", "unknown", None), ("bash", "invalid", None), ("bash", "invalid", None)], tools
assert all(r["ms"] >= 0 for r in recs if r["awl"] == "tool"), recs
assert recs[-1]["outcome"] == "done" and recs[-1]["ms"] >= 0, recs[-1]
' && ok "session records: start, prompt, request, tool and end, each with its time; a message record is the line before its message" || bad "session records" "see above"
stop

# 2. Without BAWL_KEY the key file is the fallback (what embedders avoid by always setting it).
serve "$W/one.json"
OUT=$(cd "$W/proj" && env -i XDG_RUNTIME_DIR="$W" PATH=/usr/bin:/bin HOME="$H" XDG_STATE_HOME="$W/state" BAWL_URL="http://127.0.0.1:$PORT" BAWL_MODE=auto BAWL_MODEL=m "$BAWL" -p x </dev/null 2>&1)
py 'assert reqs[0]["_auth"] == "Bearer planted-key", reqs[0]["_auth"]' && ok "BAWL_KEY unset: the key file under \$HOME is used" || bad "key fallback" "see above"
stop

# 3. Exit status: the step limit is 1 (after one final report with tools off), and the
#    model was told how many steps were left; an unreachable model is 1; bad settings are 2.
echo '[{"tool_calls":[{"name":"bash","arguments":{"command":"true"}}]}]' >"$W/loop.json"
serve "$W/loop.json"
run BAWL_MAX_STEPS=10 -- "loop"
[ $RC -eq 1 ] && ok "step limit: exit 1" || bad "step limit exit" "rc=$RC"
py '
assert len(reqs) == 11 and reqs[-1].get("tool_choice") == "none", (len(reqs), reqs[-1].get("tool_choice"))
assert results[8].startswith("(no output)\n[bawl: you have made this exact call 9 times") and results[8].endswith("\n[bawl: 1 steps are left in this run. Stop checking and polishing: finish the essential work, then end with your final report.]"), repr(results[8])
' && ok "step limit: wrap-up note on a result, then one report request with tool_choice none" || bad "step limit" "see above"
stop
# With BAWL_MAX_STEPS unset the limit is a guard against a run that never ends, not a budget: a run still
# working past 200 steps (the old default) goes on to its answer, with no wrap-up note and no report request.
# BAWL_MAX_STEPS still sets it, and over 200 the wrap-up note comes a twentieth of the limit before the end.
python3 -c '
import json, sys
calls = [{"tool_calls": [{"name": "read", "arguments": {"path": "f%d.txt" % i}}]} for i in range(300)]
json.dump(calls + [{"content": "done"}], open(sys.argv[1], "w"))' "$W/long.json"
serve "$W/long.json"
run -- "long"
[[ $RC -eq 0 && $OUT == "done" ]] && py '
assert len(reqs) == 301 and all(r.get("tool_choice") != "none" for r in reqs), len(reqs)
assert len(results) == 300 and not any("steps are left" in r for r in results), [r for r in results if "steps are left" in r][:1]
' && ok "default step limit: a run of 300 steps ends with its answer, no wrap-up note" || bad "default step limit" "rc=$RC out='${OUT:0:80}' $(tail -c 300 "$W/err")"
serve "$W/long.json"
run BAWL_MAX_STEPS=220 -- "long"
[ $RC -eq 1 ] && py '
assert len(reqs) == 221 and reqs[-1].get("tool_choice") == "none", (len(reqs), reqs[-1].get("tool_choice"))
noted = [i for i, r in enumerate(results) if "steps are left" in r]
assert noted == [208] and results[208].endswith("\n[bawl: 11 steps are left in this run. Stop checking and polishing: finish the essential work, then end with your final report.]"), (noted, results[noted[0]][-160:] if noted else "")
' && ok "BAWL_MAX_STEPS=220: stops at 220, wrap-up note 11 steps before (a twentieth)" || bad "BAWL_MAX_STEPS=220" "rc=$RC $(tail -c 300 "$W/err")"
stop
PORT=1
run BAWL_RETRIES=0 -- "x" # nothing listens: no point waiting out 31 s of backoff
[ $RC -eq 1 ] && ok "model unreachable: exit 1" || bad "unreachable exit" "rc=$RC"
run BAWL_MODE=yolo -- "x"
[ $RC -eq 2 ] && ok "bad setting (BAWL_MODE=yolo): exit 2" || bad "bad setting exit" "rc=$RC"

# 3b. Exit 2 means nothing ran: bad arguments print the usage on stderr, a bad numeric setting
#     names itself, and neither sends a request. -h is the usage on stdout, exit 0.
echo '[{"content":"asked"}]' >"$W/never.json"
serve "$W/never.json"
# cli [VAR=value...] -- ARGS...: bawl ARGS in the embedder's environment. Sets RC, OUT (stdout), ERR (stderr).
cli() {
  local envs=()
  while [ "$1" != -- ]; do envs+=("$1") && shift; done
  shift
  OUT=$(cd "$W/proj" && env -i XDG_RUNTIME_DIR="$W" PATH=/usr/local/bin:/usr/bin:/bin HOME="$H" XDG_STATE_HOME="$W/state" \
    BAWL_URL="http://127.0.0.1:$PORT" BAWL_KEY= BAWL_MODE=auto BAWL_MODEL=m "${envs[@]}" "$BAWL" "$@" </dev/null 2>"$W/err")
  RC=$?
  ERR=$(cat "$W/err")
}
cli -- -h
[[ $RC -eq 0 && $OUT == "bawl is a coding agent"*"usage: bawl "* && $OUT == *BAWL_URL* && -z $ERR ]] && ok "-h: usage on stdout, exit 0" || bad "-h" "rc=$RC out='${OUT:0:80}' err='${ERR:0:80}'"
cli -- --no-such-flag -p x
[[ $RC -eq 2 && -z $OUT && $ERR == "usage: bawl "* ]] && ok "unknown flag: usage on stderr, exit 2" || bad "unknown flag" "rc=$RC out='${OUT:0:80}' err='${ERR:0:80}'"
cli -- -p ""
[[ $RC -eq 2 && -z $OUT && $ERR == "usage: bawl "* ]] && ok "empty -p: usage on stderr, exit 2" || bad "empty -p" "rc=$RC out='${OUT:0:80}' err='${ERR:0:80}'"
cli -- -c -r "$W/any.jsonl" -p x
[[ $RC -eq 2 && -z $OUT && $ERR == "usage: bawl "* ]] && ok "-c with -r: usage on stderr, exit 2" || bad "-c with -r" "rc=$RC out='${OUT:0:80}' err='${ERR:0:80}'"
cli BAWL_MAX_STEPS=many -- -p x
[[ $RC -eq 2 && -z $OUT && $ERR == *'BAWL_MAX_STEPS must be a whole number, not "many"'* ]] && ok "BAWL_MAX_STEPS=many: exit 2, the setting named" || bad "bad numeric setting" "rc=$RC out='${OUT:0:80}' err='${ERR:0:120}'"
cli BAWL_MAX_STEPS=0 -- -p x
[[ $RC -eq 2 && $ERR == *"BAWL_MAX_STEPS must be at least 1"* ]] && ok "BAWL_MAX_STEPS=0: exit 2" || bad "BAWL_MAX_STEPS=0" "rc=$RC err='${ERR:0:120}'"
[ ! -s "$LOG" ] && ok "none of the exit 2 runs sent a request" || bad "exit 2 runs sent a request" "$(head -c 300 "$LOG")"
# control: the same call with nothing wrong does run
cli -- -p x
[[ $RC -eq 0 && $OUT == "asked" && $(wc -l <"$LOG") -eq 1 ]] && ok "control: the same call without the mistake runs (1 request)" || bad "exit 2 control" "rc=$RC out='$OUT' err='${ERR:0:120}'"
stop

# 4. Plan mode, timeouts, background jobs and their limit, and the no-terminal network refusal.
cat >"$W/more.json" <<'EOF'
[{"tool_calls":[{"name":"bash","arguments":{"command":"sleep 5","timeout":1}},{"name":"bash","arguments":{"command":"true","background":true}},{"name":"bash","arguments":{"command":"curl https://example.com","network":true}}]},
 {"tool_calls":[{"name":"bash","arguments":{"command":"sleep 0.5"}}]},
 {"tool_calls":[{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 9","background":true}}]},
 {"tool_calls":[{"name":"bash","arguments":{"command":"sleep 9","background":true}},{"name":"bash","arguments":{"command":"sleep 5","timeout":1}}]},
 {"content":"ok"}]
EOF
serve "$W/more.json"
run -- "more"
py '
import re
# still running at its timeout: it goes on as a background job
assert re.search(r"\n\[still running after 1 s: it continues as background job 1 \(pid \d+\); its output goes on in /tmp/bawl-\d+-\d+\.log\. ", results[0]), repr(results[0])
assert results[1].startswith("started background job 2 (pid "), repr(results[1])
assert results[2].startswith("not run: the network is off in the sandbox and only the user can approve"), repr(results[2])
# reaped at the top of the next tool result after the job ends (timing decides which)
assert any(re.match(r"\[background job 2 \(true\) exited with code 0; output in /tmp/bawl-\d+-job2\.log\]\n", r) for r in results[3:]), results[3:5]
assert results[-2] == "too many background jobs (16); stop one with kill first", repr(results[-2])
# with the job table full, a command still running at its timeout is killed
assert results[-1].endswith("\n[timed out after 1 s; process group killed]"), repr(results[-1])
' && ok "timeout continues as a job, background job start and exit notes, job limit, timeout kill when full, network refused without a terminal" || bad "jobs and refusals" "see above"
stop
echo '[{"tool_calls":[{"name":"write","arguments":{"path":"p.txt","content":"x"}}]},{"content":"ok"}]' >"$W/plan.json"
serve "$W/plan.json"
run BAWL_MODE=plan -- "plan"
py 'assert results[0].startswith("Plan mode: files are read-only."), repr(results[0])' && ok "BAWL_MODE=plan: write refused with 'Plan mode:'" || bad "plan mode" "see above"
stop

# 5. The user-level AGENTS.md: $XDG_CONFIG_HOME/bawl/AGENTS.md, else $HOME/.config/bawl/AGENTS.md.
mkdir -p "$H/.config/bawl" "$W/xdg/bawl"
echo "HOME-RULE-7" >"$H/.config/bawl/AGENTS.md"
echo "XDG-RULE-9" >"$W/xdg/bawl/AGENTS.md"
echo '[{"content":"ok"}]' >"$W/hi.json"
serve "$W/hi.json"
run -- "hi"
py 's = reqs[0]["messages"][0]["content"]; assert "HOME-RULE-7" in s, s[-300:]' && ok "user AGENTS.md from \$HOME/.config/bawl" || bad "HOME AGENTS.md" "see above"
run XDG_CONFIG_HOME="$W/xdg" -- "hi"
py 's = reqs[-1]["messages"][0]["content"]; assert "XDG-RULE-9" in s and "HOME-RULE-7" not in s' && ok "XDG_CONFIG_HOME wins over \$HOME/.config" || bad "XDG AGENTS.md" "see above"
stop
rm -rf "$H/.config"

# 6. BAWL_NETWORK=off: a command that asks for the network is refused without asking, and the
#    result says why; it also beats BAWL_SANDBOX_NET=on, so no command shares the host network.
serve "$W/hi.json" # a host port for commands to try; it stays up beside the next two servers
TPID=$SPID TPORT=$PORT
keep
cat >"$W/net.json" <<EOF
[{"tool_calls":[{"name":"bash","arguments":{"command":"curl -sI https://example.com","network":true}},{"name":"bash","arguments":{"command":"(exec 3<>/dev/tcp/127.0.0.1/$TPORT) 2>/dev/null && echo reached || echo blocked"}}]},
 {"content":"ok"}]
EOF
serve "$W/net.json"
run BAWL_NETWORK=off BAWL_SANDBOX_NET=on -- "net"
py '
assert results[0].startswith("not run: BAWL_NETWORK=off: commands cannot use the network in this session"), repr(results[0])
assert results[1].strip() == "blocked", repr(results[1])
s = reqs[0]["messages"][0]["content"]
assert "BAWL_NETWORK=off" in s, s[-400:]
' && ok "BAWL_NETWORK=off: network commands refused with a reason, BAWL_SANDBOX_NET=on overruled, the model is told" || bad "BAWL_NETWORK=off" "see above"
stop
serve "$W/net.json"
run BAWL_SANDBOX_NET=on -- "net"
py 'assert results[1].strip() == "reached", repr(results[1])' && ok "control: BAWL_SANDBOX_NET=on alone shares the host network" || bad "net control" "see above"
stop
kill $TPID 2>/dev/null
wait $TPID 2>/dev/null

# 7. BAWL_SUMMARY=<path>: one JSON object when a -p run ends (docs/embedding.md, "Run summary").
sumpy() { python3 -c "import json, sys
s = json.load(open(sys.argv[1]))
assert s['version'] == 1, s
assert set(s) - {'error'} == {'version', 'awl', 'status', 'exit', 'steps', 'tool_calls', 'commands', 'files_written', 'session'}, sorted(s)
outcomes = {'exit', 'timed_out', 'interrupted', 'background', 'not_run'}
for c in s['commands']:
    assert len(set(c) & outcomes) == 1 and set(c) - outcomes == {'command'}, c
    if 'not_run' in c:
        r = c['not_run']
        assert isinstance(r, str) and 0 < len(r) <= 300 and '\n' not in r, repr(r)
$1" "$W/sum.json"; }
serve "$W/one.json"
rm -f "$W/sum.json"
run BAWL_SUMMARY="$W/sum.json" -- "do it"
sumpy "
assert s['status'] == 'done' and s['exit'] == 0 and s['steps'] == 3, s
assert s['awl'] == '$("$BAWL" --version | cut -c6-)', s['awl']
assert s['tool_calls'] == {'bash': 5, 'write': 1, 'nope': 1}, s['tool_calls']
cs = s['commands']
assert cs[:3] == [{'command': 'printf hi', 'exit': 0}, {'command': 'echo out; exit 3', 'exit': 3}, {'command': 'true', 'exit': 0}], cs
assert cs[3]['command'] is None and cs[3]['not_run'].startswith('invalid arguments for bash'), cs[3]
assert cs[4]['command'] is None and 'not valid JSON' in cs[4]['not_run'], cs[4]
assert s['files_written'] == ['new.txt'], s['files_written']
assert s['session'] == '$SESSION', s['session']
assert 'error' not in s, s
" && ok "BAWL_SUMMARY: done, steps, tool counts, each command's exit, files written, session path" || bad "BAWL_SUMMARY done" "$(cat "$W/sum.json")"
stop
serve "$W/more.json"
run BAWL_SUMMARY="$W/sum.json" -- "more"
sumpy "
cs = s['commands']
assert cs[0] == {'command': 'sleep 5', 'background': 1}, cs[0]  # still running at its timeout: moved to a job
assert cs[1] == {'command': 'true', 'background': 2}, cs[1]
assert cs[2]['command'] == 'curl https://example.com' and 'network' in cs[2]['not_run'], cs[2]
assert cs[3] == {'command': 'sleep 0.5', 'exit': 0}, cs[3]
assert any(c['command'] == 'sleep 9' and 'background jobs' in c.get('not_run', '') for c in cs), cs
assert cs[-1] == {'command': 'sleep 5', 'timed_out': True}, cs[-1]  # the job table was full: killed
" && ok "BAWL_SUMMARY: moved to a job, started as a job, exit, not-run reasons, timed out" || bad "BAWL_SUMMARY outcomes" "$(cat "$W/sum.json")"
stop
serve "$W/loop.json"
run BAWL_SUMMARY="$W/sum.json" BAWL_MAX_STEPS=10 -- "loop"
sumpy "assert s['status'] == 'step_limit' and s['exit'] == 1 and s['steps'] == 11 and len(s['commands']) == 10, (s['status'], s['steps'])" && ok "BAWL_SUMMARY: step_limit, exit 1" || bad "BAWL_SUMMARY step limit" "$(head -c 300 "$W/sum.json")"
stop
PORT=1
run BAWL_SUMMARY="$W/sum.json" BAWL_RETRIES=0 -- "x"
sumpy "assert s['status'] == 'error' and s['exit'] == 1 and 'cannot reach the model' in s['error'], s" && ok "BAWL_SUMMARY: error with its message, exit 1" || bad "BAWL_SUMMARY error" "$(cat "$W/sum.json")"
run BAWL_SUMMARY="$W/sum.json" BAWL_MODE=yolo -- "x"
sumpy "assert s['status'] == 'error' and s['exit'] == 2 and s['steps'] == 0 and 'BAWL_MODE' in s['error'], s" && ok "BAWL_SUMMARY: bad setting is an error, exit 2" || bad "BAWL_SUMMARY exit 2" "$(cat "$W/sum.json")"
serve "$W/hi.json"
rm -f "$W/sum.json"
run -- "hi"
[ $RC -eq 0 ] && [ "$OUT" = ok ] && [ ! -e "$W/sum.json" ] && ok "no BAWL_SUMMARY: no summary file" || bad "summary without BAWL_SUMMARY" "file written"
run BAWL_SUMMARY=/nonexistent/dir/sum.json -- "hi"
[ $RC -eq 0 ] && [ "$OUT" = ok ] && ok "BAWL_SUMMARY in a missing directory: the run still exits 0" || bad "unwritable BAWL_SUMMARY" "rc=$RC out=$OUT"
stop

echo "embed: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
