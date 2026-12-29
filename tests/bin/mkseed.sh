#!/usr/bin/env bash
# Create a cloud-init NoCloud seed for the CI guest.
# Usage: mkseed.sh <out.iso> <hostname> <authorized-pubkey-file>
set -euo pipefail

OUT=${1:?output iso path}
HOSTNAME_=${2:?hostname}
PUBKEY_FILE=${3:?public key file}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/user-data" <<EOF
#cloud-config
users:
  - name: ci
    sudo: ALL=(ALL) NOPASSWD:ALL
    groups: wheel
    shell: /bin/bash
    ssh_authorized_keys:
      - $(cat "$PUBKEY_FILE")
ssh_pwauth: false
disable_root: true
EOF
printf 'instance-id: ci-%s\nlocal-hostname: %s\n' "$RANDOM$RANDOM" "$HOSTNAME_" > "$WORK/meta-data"

cloud-localds "$OUT" "$WORK/user-data" "$WORK/meta-data" >/dev/null
