#!/bin/bash
# bawl with BAWL_CTX_MODE=fresh (no summary: a fresh context that points at the session view), for the context A/B.
BAWL_CTX_MODE=fresh exec "$(dirname "$0")/bawl.sh" "$@"
