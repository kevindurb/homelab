#!/usr/bin/env bash
# Local converge check: converge a playbook against a throwaway Fedora
# container with systemd (approximates the CI guest VM without QEMU).
# No ansible collections required — plain SSH, same as CI.
# Not a substitute for the CI VM test — macOS/Linux podman quirks apply.
#
# Usage: tests/bin/converge-local.sh <playbook> [extra-ansible-args...]
set -euo pipefail

PLAYBOOK=${1:?usage: converge-local.sh <playbook.yml> [ansible args]}
shift || true
IMAGE=${CI_IMAGE:-localhost/guest-localtest}
NAME="homelab-converge-$$"
WORK=$(mktemp -d)
trap 'podman rm -f "$NAME" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT

ssh-keygen -t ed25519 -N '' -f "$WORK/testkey" -q
podman run -d --name "$NAME" --systemd=always --privileged \
  -p 127.0.0.1::22 "$IMAGE" /sbin/init >/dev/null

# /var (and /root, which lives in /var) only appears once systemd finishes
# the ostree deployment dance; poll until we can install the key.
for _ in $(seq 1 45); do
  if podman exec "$NAME" sh -c 'mkdir -p /root/.ssh && chmod 700 /root/.ssh' \
     && podman cp "$WORK/testkey.pub" "$NAME":/root/.ssh/authorized_keys \
     && podman exec "$NAME" chmod 600 /root/.ssh/authorized_keys; then
    break
  fi
  sleep 2
done

SSH_PORT=$(podman port "$NAME" 22/tcp | head -1 | cut -d: -f2)

for _ in $(seq 1 45); do
  if ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
       -i "$WORK/testkey" -p "$SSH_PORT" root@127.0.0.1 true 2>/dev/null; then
    break
  fi
  sleep 2
done

INV="$WORK/inventory.yml"
cat > "$INV" <<EOF
# Same group layout as tests/inventory.yml; the container joins every group.
all:
  children:
    svc_core: { hosts: { $NAME: {} } }
    svc_monitoring: { hosts: { $NAME: {} } }
    media: { hosts: { $NAME: {} } }
    svc_arr: { hosts: { $NAME: {} } }
    immich: { hosts: { $NAME: {} } }
    svc_apps: { hosts: { $NAME: {} } }
    omada: { hosts: { $NAME: {} } }
    nas: { hosts: { $NAME: {} } }
    pve_nodes: { hosts: { $NAME: {} } }
  hosts:
    $NAME:
      ansible_connection: ssh
      ansible_host: 127.0.0.1
      ansible_port: $SSH_PORT
      ansible_user: root
      ansible_ssh_private_key_file: $WORK/testkey
      ansible_ssh_common_args: "-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR"
EOF

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"
ansible-playbook -i "$INV" "$PLAYBOOK" -e @tests/fixtures/vars.yml "$@"

echo "== second run: expecting changed=0"
ansible-playbook -i "$INV" "$PLAYBOOK" -e @tests/fixtures/vars.yml "$@" | tee "$WORK/recap.log"
if grep -E 'changed=[1-9][0-9]*' "$WORK/recap.log"; then
  echo "NOT IDEMPOTENT" >&2
  exit 1
fi

if [ "${VERIFY:-1}" = "1" ]; then
  LEG=$(basename "$PLAYBOOK" .yml)
  if [ -f "tests/verify/${LEG}.yml" ]; then
    echo "== verify: tests/verify/${LEG}.yml"
    ansible-playbook -i "$INV" "tests/verify/${LEG}.yml"
  fi
  if [ "$LEG" = "svc-core" ]; then
    echo "== stubbed-tailscale advertisement check"
    ansible -i "$INV" "$NAME" -m ansible.builtin.copy \
      -a "src=tests/bin/fake-tailscale.sh dest=/tmp/fake-tailscale mode=0755" >/dev/null
    ansible-playbook -i "$INV" "$PLAYBOOK" -e @tests/fixtures/vars.yml \
      -e tailscale_enroll=true -e tailscale_bin=/tmp/fake-tailscale
    ansible-playbook -i "$INV" tests/verify/services-stub.yml
  fi
fi
