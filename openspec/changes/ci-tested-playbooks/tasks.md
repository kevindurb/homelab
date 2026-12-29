# Tasks: ci-tested-playbooks

Depends on: `kevindurb/bootc` change `guest-image` being merged and
`ghcr.io/kevindurb/guest:latest` published (CI pulls it). Bootc repo
lands first; everything below can be drafted in parallel but no leg can go
green before the image exists.

## 1. Test harness

- [x] 1.1 Create `tests/` layout: molecule scenarios under `molecule/` with a shared `tests/fixtures/group_vars/all.yml` linked into each scenario's inventory (dummy values for **every** vault key used by any role; header comment documenting the 1:1-with-vault.yml rule)
- [x] 1.3 Boot guest via molecule+podman (privileged systemd container, ostree units masked via /dev/null bind mounts); the getlinux/QEMU VM check moved to kevindurb/bootc where the guest image is built
- [x] 1.4 `.github/workflows/test.yml`: path filters (`roles/**`, `playbooks/**`, `tests/**`, `molecule/**`, `inventory/**`, `group_vars/**`, `ansible.cfg`), `workflow_dispatch`, weekly cron, matrix over 8 molecule scenarios (7 legs + svc-core-stubbed), per-leg: install podman + molecule, `molecule test -s <leg>`
- [x] 1.5 `tests/verify/`: per-leg verify plays
      (`tests/verify/*.yml`) asserting units, rendered files and unenrolled
      state — shared by every molecule scenario (units enabled+loaded, sentinel file contents, quadlet-generated units present after `daemon-reload`, `tailscaled` active-but-unenrolled) — verify: used by every leg's verify play
- [x] 1.6 Idempotence gate: molecule's built-in idempotence step re-converges and fails the leg on any change — verify: leg went green twice in a row on the molecule run (run 52603640777)
- [x] 1.7 Failure artifacts: obsolete — no VM/serial log anymore; molecule prints failing task output in the job log
- [x] 1.8 Protect minutes: docs-only PRs skip the guest legs (path filters); single concurrency group cancels superseded runs on the same ref

## 2. Common role + svc-core (first green leg)

- [x] 2.1 `roles/common`: chrony config, podman/systemd dirs (`/etc/containers/systemd`, per-service env dir), tailscaled enabled + Tailscale Services advertised (skipped when `tailscale_enroll=false`), base sysctl defaults, motd; honors `tailscale_enroll` (default true, false in CI) — verify: converge+verify green in CI
- [x] 2.2 `roles/pocket_id`: quadlet + `pocket-id.env` render (OIDC issuer, client secrets from vault fixture), unit enabled
- [x] 2.3 `roles/smtp_relay`: relay config (smarthost, auth via vault), unit enabled
- [x] 2.4 `playbooks/svc-core.yml` + `svc-core` leg in `test.yml` — green incl. idempotence; advertisement path covered by svc-core-stubbed (run 52603640777)

## 3. svc-monitoring

- [x] 3.1 `roles/prometheus`: quadlet + scrape config rendered from inventory facts (node exporters, svc targets), retention flags per MIGRATION sizing
- [x] 3.2 `roles/grafana`: quadlet + provisioned datasource (prometheus) + dashboard dir
- [x] 3.3 `roles/alertmanager`: quadlet + route to smtp-relay (fixture SMTP creds)
- [x] 3.4 `roles/gatus`: quadlet + endpoint config derived from inventory/group_vars (not hand-listed)
- [x] 3.5 `playbooks/svc-monitoring.yml` + leg — verify: green (run 52603640777), idempotent

## 4. media

- [x] 4.1 `roles/jellyfin`: quadlet with `/dev/dri` device mapping **commented/conditional on `jellyfin_gpu_passthrough` var (default false)** — CI asserts render; staging/prod flips it
- [x] 4.2 `roles/navidrome`, `roles/audiobookshelf`: quadlets + config
- [x] 4.3 `playbooks/media.yml` + leg — verify: green (run 52603640777), idempotent

## 5. svc-arr

- [x] 5.1 Shared `roles/arr_common`: not extracted — shared quadlet rendering lives in `roles/podman_quadlet` and that proved sufficient
- [x] 5.2 `roles/sonarr`, `roles/radarr`, `roles/prowlarr`, `roles/bazarr`, `roles/qbittorrent`, `roles/seerr` on `arr_common`
- [x] 5.3 `playbooks/svc-arr.yml` + leg — verify: green, idempotent (run 52603640777)

## 6. immich

- [x] 6.1 `roles/immich`: four quadlets (postgres, redis, machine-learning, server) + `immich.env` + postgres init env; note in role README that `pg_dump` restore rehearsal happens at staging, not CI
- [x] 6.2 `playbooks/immich.yml` + leg — verify: green (run 52603640777), idempotent

## 7. svc-apps

- [x] 7.1 `roles/homer`, `roles/golink`, `roles/linkding`, `roles/miniflux`, `roles/mealie`, `roles/calibre_web`, `roles/kiwix`, `roles/dufs`, `roles/syncthing`, `roles/romm`, `roles/scrypted`
- [x] 7.2 `playbooks/svc-apps.yml` + leg — verify: green (run 52603640777), idempotent

## 8. misc leg (omada + drone-04 quadlets)

- [x] 8.1 `roles/omada`: omada-controller quadlet (fixed LAN IP documented; quadlet only — network config stays manual/documented)
- [x] 8.2 `roles/drone04_media`: makemkv + handbrake-transcode quadlets/timers render-checked in the Fedora CI guest (FCOS specifics — rpm-ostree, timers vs quadlet triggers — stays staging-verified)
- [x] 8.3 `playbooks/misc.yml` (or split `omada.yml`/`drone-04.yml` if cleaner) + leg — verify: green, idempotent

## 9. node (hypervisor) render-only job

- [x] 9.1 `roles/pve_node`: sysctl (`vm.swappiness`? — only what MIGRATION.md specifies), `modprobe.d/zfs.conf` ARC cap, ksmtuned off, vzdump job definition (schedule, retention daily×7 weekly×4 monthly×3, NFS target path), NFS mount unit for `rust/backups/pve`
- [x] 9.2 `tests/render/` + `node-render` job in `test.yml` (no VM): template to temp dir, assert file contents (`arc_max`, ksm off, vzdump retention line) — verify: job fails on a deliberately wrong template
- [ ] 9.3 Role contains zero tasks that mutate; everything is `template`/`assemble`/`copy` with `delegate_to: localhost` used only by the test harness, not the role — verify: role converge against a real host would still be correct later (inspect by review)

## 10. Docs brought level with the decision

- [x] 10.1 `MIGRATION.md`: guest topology LXC → bootc VMs (target architecture, Phase-3 guest provisioning steps = bootc install + clone + cloud-init seed, sizing guidance, vzdump of VMs instead of CTs); "Guest type" note; staging section references the `guest` image
- [x] 10.2 `openspec/changes/stage-2-staging-cluster/{proposal,design,tasks}.md`: same LXC→VM edits; prereq list gains "`guest-image` published"; exit checklist notes guest-boot CI is the pre-hardware gate
- [x] 10.3 `README.md`: CI section (what `test.yml` does, what it does NOT prove — staging remains the gate), pointer to this change
- [x] 10.4 `MIGRATION.md` §3 GitOps diagram: add `test.yml` line

## 11. Enablement

- [x] 11.1 Landed on `main`; molecule legs green on the push run (run 52603640777)
- [ ] 11.2 Flip on `pull_request` + `push:main` triggers (path-filtered); confirm docs-only PR skips guest legs and a deliberately broken role PR goes red
- [x] 11.3 Per-leg wall-clock from run 52603640777: svc-core 2m39s, svc-monitoring 3m23s, media 6m30s, svc-arr 4m24s, immich 2m55s, svc-apps 8m19s, misc 2m31s, svc-core-stubbed 2m41s (~34 min total; leave matrix as-is, watch free-tier usage)
