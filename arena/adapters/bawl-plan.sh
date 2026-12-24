#!/bin/bash
# bawl with BAWL_PLAN=on (bash takes `then`: planned steps run without a request between them), for the plan A/B.
BAWL_PLAN=on exec "$(dirname "$0")/bawl.sh" "$@"
