## Context

Stage 0 left a lint-clean repo; Stage 1 (in flight) preps drone-04. The
original plan wiped the k8s minis and built PVE live. This change builds the
same thing twice: once on three retired Haswell desktops where failure is
free, once for real. Everything learned on staging transfers; nothing on
staging may touch production data.

Staging hardware (ex-drone-01/02/03, collected 2026-09-25):

| Node | CPU | RAM | Disk | Notes |
|---|---|---|---|---|
| stage-pve-01 | i5-4590 4C/4T | 16 GiB | 480 GB NVMe + 240 GB MX100 | use NVMe only |
| stage-pve-02 | i5-4590 4C/4T | 24 GiB | 480 GB NVMe + 56 GB OCZ | OCZ too small; NVMe only |
| stage-pve-03 | i5-4590 4C/4T | 16 GiB | 480 GB NVMe + 954 GB SPCC | use NVMe only |

IP plan: stage-pve-01/02/03 → 192.168.42.31/32/33. prod pve-01/02/03 →
.21/.22/.23 (the old minis). Same `/24`, static via DHCP reservation or
static config during PVE install.

## Goals / Non-Goals

**Goals**
- A `pvecm` 3-node staging cluster on PVE + ZFS, built entirely from this
  repo's playbooks with an environment-scoped inventory.
- Every Phase 3 guest built and validated on staging with the Phase 3
  checklist (responds on tailnet name, pocket-id auth, grafana metrics,
  vzdump succeeds).
- Backup loop proven once end-to-end: staging vzdump → `rust/backups/pve`
  → test restore of one guest into staging.
- The repo's playbooks become environment-agnostic; the prod run at cutover
  is a re-execution.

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
3. **Whole-disk ZFS on the NVMe, mirroring prod.** The SATA SSDs are left
   out of the ZFS pool (mixed-age, unknown wear); they can hold scratch or
   nothing. ARC cap and KSM-off carry over from the prod design.
4. **Synthetic data only.** A stateful guest may carry a fixture (a few
   rows, two files) if — and only if — that fixture is required to exercise
   its restore/upgrade procedure; otherwise guests stay empty.
5. **Staging vzdumps count as rehearsal, not backup.** Retention mirrors
   prod so the nightly job and alert path are genuinely tested, but nothing
   on staging is precious; any staging dataset may be destroyed at will.
6. **Cutover rebuilds, never restores-across-clusters.** Staging and prod
   are different hardware with different ZFS pool layouts; the durable
   artifact is the repo, not a disk image.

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
2. Wipe and install PVE on stage-pve-01/02/03 (ZFS on NVMe, Secure Boot
   off); `pvecm` create/add; ARC cap; KSM off.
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

- DHCP reservations vs. static config for .31-33 on the LAN — resolve at
  install time (either is fine; document choice in inventory).
- Whether staging keeps `staging-` tags distinct in tailnet ACL grants —
  likely unnecessary while names differ and tags match prod semantics;
  confirm during policy PR review.
- Final disposition of the Haswells after cutover (cold spare vs. teardown)
  — explicitly deferred.
