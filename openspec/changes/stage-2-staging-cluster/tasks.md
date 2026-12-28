# Tasks: stage-2-staging-cluster

## 1. Prereqs (blocked by / parallel to Stage 1)

- [ ] 1.1 stage-1-drone04 merged, including NFS export of `rust/backups/pve` to `192.168.42.21-23,192.168.42.31-33`; `showmount -e` from a staging node succeeds
- [ ] 1.2 Confirm Secure Boot off + boot order on the three Haswells; confirm no data to preserve on any staging disk (export anything worth keeping *before* wiping)

## 2. PVE install & cluster

- [ ] 2.1 Install PVE on stage-pve-01/02/03 (whole-disk ZFS on NVMe; SATA SSDs unused for the pool)
- [ ] 2.2 Static IPs 192.168.42.31-33; hostnames `stage-pve-01..03`
- [ ] 2.3 `pvecm` create + add; 3-node quorum; no shared storage, no HA
- [ ] 2.4 ARC cap (`/etc/modprobe.d/zfs.conf`) + KSM disabled on all three
- [ ] 2.5 Tailscale on all three nodes (`staging-pve-01..03`), tag matching prod node semantics

## 3. Repo parameterization

- [ ] 3.1 `inventory/staging/` + `inventory/production/`; prod inventory carries `pve-01/02/03` @ .21-23
- [ ] 3.2 host identity (name, IP, `staging-` prefix) from inventory/group_vars only — zero per-environment `when:` in roles
- [ ] 3.3 `--check` against staging inventory clean in CI-equivalent local run (lint + syntax-check + check mode)
- [ ] 3.4 Staging apply path documented in README/MIGRATION (manual, workstation, `-i inventory/staging`); CI unchanged (prod only)

## 4. Guest builds (Phase 3 order, synthetic data only)

- [ ] 4.1 `staging-svc-core` (pocket-id, smtp-relay) — OIDC issues a session for a test user
- [ ] 4.2 `staging-svc-monitoring` (prometheus, grafana, alertmanager, gatus) — targets scraped; alertmanager routes to a test address
- [ ] 4.3 `staging-haos` (HAOS VM, dongle passthrough skipped — no dongle) — VM boots, onboarding reachable
- [ ] 4.4 `staging-media` (jellyfin w/o `/dev/dri`, navidrome, audiobookshelf) — VAAPI untestable; record as known-untested
- [ ] 4.5 `staging-svc-arr` (sonarr, radarr, prowlarr, bazarr, qbittorrent, seerr) — behind pocket-id
- [ ] 4.6 `staging-immich` (postgres + redis + machine-learning, empty library) — pg_dump/restore procedure executed against a fixture DB
- [ ] 4.7 `staging-svc-apps` (full suite) — each app responds behind pocket-id
- [ ] 4.8 `staging-omada` (fixed LAN IP reservation) — controller reachable
- [ ] 4.9 Per-guest: vzdump succeeds; metrics in grafana; logs clean

## 5. Backup loop rehearsal

- [ ] 5.1 Nightly vzdump job → `rust/backups/pve` on staging; retention daily×7 weekly×4 monthly×3
- [ ] 5.2 One manual vzdump + restore of a scratch guest into staging; document timings
- [ ] 5.3 Backup-failure alert path exercised once (forced bad job or documented dry-run)

## 6. Exit criteria

- [ ] 6.1 Phase 3 validation checklist executed green on staging; results recorded in this change
- [ ] 6.2 Known-untested list documented (Vega 11 transcode, Zigbee dongle, HAOS USB passthrough, 1 GbE throughput)
- [ ] 6.3 Cutover (Phase 1→4) proposal opened, referencing the green staging run
- [ ] 6.4 Staging disposition recorded (left running as long as needed; retirement decision deferred)
