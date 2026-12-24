#!/bin/bash
. "$(dirname "$0")/common.sh"
BAWL=${BAWL_BIN:-$(dirname "$0")/../../blood-out/bawl}
XDG_STATE_HOME=$STATE/bawl BAWL_URL=$BASE BAWL_MODEL=$MODEL BAWL_KEY=$KEY exec "$BAWL" --trust -p "$PROMPT"
