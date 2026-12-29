## Why

The approved plan rebuilt the production nodes blind: wipe the k8s minis,
install PVE, and discover every playbook/config mistake live, with the
cluster already down. We have three decommissioned Haswell desktops
(pre-November drone-01/02/03: i5-4590, 16/24/16 GiB DDR3, 480 GB Team NVMe
each) that can absorb that risk instead. A staging PVE cluster proves the
entire build — PVE install, guest creation, playbooks, backup jobs,
validation checklist — before a single production node is wiped. k8s keeps
serving production throughout; downtime shrinks to the final cutover.

## What Changes

- **New staging cluster**: `stage-pve-01/02/03` (192.168.42.31-33), installed
  from the `proxmox-ve` bootc image (`kevindurb/bootc`, published to
  `ghcr.io/kevindurb/proxmox-ve`) instead of the PVE ISO: composefs root on
  capped NVMe partition, ZFS retained solely as the `local-zfs` pool for
  guest zvols, noshared/no-HA, 3-node `pvecm` quorum. Built from
  the same repo and playbooks as production, parameterized by environment
  (`inventory/staging` + group_vars) — not a copy. Nodes are upgraded by
  rebuilding the image and `bootc upgrade`, never by apt on the node.
- **Guests** built with **empty/synthetic data only**, named with a
  `staging-` prefix on the **same tailnet** (`staging-svc-core`,
  `staging-haos`, …). No real data, ever, on staging. Guests are VMs
  booting `ghcr.io/kevindurb/guest` (fedora-bootc; see `kevindurb/bootc`
  change `guest-image`) seeded via cloud-init; the playbooks under test are
  the same ones the homelab CI boots and converges on every PR.
- **Shared CI/inventory discipline**: CI keeps applying prod only;
  staging is applied manually from the workstation. One playbook tree, two
  inventories; drift between them is a bug.
- **Rehearsal of the backup loop**: staging guests get nightly vzdump to
  `rust/backups/pve` (NFS, export extended to .31-33 — see
  `stage-1-drone04`), proving the job, retention, and one test restore
  end-to-end before production depends on it.
- **Cutover consequence**: when staging is green, Phase 2/3 of MIGRATION.md
  become a re-run of a proven procedure on `pve-01/02/03` (192.168.42.21-23)
  with data injected from `rust/pre-pve` dumps — not a first attempt.
- **Naming**: prod PVE nodes are `pve-01/02/03` (the MIGRATION.md open
  decision "keep drone-01..03" is superseded).

## Capabilities

### New Capabilities
- `staging-cluster`

### Modified Capabilities
- `nas-backup-storage` (in `stage-1-drone04`): NFS export scope extended to
  the staging nodes.

## Impact

- No k8s contact beyond what Stage 1 already allows; zero production risk
  while staging is built.
- Ansible inventory/group_vars gain a staging environment; playbooks must
  be environment-agnostic (hostnames/tags/IPs as variables). Playbooks do
  not apt-install on PVE nodes; node OS changes flow through image rebuilds.
- The `kevindurb/bootc` repo becomes a dependency of the migration: the
  `proxmox-ve` image is the node OS for staging now and production at
  cutover. Its rebuild cadence and ghcr publish become part of the node
  lifecycle.
- Two Tailscale naming registrations on the shared tailnet (`staging-*`).
- MIGRATION.md gains Stage 2; Phase 2/3 reworded as re-runs of the staging
  procedure; downtime section rewritten.
- Staging runs indefinitely; hardware disposition after cutover undecided
  (cold spare vs. teardown) — not a blocker.
- Not in scope: real-data restore rehearsal (stays with the
  `rust/pre-pve` dump path), staging→prod vzdump restore (explicitly
  rejected — cutover rebuilds from playbooks + dumps), HAOS/Vega-11
  passthrough and transcode validation (hardware absent on staging;
  accepted as known-untested until cutover).
