## Why

The migration must not touch the running cluster — not its workloads, not its
storage nodes, not its exporters. Even the Ansible scaffolding that will
eventually manage everything should be provably incapable of reaching a host
before we trust it near one. Stage 0 is therefore strictly a repo-and-CI
build-out: everything in it can be written, reviewed, and merged without
connecting to any machine anywhere on the LAN or tailnet.

## What Changes

- **Ansible skeleton** (untested against real hosts): `ansible.cfg`,
  `inventory/` (drone-01..04 enumerated but marked away-until-stage-1/2),
  `playbooks/site.yml`, `roles/common` skeleton. Verified by
  `ansible-lint` and `--syntax-check` only — never executed against a host.
- **GitHub Actions**: one workflow, `lint.yml` — YAML lint + `ansible-lint` +
  `ansible-playbook --syntax-check` on every PR and push. **No apply, no
  `--check --diff`, no drift detection** — those arrive in `stage-1-drone04`,
  together with the ACL that lets CI reach drone-04.
- **Secrets**: Ansible Vault wired up with a placeholder encrypted file;
  `ANSIBLE_VAULT_PASSWORD` created in repo secrets; CI proves decryptability.
- **Docs**: `MIGRATION.md` updated to reflect the stage model (Stage 0 →
  Stage 1 → Phases), decision records consolidated, and the Stage-0 boundary
  stated explicitly.

Explicitly out of scope (Stage 1+ / later phases): any SSH/API session to
drone-04 or any other host, NFS exports, ZFS datasets, nut/ups work, nut
deployment on drone-04, the UPS USB move, dump rehearsal, `tag:gha` ACL,
`apply.yml` / `drift.yml`, PVE installation, guest creation, and any change
to the k8s cluster — however small.

## Capabilities

### New Capabilities
- `repo-scaffolding`: repo layout, lint-only CI, vault wiring, docs that make
  the stage boundary explicit.

### Modified Capabilities

(none)

## Impact

- `kevindurb/homelab` repo only. No hosts, no tailnet changes, no k8s.
