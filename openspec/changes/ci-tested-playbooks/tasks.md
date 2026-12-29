# Tasks: ci-tested-playbooks

Depends on: `kevindurb/bootc` change `guest-image` being merged and
`ghcr.io/kevindurb/guest:latest` published (CI pulls it). Bootc repo
lands first; everything below can be drafted in parallel but no leg can go
green before the image exists.

## 1. Test harness

- [x] 1.1 Create `tests/` layout: `tests/inventory.yml` (single `ci ansible_host=127.0.0.1 ansible_port=2222 ansible_user=ci`), `tests/fixtures/vars.yml` (dummy values for **every** vault key used by any role; header comment documenting the 1:1-with-vault.yml rule), `tests/fixtures/vault-check-note` if a machine-checkable list is feasible
- [x] 1.2 `tests/bin/mkseed.sh`: generate throwaway SSH keypair + `cloud-localds` NoCloud seed (user `ci`, NOPASSWD sudo, hostname `ci-<leg>-<run_id>`, SSH key) — verify: resulting ISO contains `user-data`/`meta-data` with the key
- [ ] 1.3 `tests/bin/boot-guest.sh`: pull `ghcr.io/kevindurb/guest:latest`, partition raw disk (1 GiB vfat ESP + ext4-verity root, per the pve-boottest recipe), `bootc install to-filesystem`, boot under QEMU (`-accel kvm` with `tcg` fallback, `qemu64`, virtio disks, port 2222→22, serial → file), poll SSH until login or timeout (~5 min); on failure, dump serial log — verify: locally (where KVM exists) the script reaches a shell unattended
- [ ] 1.4 `.github/workflows/test.yml`: path filters (`roles/**`, `playbooks/**`, `tests/**`, `inventory/**`, `group_vars/**`, `ansible.cfg`), `workflow_dispatch`, weekly cron, matrix legs (stub list 6–8 legs), per-leg: install deps (`qemu-system-x86 ovmf cloud-image-utils podman xorriso openssh-client`), boot, `ansible-playbook -i tests/inventory.yml playbooks/<leg>.yml -e @tests/fixtures/vars.yml`
- [ ] 1.5 `tests/verify/`: shared assert role/tasks (units enabled+loaded, sentinel file contents, quadlet-generated units present after `daemon-reload`, `tailscaled` active-but-unenrolled) — verify: used by every leg's verify play
- [ ] 1.6 Idempotence gate: second converge; job fails if any host reports `changed>0` in the PLAY RECAP; parse and print the recap on failure — verify: deliberately non-idempotent task turns a leg red
- [ ] 1.7 Failure artifacts: on leg failure, upload QEMU serial log as a workflow artifact — verify: a forced failure produces the artifact
- [ ] 1.8 Protect minutes: docs-only PRs skip all VM legs (proven by triggering on a markdown-only PR); single concurrency group cancels superseded runs on the same ref

## 2. Common role + svc-core (first green leg)

- [x] 2.1 `roles/common`: chrony config, podman/systemd dirs (`/etc/containers/systemd`, per-service env dir), tailscaled enabled + Tailscale Services advertised (skipped when `tailscale_enroll=false`), base sysctl defaults, motd; honors `tailscale_enroll` (default true, false in CI) — verify: converge+verify green in CI
- [x] 2.2 `roles/pocket_id`: quadlet + `pocket-id.env` render (OIDC issuer, client secrets from vault fixture), unit enabled
- [x] 2.3 `roles/smtp_relay`: relay config (smarthost, auth via vault), unit enabled
- [ ] 2.4 `playbooks/svc-core.yml` + `svc-core` leg in `test.yml` — verify: leg green end-to-end including idempotence re-run

## 3. svc-monitoring

- [x] 3.1 `roles/prometheus`: quadlet + scrape config rendered from inventory facts (node exporters, svc targets), retention flags per MIGRATION sizing
- [x] 3.2 `roles/grafana`: quadlet + provisioned datasource (prometheus) + dashboard dir
- [x] 3.3 `roles/alertmanager`: quadlet + route to smtp-relay (fixture SMTP creds)
- [x] 3.4 `roles/gatus`: quadlet + endpoint config derived from inventory/group_vars (not hand-listed)
- [ ] 3.5 `playbooks/svc-monitoring.yml` + leg — verify: green, idempotent

## 4. media

- [x] 4.1 `roles/jellyfin`: quadlet with `/dev/dri` device mapping **commented/conditional on `jellyfin_gpu_passthrough` var (default false)** — CI asserts render; staging/prod flips it
- [x] 4.2 `roles/navidrome`, `roles/audiobookshelf`: quadlets + config
- [ ] 4.3 `playbooks/media.yml` + leg — verify: green, idempotent

## 5. svc-arr

- [ ] 5.1 Shared `roles/arr_common`: quadlet template + shared env pattern (PUID/PGID, timezone, `*_url_base` behind reverse proxy)
- [x] 5.2 `roles/sonarr`, `roles/radarr`, `roles/prowlarr`, `roles/bazarr`, `roles/qbittorrent`, `roles/seerr` on `arr_common`
- [ ] 5.3 `playbooks/svc-arr.yml` + leg — verify: green, idempotent; quadlet units confirmed generated in guest

## 6. immich

- [x] 6.1 `roles/immich`: four quadlets (postgres, redis, machine-learning, server) + `immich.env` + postgres init env; note in role README that `pg_dump` restore rehearsal happens at staging, not CI
- [ ] 6.2 `playbooks/immich.yml` + leg — verify: green, idempotent

## 7. svc-apps

- [x] 7.1 `roles/homer`, `roles/golink`, `roles/linkding`, `roles/miniflux`, `roles/mealie`, `roles/calibre_web`, `roles/kiwix`, `roles/dufs`, `roles/syncthing`, `roles/romm`, `roles/scrypted`
- [ ] 7.2 `playbooks/svc-apps.yml` + leg — verify: green, idempotent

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

- [ ] 11.1 Merge with `test.yml` in `workflow_dispatch`-only mode; confirm legs green manually on main
- [ ] 11.2 Flip on `pull_request` + `push:main` triggers (path-filtered); confirm docs-only PR skips VM legs and a deliberately broken role PR goes red
- [ ] 11.3 Record per-leg wall-clock times in the PR; collapse matrix if free-tier minutes look tight (fewer, fatter legs)
