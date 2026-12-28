#!/bin/bash
. "$(dirname "$0")/common.sh"
BAWL=${BAWL_BIN:-$(dirname "$0")/../../blood-out/bawl}
[ -z "${ARENA_STALL:-}" ] || export BAWL_TIMEOUT="$ARENA_STALL" # run.py --stall: a slow model, for every harness alike
[ -z "${ARENA_MAX_TOKENS:-}" ] || export BAWL_MAX_TOKENS="$ARENA_MAX_TOKENS" # run.py --max-tokens, as maxTokens in common.sh
# On a Mac: bawl's sandbox empties the folder HOME names, so that is the folder of the real home. bawl's own files stay
# in this run's, and git finds its name and address there.
if [ -n "${ARENA_HIDE_HOME:-}" ]; then
  mkdir -p "$ARENA_HOME/.config/git"
  cp "$ARENA_HOME/.gitconfig" "$ARENA_HOME/.config/git/config"
  export XDG_CONFIG_HOME=$ARENA_HOME/.config HOME=$ARENA_HIDE_HOME
fi
XDG_STATE_HOME=$STATE/bawl BAWL_URL=$BASE BAWL_MODEL=$MODEL BAWL_KEY=$KEY exec "$BAWL" --trust -p "$PROMPT"
