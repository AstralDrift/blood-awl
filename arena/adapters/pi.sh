#!/bin/bash
. "$(dirname "$0")/common.sh"
ag=$STATE/pi
pi_models "$ag"
[ -z "${ARENA_STALL:-}" ] || printf '{"httpIdleTimeoutMs": %s}\n' "${ARENA_STALL}000" >"$ag/settings.json" # as BAWL_TIMEOUT in bawl.sh
PI_CODING_AGENT_DIR=$ag exec pi --provider omarchy-local --model "$MODEL" --thinking "${PI_THINKING:-medium}" --print --no-session "$PROMPT"
