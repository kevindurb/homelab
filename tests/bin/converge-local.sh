#!/usr/bin/env bash
# Local converge check: converge a playbook against a throwaway Fedora
# container with systemd (approximates the CI guest VM without QEMU).
# Not a substitute for the CI VM test — macOS/Linux podman quirks apply.
#
# Usage: tests/bin/converge-local.sh <playbook> [extra-ansible-args...]
set -euo pipefail

PLAYBOOK=${1:?usage: converge-local.sh <playbook.yml> [ansible args]}
shift || true
IMAGE=${CI_IMAGE:-localhost/guest-localtest}
NAME="homelab-converge-$$"
trap 'podman rm -f "$NAME" >/dev/null 2>&1 || true' EXIT

podman run -d --name "$NAME" --systemd=always --privileged "$IMAGE" /sbin/init >/dev/null

# Wait for systemd to come up inside
for _ in $(seq 1 30); do
  if podman exec "$NAME" systemctl is-system-running >/dev/null 2>&1; then break; fi
  sleep 2
done

INV="$(mktemp -d)/inventory.yml"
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
      ansible_connection: podman
      ansible_python_interpreter: /usr/bin/python3
EOF

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"
ansible-playbook -i "$INV" "$PLAYBOOK" -e @tests/fixtures/vars.yml "$@"

echo "== second run: expecting changed=0"
ansible-playbook -i "$INV" "$PLAYBOOK" -e @tests/fixtures/vars.yml "$@" | tee /tmp/converge-recap.$$.log
if grep -E 'changed=[1-9][0-9]*' /tmp/converge-recap.$$.log; then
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
