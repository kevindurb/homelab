## Why

The lab overlay (`lab/nodes/Containerfile`) exists to work around gaps in
`ghcr.io/kevindurb/proxmox-ve` that the current base image no longer has:
the overlay reinstalls cloud-init (already in the base, NoCloud-configured),
installs `sudo` (missing from the base — the one real gap), bakes a
hostname that lima's cloud-init cidata overrides at first boot anyway, and carries a
"routing fix" whose target (the old static `vmbr0` with a dead gateway) no
longer exists in the base. Hostname and routing are both cloud-init's job
now; the overlay should not exist at all.

## What Changes

- **bootc repo** (`containers/proxmox-ve`): add `sudo` to the image, and add
  `pve-hostname-hosts.service`, a boot-time unit mapping the hostname to the
  primary global IPv4 in `/etc/hosts` before `pve-cluster.service` starts
  (pmxcfs refuses to start when the hostname only resolves to loopback,
  which wedges `multi-user.target`, blocks cloud-final, and hangs lima's
  boot probe). Both published via CI.
- **homelab repo**: delete `lab/nodes/Containerfile`. `lab/build-nodes.sh`
  installs disks straight from `ghcr.io/kevindurb/proxmox-ve:latest`.
- `lab/setup-cluster.sh` gains root-key seeding (generate root keypairs on
  each node, authorize joiners in node 1's `/etc/pve/priv/authorized_keys`) —
  required for `pvecm add --use_ssh`; without it node joins fail with
  `Permission denied (publickey)`.
- Node hostname comes from lima's cidata (`local-hostname: lima-<instance>`,
  applied by the base image's `set_hostname`/`update_hostname` modules) —
  nodes will be `lima-lab-pve-1..3` instead of `lab-pve-1..3`. PVE identity
  follows the hostname; `setup-cluster.sh` already reads `hostname`
  dynamically, so no script change.
- Node networking/routing via cloud-init: lima's cidata carries a DHCP
  `network-config`; the base image's ENI (ifupdown2) renderer turns it into
  `interfaces.d/50-cloud-init`. The overlay's hardcoded `ip route replace
  default via 192.168.104.2` oneshot and the dead `vmbr0` sed are dropped.
- `lab/README.md` updated to match (no overlay, hostname note, rebuild flow).

**BREAKING** (lab only): rebuilt nodes come up as `lima-lab-pve-N`, not
`lab-pve-N`. The lab is disposable by design; rebuild from scratch.

## Capabilities

### New Capabilities
- `lab-node-image`: contract for how lab node images are produced and what
  they must provide (sudo present, cloud-init handshake via lima cidata, no
  overlay image).

### Modified Capabilities
None.

## Impact

- `~/projects/bootc` `containers/proxmox-ve/Containerfile` (+ image rebuild
  via CI; arm64 included).
- `lab/nodes/Containerfile` (deleted), `lab/build-nodes.sh`,
  `lab/README.md`.
- `lab/build-nodes.sh` gained an `OCI_DIR` escape hatch (install from a
  local OCI layout via `skopeo copy`) because podman's store can end up
  missing a blob referenced by the arm64 manifest.
- Existing `lab/images/*.raw` disks and `generated/` yamls are stale;
  rebuild via `lab/build-nodes.sh`.
- Dependency: lab rebuild must wait for the sudo-bearing image to be
  published (verify the published image contains `sudo` before rebuilding).
