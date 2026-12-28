## 1. Ansible skeleton (repo)

- [ ] 1.1 Create `ansible.cfg`, `inventory/hosts.yaml` — **drone-04 only** at this stage (a `pve` group placeholder may exist but must contain no PVE hosts yet); minis are added when they become PVE nodes
- [ ] 1.2 Create `roles/common` (base packages, sshd hardening drop-in, `tailscale` join state check, sysctl) and wire it into `playbooks/site.yml` scoped to drone-04
- [ ] 1.3 Vault-encrypt a placeholder `secrets.yml`; wire `ANSIBLE_VAULT_PASSWORD_FILE` via env
- [ ] 1.4 Add `.ansible-lint`, `.yamllint`; `ansible-lint` and `--syntax-check` pass clean on an empty play

## 2. CI workflows

- [ ] 2.1 `lint.yml`: on PRs touching `ansible/**` (or repo root), run yamllint + ansible-lint + syntax-check
- [ ] 2.2 `apply.yml`: on PR, `--check --diff` (diff in job log); on push to main, full apply against the drone-04-only inventory; `concurrency: ansible-apply`, `cancel-in-progress: false`
- [ ] 2.3 `tailscale/github-action` OIDC join with `tag:gha` (pending ACL tag from the policy PR); until that lands, gate the job on it being defined
- [ ] 2.4 `drift.yml`: weekly cron; `--check --diff`; open/update single tracking issue via `actions/github-script`
- [ ] 2.5 Add `ANSIBLE_VAULT_PASSWORD` as a repo secret (manual, one-time)

## 3. Tailnet ACL prerequisite

- [ ] 3.1 PR to `tailscale/policy.hujson`: add `tag:gha` tagOwners + grants granting `tag:gha` SSH (tcp:22) to drone-04's existing tag (check the console for drone-04's tag when writing the PR; likely `tag:infra`) — **additive only; no removals, no retagging**; policy test asserts pass
- [ ] 3.2 Verify `ssh drone-04` from a runner works through Tailscale SSH (`tailscale ssh` role path, or key-based fallback documented)

## 4. drone-04 storage

- [ ] 4.1 Create `rust/backups/pve` and `rust/pre-pve` datasets (currently 82% full pool — check headroom, set reservations/quotas sanely: `pre-pve` needs real headroom, do not clip `/media`)
- [ ] 4.2 fstab/systemd auto-mount points under `/mnt/rust/...` matching existing convention
- [ ] 4.3 NFS export `rust/backups/pve` to `192.168.42.21-23` with `no_root_squash`, `sync`, `no_subtree_check`; `exportfs -ra`; verify from another LAN host that export is refused
- [ ] 4.4 Document dataset layout in repo (`docs/storage-backup-layout.md`)

## 5. UPS staging on drone-04 (USB stays on drone-03)

- [ ] 5.1 Install `nut` on drone-04 (package or FCOS layer); do **not** start it against the real UPS
- [ ] 5.2 Write `ups.conf` (`dummy-ups` test config) + `upsd.conf`/`upsmon.conf` real templates for localhost-only monitoring; enable the service but with the dummy driver, or validate config via `upsdrvctl -t` / `upsd -u root -U`
- [ ] 5.3 Install `nut_exporter`, verify it serves on the chosen port with the dummy driver data
- [ ] 5.4 Write `SHUTDOWN.md` (thresholds, who shuts down what and in what order, why automation is deliberately absent)
- [ ] 5.5 Note in Phase-2 handoff (see MIGRATION.md): move UPS USB drone-03 → drone-04, switch nut from dummy to the real HID-2101 driver, delete the k8s `nut` app, verify `upsc` live

## 6. Dump-path rehearsal

- [ ] 6.1 Create throwaway zvol on a k8s node's `k8s/volumes`
- [ ] 6.2 Snapshot + `zfs send | ssh drone-04 zfs recv rust/pre-pve/dryrun`; time it
- [ ] 6.3 Clone received dataset read-only, count files + spot-check contents vs source
- [ ] 6.4 Destroy dry-run datasets on both sides; record timings & gotchas in `docs/cutover-dump-rehearsal.md`
- [ ] 6.5 Add a sizing estimate: sum of `k8s/volumes` used per node → confirm it fits in `rust/pre-pve` alongside future vzdump growth

## 7. Close out

- [ ] 7.1 README: repo status, pointers to MIGRATION.md + changes
- [ ] 7.2 `openspec validate` clean; change archived per workflow when Phase 0 is live
