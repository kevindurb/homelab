## Why

The Proxmox cutover cannot start until its foundation exists: an Ansible repo
that can actually reach the machines, CI that can apply it safely, a verified
dump path off the k8s nodes onto `rust`, and drone-04 ready to receive vzdump
backups and watch the UPS. None of this touches production yet; everything here
is additive and verifiable in place. Doing it first means Phase 1 (cutover
dump) is a procedure we rehearse, not one we improvise.

## What Changes

- **Repo/CI scaffolding**: populate this repo with the Ansible skeleton —
  inventory (`drone-01..04`), `ansible.cfg`, `roles/common` (base users, SSH,
  tailscale join, sysctl incl. ZFS ARC cap notes for the PVE nodes),
  ansible-lint config, and GitHub Actions workflows for lint, PR-time
  `--check --diff`, main-branch apply (OIDC via Tailscale, no stored SSH
  keys), and a weekly drift check. Ansible vault for secrets, with
  `ANSIBLE_VAULT_PASSWORD` as the only GitHub Actions secret.
- **New drone-04 services**: two new datasets on the `rust` pool
  (`rust/backups/pve` for vzdump archives, `rust/pre-pve` for the one-shot
  pre-migration dumps), an NFS export of `rust/backups/pve` restricted to the
  three EliteDesk IPs, `nut` + `nut_exporter` installed and pointed at the UPS
  (USB moved to drone-04).
- **Verified dump path**: a throwaway-dataset test of
  `zfs send | zfs recv` from a k8s node to `rust/pre-pve`, plus a read-back
  verification procedure (clone, mount read-only, spot-check files). This
  de-risks Phase 1 rather than discovering problems mid-cutover.
- **PVE prerequisites**: install media for Proxmox VE prepared, and the
  ansible inventory already contains the three minis and drone-04 (even
  though the minis can't be managed until they become PVE hosts — they stay
  k8s workers until Phase 2).

Explicitly out of scope: wiping or reinstalling anything, touching the
running k8s cluster, any guest creation, PBS, and the `tailscale/policy.hujson`
policy changes (adding `tag:gha` to the tailnet policy is a follow-up PR once
the Ansible SSH path is proven).

## Capabilities

### New Capabilities
- `ansible-ci`: Ansible scaffolding with PR-time lint/check, main-branch
  apply via GitHub Actions + Tailscale OIDC, weekly drift detection, and
  vault-based secrets.
- `nas-backup-storage`: rust-pool datasets and NFS export for vzdump and the
  pre-migration dump; verified zsend/zrecv procedures.
- `ups-monitoring`: NUT on drone-04 with a Prometheus exporter endpoint.

### Modified Capabilities

(none — all new)

## Impact

- `kevindurb/homelab` repo gains content (`ansible.cfg`, `inventory/`,
  `roles/`, `.github/workflows/{lint,apply,drift}.yml`, vault scaffolding,
  `ansible-lint` config, `.ansible-lint`).
- GitHub repo gains one secret (`ANSIBLE_VAULT_PASSWORD`) and three new
  workflows; `policy.yml` already exists and is unaffected.
- drone-04 gains two datasets and services; `/media` and existing NFS exports
  are untouched. The UPS USB moves from its current location to drone-04.
- Tailnet ACL is NOT modified by this change (a `tag:pve`/`tag:ghe` policy
  update ships as its own PR when Ansible first needs to reach the hosts).
