## Why

Everything needed to execute the migration must exist and be proven *before*
anything touches the running cluster: a repo that can apply Ansible, CI that
can lint/check/apply it, a verified `zfs send` dump path onto the `rust` pool,
backup destinations for vzdump, and UPS monitoring that survives the move.
This change is deliberately **zero-impact**: nothing it does modifies, stops,
or reboots any workload or node in the current Kubernetes cluster. drone-04
gains services and two datasets; everything else is repo and CI plumbing.

## What Changes

- **Repo/CI scaffolding**: `ansible.cfg`, inventory, `roles/common`, lint
  config, and GitHub Actions workflows: PR-time `--check --diff`, main-merge
  apply (OIDC via Tailscale, no stored SSH keys), weekly drift-check issue.
  Inventory covers **drone-04 only** at this stage; the PVE nodes join the
  inventory in the PVE-install change, after they are rebuilt.
- **drone-04 additions only**: `rust/backups/pve` and `rust/pre-pve` datasets,
  an NFS export of `rust/backups/pve` restricted to 192.168.42.21-23, and
  `nut` + `nut_exporter` installed with config staged and validated via NUT's
  `dummy-ups` driver — but **not activated**. The UPS USB stays on drone-03
  feeding the k8s `nut` until the wipe window (Phase 2), then moves to
  drone-04 and the k8s deployment is deleted there. Moving the cable in this
  stage would blind the running cluster's UPS monitoring.
- **Dump-path rehearsal**: a throwaway-dataset `zfs send | zfs recv` from a
  k8s node into `rust/pre-pve/dryrun`, verified by mounting the result
  read-only; both sides destroyed afterward. Proves the Phase 1 dump works
  before it matters.
- **Secrets**: Ansible Vault; `ANSIBLE_VAULT_PASSWORD` is the only GitHub
  Actions secret.

Explicitly out of scope (later phases): deleting or modifying any Kubernetes
object, quiescing workloads, node wipes, PVE installation, guest creation,
NFS changes affecting `/media`, removing the in-cluster `nut` app, and ACL
changes beyond the additive `tag:gha` grant needed by CI.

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

- `kevindurb/homelab` gains content (`ansible.cfg`, `inventory/`, `roles/`,
  workflows, lint config, vault scaffolding).
- GitHub repo gains one secret (`ANSIBLE_VAULT_PASSWORD`) and three workflows.
- drone-04 gains two datasets and two services; `/media` and the running
  cluster are untouched. The k8s `nut` app keeps running until the cleanup
  phase retires it (duplicate readings are harmless).
- Tailnet ACL change (additive `tag:gha` grant) ships as its own PR against
  `tailscale/policy.hujson`; until it merges, CI apply is gated off.
