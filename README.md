# homelab

Infrastructure for the homelab: Proxmox VE cluster on three HP EliteDesk 705
G4 minis, replacing the previous Kubernetes cluster. Managed with Ansible,
git-driven, applied from CI. Guests are bootc VMs built from
`ghcr.io/kevindurb/guest`.

**Status: pre-hardware (staging not yet available).** Playbooks are fully
written and converge-tested in CI; hardware staging (Stage 2) has not run.
See [`MIGRATION.md`](./MIGRATION.md) for the stage model and the plan.

## Layout

```
tailscale/policy.hujson   # tailnet policy, source of truth (see tailscale/README.md)
ansible.cfg
inventory/hosts.yaml      # all nodes/guests; nothing is contacted until its stage
inventory/group_vars/     # all/vars.yml (non-secret), all/vault.yml (encrypted)
playbooks/                # one playbook per guest (svc-core, svc-arr, ...)
roles/                    # one role per service + podman_quadlet (quadlet renderer)
tests/                    # CI harness: boot script, fixtures, verify plays
.github/workflows/        # policy, lint, guest VM boot tests
openspec/                 # change proposals & specs (staged delivery)
```

## Principles

- No live-reconfiguration by hand. Edit the repo, let CI apply it.
- No high availability. A failed node is fixed by restore-from-backup or
  reboot, not by automatic failover.
- Tailnet-only exposure. Every service is reached over Tailscale Serve; nothing
  new is exposed to the LAN or the internet.
- Backups are boring: nightly vzdump to drone-04, one-shot pre-migration dumps
  under `rust/pre-pve`, and (eventually) an off-site PBS at a friend's house.
- Guests boot the `ghcr.io/kevindurb/guest` image (see
  `kevindurb/bootc`); Ansible owns configuration, never packages.

## CI

- `lint.yml` — ansible-lint, yamllint, vault decrypt check, syntax check.
- `test.yml` — runs [molecule](molecule/) scenarios against
  `ghcr.io/kevindurb/guest:latest` in podman: converges every guest playbook,
  verifies the rendered quadlets/units, fails on any non-idempotent second
  run. A dedicated `svc-core-stubbed` scenario exercises the tailscale
  advertisement path against a stubbed CLI. Also renders the PVE node role
  and asserts its contents (`tests/render/`).
- `apply.yml` / `drift.yml` (Stage 1+) — apply on merge, weekly drift check.

Local iteration: `molecule test -s <leg>` (needs podman; on arm64 hosts point
`GUEST_IMAGE` at a locally-built arm64 guest). CI is the authoritative
check — local is for iteration.

## Where things are documented

- [`MIGRATION.md`](./MIGRATION.md) — the stage model, k8s → PVE migration plan and runbook
- `tailscale/README.md` — how the tailnet policy is managed
- `tests/fixtures/README.md` — how CI supplies secrets without a vault
