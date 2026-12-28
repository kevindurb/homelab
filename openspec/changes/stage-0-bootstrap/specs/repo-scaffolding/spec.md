# repo-scaffolding Specification

## Purpose

Stage 0 creates everything in this repository required to manage the homelab
hosts later — and nothing else. It contacts no machine: no SSH, no API calls
against hosts, no changes on drone-04 or anywhere on the LAN. The first stage
that touches a live machine is `stage-1-drone04`.

## ADDED Requirements

### Requirement: Ansible skeleton lints clean
The repo SHALL contain a working `ansible-playbook` project layout:
`ansible.cfg`, `inventory/` (with the planned hosts.yaml, marked as not yet
applicable), `playbooks/site.yml`, and at least the `common` role skeleton.
`ansible-playbook --syntax-check playbooks/site.yml` and `ansible-lint` SHALL
pass on the default branch.

#### Scenario: syntax check on an empty-but-valid playbook
- **WHEN** CI runs the lint job on a clean checkout
- **THEN** syntax-check and lint exit 0

### Requirement: CI runs lint only, never touches a host
Pull-request CI SHALL run YAML lint and Ansible lint/syntax-check only. No
workflow in this stage SHALL establish network connections to any host on the
LAN, the tailnet, or drone-04; no `--check`, no apply, no drift job.

#### Scenario: PR opened
- **WHEN** any PR is opened or updated
- **THEN** the only jobs that run are the lint/syntax checks and they succeed
  without network access to the homelab

### Requirement: Vault scaffolded, no plaintext secrets
`ansible-vault` SHALL be wired up with a committed encrypted placeholder and
the `ANSIBLE_VAULT_PASSWORD` GitHub Actions secret created; CI SHALL fail if
an encrypted file in the repo cannot be decrypted by that secret. No other
secret material is stored anywhere.

#### Scenario: vault secret missing or wrong
- **WHEN** CI runs with `ANSIBLE_VAULT_PASSWORD` unset or incorrect
- **THEN** the lint job fails before any other job runs

### Requirement: Docs state the boundary
`MIGRATION.md` SHALL document the stage order (Stage 0 → Stage 1 → Phases)
and explicitly state that Stage 0 contacts no machine.

#### Scenario: reader asks "what does Stage 0 touch?"
- **WHEN** someone reads the migration doc
- **THEN** they can determine in one glance that Stage 0 is repo-only
