#!/bin/bash
# Peak RSS (KB) of bawl over a scripted 50-turn session with tool calls. Prints one number.
set -eu
BAWL=$(realpath "${1:-blood-out/bawl}")
HERE=$(cd "$(dirname "$0")" && pwd)
# The caller's bawl settings must not change the number (a system prompt file, a context mode).
unset BAWL_URL BAWL_MODEL BAWL_KEY BAWL_SYSTEM BAWL_MAX_STEPS BAWL_AGENTS BAWL_CTX_MODE BAWL_REASONING BAWL_MODE BAWL_SANDBOX
export XDG_CONFIG_HOME=/nonexistent
W=$(mktemp -d)
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$W"' EXIT
seq 1 400 | sed 's/^/line of text number /' >"$W/data.txt"
python3 - "$W/s.json" <<'PY'
import json, sys
turns = []
for i in range(49):
    call = [{"name": "read", "arguments": {"path": "data.txt"}},
            {"name": "bash", "arguments": {"command": "seq 1 300"}},
            {"name": "bash", "arguments": {"command": "grep -n 'number 1' data.txt"}}][i % 3]
    turns.append({"reasoning": "thinking " * 40, "content": "step %d " % i + "x" * 400, "tool_calls": [call]})
turns.append({"content": "finished"})
json.dump(turns, open(sys.argv[1], "w"))
PY
. "$HERE/lib.sh"
serve "$W/s.json" --split 0
cd "$W"
BAWL_RSS=1 XDG_STATE_HOME=$W/state BAWL_MAX_STEPS=60 \
  "$BAWL" -p "go" 2>"$W/err" >/dev/null || { echo "peak.sh: bawl ended with $?:" >&2; tail -5 "$W/err" >&2; exit 1; }
grep -o 'peak_rss_kb [0-9]*' "$W/err" | awk '{print $2}'
