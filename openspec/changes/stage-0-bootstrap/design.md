## Context

The k8s cluster is still serving production traffic; nothing in this change
may perturb it. Stage 0 exists so that when we quiesce the workloads later,
the dump path is already proven and the repo is ready to manage the new hosts.
drone-04 is the only always-on, non-k8s machine and therefore the natural home
for pre-migration state and backup targets.

Hard rule for this stage: **nothing touches the running cluster.** No k8s
objects are created/modified/deleted, no node is drained or rebooted, and the
inventory lists **drone-04 only** until the PVE nodes are rebuilt (that is a
later phase). Where similar work already exists in-cluster (notably `nut`),
this change adds the replacement side-by-side and leaves the k8s original
untouched until the cleanup phase removes it.

Current state: `homelab` repo contains only the policy workflow and the
migration doc; no Ansible. drone-04 exports only `/media` today. The UPS
currently reports to the host that held the USB cable (a k8s node, about to be
wiped).

## Goals / Non-Goals

**Goals**
- A repo where `ansible-playbook --syntax-check`, `--check --diff`, and a real
  apply all work from CI against tailnet-reachable hosts, with OIDC auth.
- `rust/pre-pve` and `rust/backups/pve` datasets + restricted NFS export, with
  a **rehearsed** snapshot→send→recv→verify procedure.
- UPS monitoring staged on drone-04 (`nut` installed and config-tested with
  `dummy-ups`) but deliberately inactive until the wipe window; the live UPS
  feed stays with the in-cluster `nut` on drone-03 until then.
- Inventory scoped to drone-04 only; the minis join inventory when they are
  PVE hosts, so CI can never accidentally converge the live k8s nodes.

**Non-Goals**
- No host is reinstalled; no k8s workload is scaled down; no data migrates.
- No PVE installation (Phase 2) and no guest creation.
- No ACL changes to the tailnet in this change (separate PR later adds
  `tag:pve` / `tag:gha` and the SSH rules the CI runner uses to reach the hosts).
- No PBS; vzdump to `rust/backups/pve` is the designed backup target.

## Decisions

1. **OIDC federation over stored SSH keys.** `tailscale/github-action` creates
   an ephemeral, tagged node per run; ACLs gate what it can reach (tcp 22 to
   the managed hosts). Alternative considered: a dedicated CI user + SSH key
   in GitHub secrets — rejected (long-lived credential in CI, wider blast radius).
2. **Vault for secrets; `ANSIBLE_VAULT_PASSWORD` the only GitHub secret.**
   Alternative: Bitwarden SM CLI at apply time. Rejected for now: it spreads
   the dependency surface into CI and adds a bootstrap problem (the SM token
   would itself be a GitHub secret, so no net gain). Revisitable.
3. **NFS export with `no_root_squash` scoped to the three PVE IPs only.**
   PVE writes vzdump archives as root; squashing would corrupt archives.
   Scope is exactly `192.168.42.21-23`, export of one dataset only; `/media`
   is not exported with different options.
4. **Verify the dump path before any wipe.** A dry run (throwaway dataset) is
   a hard gate in Phase 1. Cost is trivial; absence is catastrophic.
5. **PVE backup via `vzdump --mode snapshot`** (not stop) to avoid downtime of
   guests during backups; HAOS fallback to stop-mode if guest agent misbehaves
   (decided in Phase 2 when measured, not now).
6. **nut staged on drone-04, activated at the cutover.** The UPS USB lives on
   drone-03 feeding the in-cluster `nut` app, which must keep working until
   the k8s nodes are wiped. In this stage drone-04 gets nut + nut_exporter
   installed and a config validated with `dummy-ups`; the cable moves and the
   k8s deployment is deleted in Phase 2. FCOS packaging: if a layer is
   painful, a quadlet for the exporter only; `nut` itself is a stock RPM.
7. **Branch protection unavailable** (GitHub free, private repo): CI red/green
   is advisory; merge discipline is manual. Recorded in MIGRATION.md §3.

## Risks / Trade-offs

- [NFS export of backup target is writable by the PVE nodes] → Root squash off
  only on that one export, source IP-restricted; a compromised PVE node could
  poison backups → accepted (documented; off-site PBS remains the real fix,
  later).
- [OIDC federation misconfigured → CI applies nothing or fails closed] → Safe
  failure direction; first live apply is verified manually by watching logs.
- [UPS USB move breaks k8s nut on drone-03] → The USB cable is not moved in
  this stage. drone-04 gets nut installed and its config validated against
  `dummy-ups`; activation happens in Phase 2 when k8s is being dismantled.
- [Accidental convergence of the k8s nodes by CI] → Inventory contains only
  drone-04; the `pve-hosts` group is added in the PVE-install phase; the
  apply job additionally guards on `--limit` matching drone-04 until then.
- [Dump-path dry run touches shared `rust` pool] → dry run uses a 1 GiB
  throwaway dataset created and destroyed inside the change; no other rust
  consumer is affected.
- [Drift workflow noises] → weekly check opens one tracking issue, updated not
  duplicated; closing it is the operator's call.

## Migration Plan

This change *is* the migration-enabling layer. Order:

1. Land ansible-ci (repo scaffold, workflows, vault) — verify lint/check job
   green on a trivial no-op playbook.
2. drone-04: datasets, export, nut config validated against `dummy-ups` —
   verify with `ssh drone-04 zpool list`, `showmount -e drone-04`, `upsc`
   against the dummy driver.
3. Dry-run dump: create throwaway zvol on a k8s node, zfs send → recv into
   `rust/pre-pve/dryrun`, mount clone read-only, compare file counts+sha, then
   destroy both. Record commands in the runbook.
4. Add `ansible-lint` pass on everything; PR; merge.

Rollback: everything here is additive. Disable the workflows, remove the NFS
export, destroy the dry-run datasets and staged nut config. Nothing touches
k8s; the UPS never moves in this change.

## Open Questions

- Does drone-04 FCOS have `nut` in a layer or available via rpm-ostree without
  a reboot-sensitive change? (Resolve in implementation; quadlet fallback noted.)
- Should the weekly drift job open a GitHub issue or post to ntfy when drift is
  found? (Default: GitHub issue; trivial to switch.)
- Exact `tag:gha` ACL PR contents — deliberately deferred; this change does
  not depend on it (apply access can use the existing `tag:k8s-node` SSH rule
  interim? No — cleaner to land the ACL PR first; tracked as a prerequisite
  in tasks.)
