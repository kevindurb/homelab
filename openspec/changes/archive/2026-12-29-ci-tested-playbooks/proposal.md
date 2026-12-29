# Proposal

## Why

The migration plan calls for ~30 application guests to be built from this
repo. Today those playbooks would be written blind — lint and syntax checks
catch YAML mistakes, not wrong package names, missing units, bad paths, or
broken quadlets — and the staging hardware that would catch them
(stage-pve-01..03) does not exist yet and is scarce when it does. Waiting
for hardware to learn that a role is broken wastes the scarcest resource in
this migration. Meanwhile, deciding to run guests as bootc VMs (see
`kevindurb/bootc` change `guest-image`) means CI can boot the exact image
the guests will run and converge the real playbooks against it. This change
builds the full playbook tree for the Phase 3 services and the CI harness
that proves it works, before any hardware does.

## What Changes

- **New decision: guests are bootc VMs, not LXC.** Guests boot
  `ghcr.io/kevindurb/guest` (fedora-bootc + tailscale + cloud-init +
  podman; proposed in `kevindurb/bootc: guest-image`). This replaces the
  "LXC except HAOS" topology for service guests; HAOS remains a VM
  appliance as before. Ansible configures; it no longer installs packages
  (the image owns those). **BREAKING** relative to MIGRATION.md and the
  stage-2 change's assumptions.
- **New CI workflow** (`.github/workflows/test.yml`): runs one molecule
  scenario per guest class — a privileged systemd podman container from
  `ghcr.io/kevindurb/guest:latest` — converges the playbook subset, then
  asserts (units enabled, configs rendered) and re-converges to prove
  idempotence. Docs-only changes skip the legs. The full VM boot check
  (raw disk, bootc install, cloud-init) lives in the bootc repo, which
  owns the image.
- **Tailscale Services**: every app is advertised on the tailnet as its
  own Service (`radarr.beaver-cloud.ts.net`, not
  `svc-arr.beaver-cloud.ts.net:7878`) — same DNS shape as the k8s ingress.
  Guests enroll tagged; `tailscale serve --service=svc:<name>` advertises
  each app; service definitions, grants, and auto-approvers live in
  `tailscale/policy.hujson` (console steps documented in MIGRATION.md).
- **Full playbook tree for Phase 3 written now**: `common` baseline, plus
  one role per service from the migration plan (svc-core: pocket-id,
  smtp-relay; svc-monitoring: prometheus, grafana, alertmanager, gatus;
  media: jellyfin, navidrome, audiobookshelf; svc-arr: sonarr, radarr,
  prowlarr, bazarr, qbittorrent, seerr; immich: postgres + redis +
  machine-learning; svc-apps: homer, golink, linkding, miniflux, mealie,
  calibre(-web), kiwix, dufs, syncthing, romm, scrypted; omada; and the
  drone-04 quadlets: makemkv, handbrake-transcode). Quadlet units and
  env-file rendering are asserted in CI; containers are not started in CI.
- **Node (hypervisor) roles get render-only tests** in CI (ARC cap, KSM,
  sysctl/modprobe drops) — no PVE host exists in CI; behavior is asserted at
  staging.
- **Docs brought level**: MIGRATION.md guest topology rewritten (LXC →
  bootc VMs), `stage-2-staging-cluster` proposal/design/tasks updated to
  match, README testing section added.
- CI does **not** join the tailnet and never advertises a Service; service
  advertisement is gated behind `tailscale_enroll`, which is false in CI and
  in the fixtures. The verify leg asserts nothing is enrolled and nothing is
  served.
- Secrets for CI are fixtures (`tests/fixtures/`); the real vault is never
  needed for a green run.

## Capabilities

### New Capabilities
- `guest-vm-ci`: Converging the guest playbooks against the real guest
  image in GitHub Actions — per matrix leg, converge, assert,
  idempotence-check, and merge-gate on the result.

### Modified Capabilities

(none — `ansible-ci` lives in the unarchived `stage-1-drone04` change and
is untouched; this is a parallel layer, not a change to PR/apply/drift
semantics)

## Impact

- New: `.github/workflows/test.yml`, `molecule/` (one scenario per guest
  class), `tests/fixtures/`, `tests/verify/`, `roles/<service>/` × ~25 roles,
  `playbooks/` per-guest-class playbooks wired for the matrix.
- Modified: `MIGRATION.md` (guest topology, sizing notes, staging
  procedure becomes bootc-install + clone), `openspec/changes/stage-2-staging-cluster/*`
  (LXC → VM references), `README.md` (test docs).
- New runtime dependency: the guest image (`kevindurb/bootc` `guest-image`
  change) must land and publish first; CI tracks `:latest` by design.
- GHA minutes: eight molecule legs (path-filtered), ~3–8 min each —
  watch free-tier minutes; collapse legs if they get heavy.
- No PVE hosts, no staging nodes, and no tailnet are touched by this change.
