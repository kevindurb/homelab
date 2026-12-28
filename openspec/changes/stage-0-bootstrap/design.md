## Context

The homelab runs an ageing k3s cluster that will be replaced by Proxmox.
Before any node is rebuilt or any NFS export is added, we want the entire
codebase rehearsed except for the live parts — because every bug found here
is one found without a frozen cluster. Stage 0 is deliberately hermetic: it
runs on GitHub's runners and this repo alone.

The instinct to "just try it on drone-04, it's just the NAS" is how clusters
get surprised. Stage 0 has no such escape hatch.

## Goals / Non-Goals

**Goals**
- Repo that `ansible-lint`s and syntax-checks clean, with the real directory
  layout the later stages will use.
- One CI workflow, lint-only, fast, and required-readable for every PR.
- Vault in place so later secrets have a home before they're needed.
- Docs that make the stage boundaries obvious to a future reader (including
  future me at 2 a.m.).

**Non-Goals**
- Contacting any host by any means. `--syntax-check` parses; it does not connect.
- Any apply/drift workflow (Stage 1).
- Any content that will be applied against drone-04 (also Stage 1 — it needs
  review with the machine in the loop).

## Decisions

1. **Lint-only CI in Stage 0.** `--check --diff` looks harmless but opens
   connections; it belongs to Stage 1, gated behind the ACL work and human
   review of what it will do.
2. **Inventory lists drone-01..04 but nothing is applied**, so Stage 1/2
   doesn't reshuffle files; hosts carry `stage: stage-1|phase-2`-style group
   membership notes in comments until their stage starts.
3. **Vault now, secrets later.** Wiring `ANSIBLE_VAULT_PASSWORD` and a
   placeholder vault file now prevents the failure mode where a real secret
   gets committed in a hurry later.
4. **Docs over automation for the stage contract.** The boundary ("Stage 0
   never touches a host") is written into MIGRATION.md and this change; CI
   cannot enforce intent, only syntax.
5. **No pinning gymnastics yet.** ansible-lint and yamllint run from pip
   without hash pinning in Stage 0; supply-chain pinning of CI actions is a
   repo-wide concern, handled when the rest of CI exists.

## Risks / Trade-offs

- [Lint-green is not apply-green] → Accepted; syntax-check is a weak gate and
  is honestly labeled as such. First real contact is Stage 1, reviewed, with
  `--check` output.
- [Stage 1 work queues up against an unverified inventory] → Stage 1 PRs must
  re-verify every host fact against reality before first apply (facts drift;
  Stage 0 makes no claims about the live boxes).
- [Branch protection absent (free private repo)] → Red CI is unenforced; the
  merge discipline is manual. Documented in MIGRATION.md.

## Migration Plan

This change is a prerequisite, not a step toward any host. Order of
operation: merge this; Stage 1 (`stage-1-drone04`) then performs the first
host contact, starting with the read-only inventory facts gather.

Rollback: revert the merge. Nothing has touched anything else.

## Open Questions

- None blocking. (Stage 1 holds: tag naming for `tag:gha`, whether drift runs
  open issues vs ntfy, and the drone-04 staging order.)
