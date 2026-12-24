#!/bin/bash
# Interactive bawl on an OpenRouter model. bawl speaks plain HTTP only, so this starts the
# arena proxy (HTTPS, key, cost log) on localhost for the session and stops it on exit.
#
#   bawl-or [bawl args...]      e.g. bawl-or, bawl-or -c, bawl-or -p "explain src/http.blood"
# Env: BAWL_OR_MODEL (default deepseek/deepseek-v4.1-flash), BAWL_OR_PROVIDER (default coreweave,inference-net)
set -u
HERE=$(dirname "$(readlink -f "$0")")
REPO=$(dirname "$HERE")
KEY=$HOME/.local/state/bawl-arena/openrouter.key
LOG=$HOME/.local/state/bawl-arena/bawl-or
MODEL=${BAWL_OR_MODEL:-deepseek/deepseek-v4.1-flash}
PROVIDER=${BAWL_OR_PROVIDER:-coreweave,inference-net}
[ -r "$KEY" ] || { echo "bawl-or: no key at $KEY"; exit 2; }
mkdir -p "$LOG"
python3 "$REPO/arena/proxy.py" --upstream https://openrouter.ai/api --out "$LOG" --key-file "$KEY" \
  --model "$MODEL" --ctx 262144 --provider "$PROVIDER" >"$LOG/port" &
PROXY=$!
trap 'kill $PROXY 2>/dev/null' EXIT
for _ in $(seq 100); do [ -s "$LOG/port" ] && break; sleep 0.05; done
BAWL_REASONING=${BAWL_REASONING:-low} BAWL_URL=http://127.0.0.1:$(cat "$LOG/port") BAWL_KEY=openrouter BAWL_MODEL=$MODEL "$REPO/blood-out/bawl" "$@"
rc=$?
cat "$LOG"/none.jsonl 2>/dev/null | python3 -c "
import sys, json
rs = [json.loads(l) for l in sys.stdin]
print(f'bawl-or: \${sum(r.get(\"cost\", 0) or 0 for r in rs):.4f} spent through this proxy so far (all sessions)')" >&2
exit $rc
