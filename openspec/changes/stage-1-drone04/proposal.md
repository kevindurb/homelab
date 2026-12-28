## Why

Stage 0 left the repo lint-clean but inert. Before freezing the cluster
(Phase 1), everything Stage 0 deliberately deferred needs to land: the ACL
that lets CI reach drone-04, the apply/drift workflows, the datasets and NFS
export the backups and PVE install will use, the staged UPS stack, and a
rehearsed dump path. This stage is the first to contact a live machine — and
it contacts **only drone-04**, additively, with the cluster untouched.

## What Changes

- **Tailnet**: additive `tag:gha` in `tailscale/policy.hujson` (tagOwners +
  SSH grant to drone-04's existing tag); no removals, no retagging. Applied by
  the existing policy workflow on merge.
- **CI**: `apply.yml` (PR: no-op gate until this merges; main: full apply,
  OIDC join) and `drift.yml` (weekly `--check --diff`, opens/updates an
  issue on drift). Both target drone-04 only; `pve` group stays empty.
- **drone-04 — storage**: `rust/backups/pve` (vzdump target, NFS-exported to
  192.168.42.21-23 for prod and 192.168.42.31-33 for the staging cluster,
  `no_root_squash`) and `rust/pre-pve` (cutover dumps).
- **drone-04 — UPS**: `nut` + `nut_exporter` installed, config validated
  against `dummy-ups`, not activated. USB stays on drone-03 feeding k8s nut.
- **Rehearsal**: snapshot/send/recv of a throwaway zvol from a k8s node into
  `rust/pre-pve/dryrun`, verified read-only, then destroyed. This is the
  Phase 1 dress rehearsal.
- **Inventory facts**: `host_facts` gather for drone-04 so Stage 2 starts from
  truth, not assumptions.

## Capabilities

### New Capabilities
- `nas-backup-storage`
- `ups-monitoring`
- `ansible-ci` (the apply/drift half; lint half shipped in Stage 0)

### Modified Capabilities

(none)

## Impact

- One tailnet policy commit (additive).
- drone-04 gains two datasets, one NFS export, two (inactive) services.
  `/media`, sanoid jobs, and all k8s node files are untouched.
- One read-only touch of a k8s node during the rehearsal (zfs snapshot +
  send of a *throwaway* dataset created for the purpose; destroyed after).
- No k8s objects created, modified, or deleted. No workload is quiesced.
