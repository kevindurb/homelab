## Context

`lab/nodes/Containerfile` overlays `ghcr.io/kevindurb/proxmox-ve` to paper
over old base-image gaps. Current state of the published base (verified
2026-12-30 via `podman run … dpkg-query`):

- `cloud-init` installed + enabled (`cloud-init.target`), NoCloud-only,
  ENI (ifupdown2) renderer — a superset of what the overlay installed.
- `sudo` — **absent** (the overlay's one genuinely needed package).
- No `vmbr0`/external NIC config — networking is seed/cidata-provided; the
  overlay's `sed` of `/etc/network/interfaces` is a no-op.
- No static default-route unit is needed: lima's cidata `network-config`
  declares DHCP on the guest NIC; the ENI renderer writes
  `interfaces.d/50-cloud-init`; the lima user-v2 DHCP hands out the default
  route (verified: `default via 192.168.104.2 dev eth0`).
- lima's cidata always sets `local-hostname: lima-<instance>` and the base
  image's `set_hostname` applies it — the overlay's baked hostname never
  survived first boot.

### The real blocker found during verification

First boot of the overlay-free image stalls `multi-user.target`:

1. cloud-init maps the hostname to `127.0.1.1` only (`manage_etc_hosts:
   localhost` in the base image).
2. `pve-cluster.service` (pmxcfs) refuses to start: "Unable to resolve node
   name '<hostname>' to a non-loopback IP address" and exits 255.
3. `pve-sdn-commit` / `pve-firewall-commit` then retry forever;
   `multi-user.target` never completes; `cloud-final.service` never runs;
   lima's `/run/lima-ssh-ready` never appears, so `limactl start` hangs for
   10 minutes and exits non-zero.

This affects any seedless DHCP boot of the image, not just lima, so the fix
belongs in the image: `pve-hostname-hosts.service` (runs before
`pve-cluster.service`) appends `<primary global IPv4> <hostname>
# pve-hostname-hosts` to `/etc/hosts` on every boot, replacing its own
previous line. Verified live on a running node: after adding the entry,
`pve-cluster`, `pve-sdn-commit`, `pve-firewall-commit` all go active,
`/run/lima-ssh-ready` appears, and `limactl start` returns immediately.

## Goals / Non-Goals

**Goals:**
- One image, no overlay: lab nodes install straight from
  `ghcr.io/kevindurb/proxmox-ve`.
- Fresh seedless boot reaches a limactl-"running" state unattended.
- `sudo` ships in the image (needed by `limactl shell … -- sudo …` and
  `lab/setup-cluster.sh`).

**Non-Goals:**
- No changes to the cidata lima generates, or to PVE's seed contract
  (a seed may still pin its own static `<ip> <hostname>` line; the new unit
  leaves pre-existing non-loopback mappings alone).
- No debugging of the benign `scripts-per-boot` exit-1 (lima still reaches
  ready; out of scope).
- Not touching the `cloud-init …` config semantics beyond what's needed.

## Decisions

### `sudo` in `containers/proxmox-ve`, not `debian-trixie`
Smallest blast radius; the PVE image is the interactive hypervisor image.

### Hostname→IP mapping via boot unit, not seed, not lima config
lima cannot inject `/etc/hosts` entries and its `local-hostname` is not a
routable address; cloud-init's `manage_etc_hosts: localhost` deliberately
only writes loopback lines. The only correct place for a DHCP-derived
mapping is a boot step that runs after the NIC is configured but before
pmxcfs starts. `network-online.target` + `Before=pve-cluster.service`
satisfies both. A bootcmd/provision hook ran too early (no IP yet) or too
late (after pmxcfs hit its restart limit), respectively.

### `build-nodes.sh` installs from the published image, with an OCI escape hatch
`--source-imgref containers-storage:<img>` fails here because podman's
store loses a blob referenced by the arm64 manifest on (clean) pulls.
`OCI_DIR=images/proxmox-ve.oci` + `skopeo copy … oci:…` sidesteps the
store entirely; documented in the README. Default remains the registry.

### Cluster join keys seeded by setup-cluster.sh, not the image
`pvecm add --use_ssh` requires the joining node's root pubkey to already be
authorized on node 1. The first cluster formation proved this: seeding
`/etc/pve/priv/authorized_keys` on node 1 with each joiner's pubkey makes
`pvecm add` work with no manual steps. Kept in the script (lab-specific
concern), not the image (multi-tenant concern).

### First-boot end-to-end flow
Fresh node: systemd boots → `pve-hostname-hosts.service` (Before=pve-cluster)
maps hostname→primary IPv4 → pmxcfs starts → pve services settle →
`multi-user.target` → cloud-final runs lima's per-boot scripts
(`/run/lima-ssh-ready`, guest agent) → `limactl start` returns → `setup-cluster.sh`
forms the cluster. Verified end-to-end 2026-12-30: all three nodes booted
unattended and the cluster reached quorate (1) with 3 voters.

### Node naming
Instances stay `lab-pve-N` (lima names); guest hostnames become
`lima-lab-pve-N`. PVE identity follows the hostname.
`setup-cluster.sh` reads `hostname` dynamically — no changes needed.

## Risks / Trade-offs

- [Two actors writing /etc/hosts] → The unit only adds/replaces its own
  `# pve-hostname-hosts` line and leaves other mappings (e.g. a seed's
  static entry) untouched.
- [IP changes across rebuilds] → The line is rewritten every boot, so a new
  DHCP address replaces the stale one automatically.
- [Build-machine-only wart] → nodes installed before this unit lands are
  still broken; full wipe+rebuild required (cheap for a lab).
- [Ordering] → image must publish (GHCR) before nodes are rebuilt; CI
  verifies amd64+arm64 builds.

## Migration Plan

1. bootc repo: commit sudo + `pve-hostname-hosts` (done: 5413c75, af1b250);
   CI publishes `ghcr.io/kevindurb/proxmox-ve:latest`.
2. homelab repo: delete overlay, rewire `build-nodes.sh`, update README
   (done); verify published image contains sudo + the unit.
3. Wipe & rebuild disks (`rm -rf images generated`, `build-nodes.sh`),
   `limactl delete` old instances first.
4. Fresh-boot all three nodes; expect `limactl start` to return cleanly;
   verify `cloud-init status`, `sudo`, `pvecm create/add`, quorate cluster.

## Open Questions

None.
