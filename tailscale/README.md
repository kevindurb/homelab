# Tailnet policy

`policy.hujson` is the **source of truth** for the tailnet policy (ACLs, tag
owners, grants, autoApprover). It is applied to the tailnet by CI (see
`.github/workflows/policy.yml`), using the official
`tailscale/gitops-acl-action`. Once this file lands, **edit it here and merge —
never in the admin console**, or the next apply reverts your console changes.

## One-time import (do this before the first CI run)

The policy cannot be fetched by this repo; it must come from the admin
console:

1. Open https://login.tailscale.com/admin/acls
2. Click **Download policy file** (or copy the full HuJSON text).
3. Save it here as `tailscale/policy.hujson`. It must include the edits made
   directly in the console on 2026-12-28 (removal of `tag:games`, `tag:funnel`,
   `group:game-players`, and their grant/autoApprover/test references).
4. Commit and push. The policy workflow will `test` on the PR and `apply` on
   merge — for the first apply, confirm the diff is empty apart from history.

## One-time CI setup (GitHub repo settings)

1. In the Tailscale admin console → **Settings → Trust credentials → Federated
   identities**, create a federated identity for GitHub Actions:
   - issuer: `https://token.actions.githubusercontent.com`
   - subject: `repo:kevindurb/homelab:*` (or pin the branch: `repo:kevindurb/homelab:ref:refs/heads/main`)
   - scope: **`policy_file`** (read) — applied via the same federated identity
2. In the GitHub repo settings → Secrets and variables → Actions, add:
   - `TS_OAUTH_ID` — the federated identity's client ID
   - `TS_AUDIENCE` — the audience value from the same screen
   - `TS_TAILNET` — tailnet name (top-left of the admin console, e.g.
     `tailxxxxx.ts.net`)
3. No expiry babysitting: federated identities don't expire like API keys.

## Local dry-run

`tailscale debug netmap` shows the *effective* rules on this machine, useful
for sanity-checking a policy edit before pushing. There is no fully offline
validator; CI's `test` action is the gate.
