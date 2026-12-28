## 1. Repo skeleton

- [ ] 1.1 `ansible.cfg` (inventory path, host_key_checking decision documented, roles path)
- [ ] 1.2 `inventory/hosts.yaml` — drone-01..04 with static IPs and `stage:` comments marking when each becomes live; `ansible_user` documented (not assumed)
- [ ] 1.3 `playbooks/site.yml` (empty import of nothing yet, or a no-op `common` role)
- [ ] 1.4 `roles/common/` skeleton with `tasks/main.yml` (packages placeholder, no hosts touched)

## 2. Lint and CI

- [ ] 2.1 `.ansible-lint`, `.yamllint` configs
- [ ] 2.2 `ansible-lint` + `ansible-playbook --syntax-check site.yml` pass locally
- [ ] 2.3 `.github/workflows/lint.yml`: PR + push trigger; jobs: yamllint → ansible-lint → syntax-check; no host connectivity
- [ ] 2.4 Confirm the workflow passes on the PR that adds it (self-referential sanity check)

## 3. Vault

- [ ] 3.1 `ansible-vault` a placeholder `group_vars/all/vault.yml` with one dummy key; verify `ansible-vault view` works
- [ ] 3.2 Create repo secret `ANSIBLE_VAULT_PASSWORD` (manual, one-time)
- [ ] 3.3 CI decrypt check: lint job decrypts the placeholder and fails if it can't (proves the secret wiring)
- [ ] 3.4 `.gitignore` already excludes `.vault_pass`; double-check nothing plaintext-ish is tracked (`git grep` for obvious secret patterns)

## 4. Docs

- [ ] 4.1 `MIGRATION.md`: stage model (Stage 0 → Stage 1 → Phases 1–4) with the "Stage 0 contacts no host" rule up top
- [ ] 4.2 README: layout, stage status, link to MIGRATION.md
- [ ] 4.3 `openspec validate stage-0-bootstrap` clean
