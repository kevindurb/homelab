# ansible-ci Specification

## Purpose

Every configuration change to homelab hosts flows through git and is applied
by GitHub Actions, never by hand. PRs are checked; merges to `main` apply.

## ADDED Requirements

### Requirement: PR-time verification
Every pull request that touches `ansible/**` SHALL run `ansible-lint`,
`yamllint`, and a trailing `ansible-playbook --syntax-check`. A PR whose
playbook fails syntax check MUST NOT be mergeable (CI red).

#### Scenario: broken YAML in a PR
- **WHEN** a PR edits a playbook with a YAML syntax error
- **THEN** the lint job fails and the merge is blocked until fixed

#### Scenario: valid playbook
- **WHEN** a PR passes lint and syntax check
- **THEN** the check reports green and the PR shows the diff Ansible would apply
  (`--check --diff` output as the job log)

### Requirement: Apply on merge to main
Merges to `main` SHALL run the full playbook against the inventory. The run
MUST authenticate to the Tailscale tailnet via OIDC federation
(`tailscale/github-action`) as an ephemeral node; no SSH private key or
long-lived API key may be stored in GitHub.

#### Scenario: successful apply
- **WHEN** a PR merging a playbook change lands on `main`
- **THEN** the workflow joins the tailnet as an ephemeral tagged node,
  runs the playbook, and the job log shows `ok=` for the hosts that match
  the play

#### Scenario: apply cannot reach a host
- **WHEN** a managed host is down or off the tailnet
- **THEN** the workflow fails loudly; no alternative connection path is tried

### Requirement: Weekly drift detection
A scheduled workflow SHALL run the playbook with `--check --diff` weekly and
SHALL open (or update) a single tracking GitHub issue when any managed host
reports drift.

#### Scenario: host drifted from declared state
- **WHEN** someone hand-edits a managed file on a host
- **THEN** within one week the drift issue contains the diff

#### Scenario: no drift
- **WHEN** weekly check runs and every host matches declared state
- **THEN** no issue is opened (an existing drift issue, if resolved, is closed)

### Requirement: Secrets handling
Application and host secrets SHALL live in Ansible Vault files committed to
the repo; the vault password SHALL be the single GitHub Actions secret
(`ANSIBLE_VAULT_PASSWORD`). Plaintext secrets MUST NOT be committed; CI
fails if a vault file is modified without being decryptable by the stored
password.

#### Scenario: wrong vault password
- **WHEN** CI runs with an incorrect `ANSIBLE_VAULT_PASSWORD`
- **THEN** the job fails before any host is modified

#### Scenario: plaintext secret in a PR
- **WHEN** a PR adds a file that fails Ansible Vault format validation
- **THEN** secret-scan lint fails the PR
