# homelab

Infrastructure for the homelab: Proxmox VE cluster on three HP EliteDesk 705
G4 minis, replacing the previous Kubernetes cluster. Managed with Ansible,
git-driven, applied from CI.

**Status: Stage 0 — pre-migration.** The cluster still runs the old setup;
Stage 0 is repo + lint CI only and contacts no host. See
[`MIGRATION.md`](./MIGRATION.md) for the stage model and the plan.

## Layout

```
tailscale/policy.hujson   # tailnet policy, source of truth (see tailscale/README.md)
ansible.cfg
inventory/hosts.yaml      # drone-01..04, static IPs, none contacted yet
playbooks/site.yml        # baseline playbook (no-op until Stage 1+)
roles/common/             # baseline role skeleton
group_vars/all/vault.yml  # ansible-vault placeholder (encrypted)
.github/workflows/        # tailnet policy sync, lint (Stage 0)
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
- Stage 0 contacts no machine. First host contact happens in Stage 1 and is
  limited to drone-04. See [`MIGRATION.md`](./MIGRATION.md).

## Where things are documented

- [`MIGRATION.md`](./MIGRATION.md) — the stage model, k8s → PVE migration plan and runbook
- `tailscale/README.md` — how the tailnet policy is managed
