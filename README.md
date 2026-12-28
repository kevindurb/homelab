# homelab

Infrastructure for the homelab: Proxmox VE cluster on three HP EliteDesk 705
G4 minis, replacing the previous Kubernetes cluster. Managed with Ansible,
git-driven, applied from CI.

**Status: pre-migration.** The cluster still runs the old setup; see
[`MIGRATION.md`](./MIGRATION.md) for the plan and current phase.

## Layout (planned)

```
tailscale/policy.hujson   # tailnet policy, source of truth (see tailscale/README.md)
ansible.cfg
inventory/                # pve_hosts, guests, drone-04
roles/                    # common, pve_host, quadlet apps, ...
playbooks/                # site.yml etc.
.github/workflows/        # policy sync, lint, apply, drift-check
```

## Principles

- No live-reconfiguration by hand. Edit the repo, let CI apply it.
- No high availability. A failed node is fixed by restore-from-backup or
  reboot, not by automatic failover.
- Tailnet-only exposure. Every service is reached over Tailscale Serve; nothing
  new is exposed to the LAN or the internet.
- Backups are boring: nightly vzdump to drone-04, one-shot pre-migration dumps
  under `rust/pre-pve`, and (eventually) an off-site PBS at a friend's house.

## Where things are documented

- [`MIGRATION.md`](./MIGRATION.md) — the k8s → PVE migration plan and runbook
- `tailscale/README.md` — how the tailnet policy is managed
