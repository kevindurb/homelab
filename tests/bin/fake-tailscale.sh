#!/bin/bash
# Test double for the tailscale CLI. Logs every invocation to
# /tmp/tailscale-calls.log and answers just enough to satisfy the playbook:
#   tailscale status --json  -> {"BackendState":"NeedsLogin"} until `up` is called,
#                               then {"BackendState":"Running"}
# It NEVER opens a network connection. Used by CI to exercise the service
# advertisement path without touching a tailnet.
set -euo pipefail
echo "$*" >> /tmp/tailscale-calls.log

case "${1:-}" in
  status)
    if [ -f /tmp/.fake-ts-up ]; then
      printf '{"BackendState":"Running"}\n'
    else
      printf '{"BackendState":"NeedsLogin"}\n'
    fi
    ;;
  up)
    touch /tmp/.fake-ts-up
    ;;
esac
exit 0
