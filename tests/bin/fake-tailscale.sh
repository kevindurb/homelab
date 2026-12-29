#!/bin/bash
# Test double for the tailscale CLI. Logs every invocation to
# /tmp/tailscale-calls.log and answers just enough to satisfy the playbook:
#   tailscale status --json  -> {"BackendState":"NeedsLogin"}
# It NEVER opens a network connection. Used by CI to exercise the service
# advertisement path without touching a tailnet.
set -euo pipefail
echo "$*" >> /tmp/tailscale-calls.log

case "${1:-} ${2:-}" in
  "status --json")
    printf '{"BackendState":"NeedsLogin"}\n'
    ;;
  "status ")
    echo "Logged out."
    ;;
  *)
    exit 0
    ;;
esac
