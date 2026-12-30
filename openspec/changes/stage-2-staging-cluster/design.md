## Context

Stage 0 left a lint-clean repo; Stage 1 (in flight) preps drone-04. The
original plan wiped the k8s minis and built PVE live. This change builds the
same thing twice: once on three retired Haswell desktops where failure is
free, once for real. Everything learned on staging transfers; nothing on
staging may touch production data.

Staging hardware (ex-drone-01/02/03, collected 2026-09-25):

| Node | CPU | RAM | Disk | Notes |
|---|---|---|---|---|
| stage-pve-01 | i5-4590 4C/4T | 16 GiB | 480 GB NVMe + 240 GB MX100 | NVMe: composefs root (capped) + `local-zfs` on the remainder; SATA SSD unused |
| stage-pve-02 | i5-4590 4C/4T | 24 GiB | 480 GB NVMe + 56 GB OCZ | same split; OCZ too small for anything |
| stage-pve-03 | i5-4590 4C/4T | 16 GiB | 480 GB NVMe + 954 GB SPCC | same split; SPCC unused |

IP plan: stage-pve-01/02/03 → 192.168.42.31/32/33. prod pve-01/02/03 →
.21/.22/.23 (the old minis). Same `/24`; static addresses carried by the
per-node NoCloud seeds (no DHCP reservations).

## Goals / Non-Goals

**Goals**
- A `pvecm` 3-node staging cluster on PVE running from the `proxmox-ve`
  bootc image, built entirely from this
  repo's playbooks with an environment-scoped inventory.
- Every Phase 3 guest built and validated on staging with the Phase 3
  checklist (responds on tailnet name, pocket-id auth, grafana metrics,
  vzdump succeeds).
- Backup loop proven once end-to-end: staging vzdump → `rust/backups/pve`
  → test restore of one guest into staging.
- The repo's playbooks become environment-agnostic; the prod run at cutover
  is a re-execution.
- The `proxmox-ve` bootc image is proven as the node OS end-to-end: install,
  `pvecm`, guests, vzdump, and one `bootc upgrade` + `bootc rollback` cycle.

**Non-Goals**
- No real k8s data on staging (dumps, restores of real apps, media).
- No staging→prod image/backup restore; cutover rebuilds from playbooks.
- No Vega 11 / USB-dongle passthrough validation (hardware absent).
- No committed timeline; staging runs until the team is confident, then
  cutover is proposed as its own change.

## Decisions

1. **One playbook tree, two inventories.** `inventory/staging/` and
   `inventory/production/` sharing roles; host identity (node name, IPs,
   `staging-` prefix, tailnet tags) comes from inventory/group_vars, never
   from conditionals inside tasks. `ansible-playbook -i
   inventory/staging/...` is the supported staging invocation; CI continues
   to target production only.
2. **Same tailnet, `staging-` hostname prefix.** No second tailnet, no
   policy fork; `tag:gha` and guest tags apply unchanged. Names never
   collide with prod (`staging-jellyfin` vs `jellyfin`).
3. **Nodes boot the `proxmox-ve` bootc image, not the PVE ISO.** The image
   (`containers/proxmox-ve` in `kevindurb/bootc` — bootcrew Debian-unstable
   bootc base, PVE 9 from the `pve-no-subscription` trixie repo, stock
   `proxmox-kernel-*-pve`) is published to `ghcr.io/kevindurb/proxmox-ve` and
   installed from a bootc-generic ISO built by `just build-image` in that
   repo. Per-node identity (hostname, `/etc/hosts` node line, root SSH key,
   vmbr0 network-config) comes from a per-node NoCloud seed attached at
   first boot — the image bakes no identity and ships no bridge, so a
   seedless first boot brings up no networking; the seed must be attached
   before first power-on. Root is composefs on the NVMe, capped (~150 GiB, final call at
   install time); the remainder of each NVMe becomes the `local-zfs` pool
   for guest zvols. SATA SSDs stay unused. ARC cap and KSM-off carry over
   to that pool. Secure Boot stays off (the PVE kernel is unsigned).
   Rationale: staging is the proving ground for the exact artifact prod
   will run; node updates become rebuild → `bootc upgrade` (atomic,
   hypervisor-rollbackable) instead of apt on a mutable root. Replaces the
   former whole-disk-ZFS-root plan; ZFS is retained only where it pays —
   guest zvols — not under the hypervisor root.
4. **The image is the package manager.** Nothing apt-installs on a node at
   apply time; anything a node needs is added to the image and rolled out
   with it. Ansible owns `/etc` only (network, sysctl/modprobe, systemd
   drop-ins). PVE itself is upgraded by rebuilding the image deliberately,
   staging first. `bootc rollback` is the escape hatch and never touches
   pmxcfs, zvols, or guest disks.
5. **Synthetic data only.** A stateful guest may carry a fixture (a few
   rows, two files) if — and only if — that fixture is required to exercise
   its restore/upgrade procedure; otherwise guests stay empty.
6. **Staging vzdumps count as rehearsal, not backup.** Retention mirrors
   prod so the nightly job and alert path are genuinely tested, but nothing
   on staging is precious; any staging dataset may be destroyed at will.
7. **Cutover rebuilds, never restores-across-clusters.** Staging and prod
   are different hardware; the durable artifact is the repo and the image,
   not a disk image.

## Risks / Trade-offs

- [Playbooks drift between "tested on staging" and "what prod gets"] →
  single tree, environment differences isolated to inventory/group_vars;
  any prod-only variable introduced at cutover is a red flag in review.
- [Staging horsepower mistaken for prod sizing] → RAM ceilings differ
  (16/24/16 GiB vs 22 GiB prod minis); size prod guests from playbook
  defaults, not from whatever staging tolerated.
- [Silent NFS export mismatch] → stage-1-drone04 export list must include
  .31-33 before staging's first vzdump; `showmount` from a staging node is
  the check.
- [bootc substrate fights PVE] (pmxcfs/corosync on composefs; kernel follows
  the image, not apt) → staging exists to surface this before prod; upgrade
  one node at a time; `bootc rollback` is the hypervisor-only escape hatch
  and never touches cluster state or zvols.
- [Debian unstable + trixie-PVE skew breaks an image rebuild] → rebuilds are
  deliberate events (verify `apt-cache policy` in build logs, boot-test
  before rolling to staging nodes); the accepted-risk list in the image
  README stays in force until cutover.
- [Staging nodes baked with the wrong identity] → the image bakes no
  identity and ships no bridge; each node gets a per-node NoCloud seed
  (hostname, `/etc/hosts` line, root SSH key, vmbr0 config) made for that
  node, attached at first boot. The ISO is built without a user blueprint —
  `just build-image`'s shared `config.toml` (`autumn`) must NOT be used for
  it — and a seedless first boot brings up no networking.
- [Tailnet name confusion during cutover] → cutover checklist renames
  nothing; prod guests register the clean names once k8s services are gone.
- [Stall: staging never declared "done"] → the exit criterion is the Phase 3
  validation checklist executed green on staging, recorded in this change's
  tasks; cutover proposal references it.
- [Excess scope: rebuilding every guest before any feedback] → iterate
  guest-by-guest in the Phase 3 order; each is independently verifiable.

## Migration Plan

1. Stage 1 (drone-04) merges, including the NFS export extension to
   192.168.42.31-33.
2. Publish `ghcr.io/kevindurb/proxmox-ve` (record digest); build the
   bootc-generic ISO via `just build-image` in `kevindurb/bootc` from a
   build that includes the `proxmox-ve-cloud-init` change, with no user
   blueprint (identity comes from the seeds, not the image). Build one
   NoCloud seed per node (hostname, `/etc/hosts` line, root SSH key, static
   vmbr0); boot-test the ISO with a seed in QEMU. Wipe and install
   stage-pve-01/02/03 from USB with the seed attached from first power-on:
   Secure Boot off, NVMe root capped (~150 GiB), remainder as `local-zfs`
   zpool. `pvecm` create/add; one `bootc upgrade` + `bootc rollback` cycle
   on one node; ARC cap; KSM off; `tailscale up` per node.
3. Parameterize repo for two environments; lint + `--check` against staging
   inventory.
4. Build guests in Phase 3 order with the prod playbooks; validate each
   against the Phase 3 checklist.
5. Enable vzdump job targeting `rust/backups/pve`; run one manual backup +
   one test restore of a scratch guest; verify alert path fires on a
   deliberately failed job (or document why not).
6. Record the green run; open the cutover (Phase 1–4) change proposal.

Rollback: `wipefs` the staging NVMes and reinstall, or power the boxes off.
Nothing in this change touches k8s, drone-04 beyond the export line, or any
production identity.

## Open Questions

- Static config for .31-33 on the LAN — resolved: the per-node seeds carry
  it (vmbr0 static address + `/etc/hosts` line); no DHCP reservations
  needed. The image ships no `vmbr0` and hostname `pve`; the seed sets both.
- NVMe root size at install time (default ~150 GiB) — confirm it leaves the
  intended `local-zfs` remainder; adjust freely, the pool is created after.
- Where image builds live: manual `just build-image` + push vs. CI in
  `kevindurb/bootc` — fine manually for staging; decide before cutover so
  prod node upgrades have a repeatable path.
- Whether staging keeps `staging-` tags distinct in tailnet ACL grants —
  likely unnecessary while names differ and tags match prod semantics;
  confirm during policy PR review.
- Final disposition of the Haswells after cutover (cold spare vs. teardown)
  — explicitly deferred.
