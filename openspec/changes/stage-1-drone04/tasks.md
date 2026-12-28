## 1. Tailnet precondition

- [ ] 1.1 Look up drone-04's current tailnet tag in the admin console (do not guess)
- [ ] 1.2 PR adding `tag:gha` (tagOwners → group:admins) and one grant: `tag:gha` → that tag, `tcp:22` only; policy test passes
- [ ] 1.3 Merge; confirm the policy workflow applied it cleanly (gitops run green)

## 2. CI apply path

- [ ] 2.1 `apply.yml`: PR → no-op guard; `workflow_dispatch` → real run; push to main → apply; `concurrency` group; OIDC join as `tag:gha`
- [ ] 2.2 `drift.yml`: weekly; `--check --diff`; opens/updates one tracking issue on diff
- [ ] 2.3 First apply via dispatch against `inventory/stage1.yaml` (drone-04 only) with `--check --diff`; review output; then real apply
- [ ] 2.4 `ansible-lint` (from Stage 0) green on the new workflows

## 3. drone-04 storage

- [ ] 3.1 Gather facts on drone-04 (`setup` module); record in `inventory/host_vars/drone-04.yml`
- [ ] 3.2 Create `rust/backups/pve` + `rust/pre-pve` (record sizes, quota/reservation decision — do not starve `/media`)
- [ ] 3.3 NFS export of `rust/backups/pve` → 192.168.42.21-23 (prod) and 192.168.42.31-33 (staging), `no_root_squash,sync,no_subtree_check`; `showmount -e` from a mini and from a non-exported LAN host (must fail); `showmount -e` again from a staging node at Stage 2
- [ ] 3.4 Doc: `docs/storage-backup-layout.md`

## 4. UPS staging

- [ ] 4.1 Install nut on drone-04 (rpm-ostree layer preferred, quadlet fallback if not cleanly available); reboot once if layered; warn before/after (NFS pause)
- [ ] 4.2 Write real `ups.conf`/`upsd.conf`/`upsmon.conf` with `dummy-ups` swap noted; validate with dummy driver; capture `upsc` output
- [ ] 4.3 Install `nut_exporter`; confirm metrics endpoint text format on the chosen port (localhost-only until monitoring lands)
- [ ] 4.4 `SHUTDOWN.md`: thresholds, who runs what, in what order, why manual
- [ ] 4.5 Verify the k8s `nut` pod on drone-03 is untouched and still `Running`

## 5. Dump rehearsal (brings the k8s node into scope, minimally)

- [ ] 5.1 Create throwaway zvol `k8s/volumes/rehearsal-*` on the lightest k8s node
- [ ] 5.2 `zfs snapshot` + `zfs send | ssh drone-04 zfs recv rust/pre-pve/dryrun`; time each stage
- [ ] 5.3 Mount the received clone read-only on drone-04; count files, spot-check payload vs source
- [ ] 5.4 Destroy dry-run datasets both sides; `zfs list` confirms clean
- [ ] 5.5 Record timings, gotchas, and the verified command sequence in `docs/cutover-dump-rehearsal.md`
- [ ] 5.6 Size estimate: sum `k8s/volumes` used per node → confirm fit in `rust/pre-pve` with headroom for vzdump growth

## 6. Close out

- [ ] 6.1 MIGRATION.md: Stage 1 checklist ticked; Phase 1 marked "ready to propose"
- [ ] 6.2 `openspec validate stage-1-drone04` clean; then archive Stage 1 when Phase 1 begins
