# Tasks: stage-2-staging-cluster

## 1. Prereqs (blocked by / parallel to Stage 1)

- [ ] 1.1 Merge `kevindurb/bootc` change `guest-image`; confirm `ghcr.io/kevindurb/guest:latest` is published — every staging guest clones from it
- [ ] 1.2 stage-1-drone04 merged, including NFS export of `rust/backups/pve` to `192.168.42.21-23,192.168.42.31-33`; `showmount -e` from a staging node succeeds
- [ ] 1.3 Confirm Secure Boot off + boot order (including NVMe boot on this BIOS generation) on the three Haswells; confirm no data to preserve on any staging disk (export anything worth keeping *before* wiping)
- [ ] 1.4 Stage the installer: publish `ghcr.io/kevindurb/proxmox-ve` from bootc `main` at/after `c33f5a5` (includes `proxmox-ve-cloud-init`; record the digest). Build the bootc-generic ISO via `just build-image` with **no user blueprint** (do NOT reuse `config.toml`'s `autumn` account — identity comes from the seeds, not the image; drop or parameterize the shared blueprint). Build one NoCloud CIDATA seed per node (`stage-pve-01..03`): `meta-data` (`instance-id`, `local-hostname`), `user-data` (root `ssh_authorized_keys`, `write_files` `/etc/hosts` line `192.168.42.3x stage-pve-0N` with `append: true`), `network-config` (`bridges.vmbr0` on the node's NIC, static `192.168.42.3x/24`, `gateway4`; member NIC declared under `ethernets` with `dhcp4: false` — the ENI renderer requires it). Boot-test the ISO + one seed in QEMU (install + first boot, SSH works, `getent hosts $(hostname)` resolves, `pveversion`) before touching hardware. NB: seed must be attached at first power-on — a seedless first boot brings up no networking
- [ ] 1.5 Publish flow keeps the seed artifacts local (never committed); record only digests/versions in the change

## 2. PVE install & cluster

- [ ] 2.1 Install PVE on stage-pve-01/02/03 from the bootc ISO with the node's NoCloud seed attached (USB, labeled CIDATA) from first power-on: composefs root on the NVMe (capped ~150 GiB), remainder of the NVMe as the `local-zfs` zpool; Secure Boot stays off (root is NOT ZFS; ZFS is guest storage only)
- [ ] 2.2 Nodes boot with their seeded identity (hostname `stage-pve-0N`, static `vmbr0` at 192.168.42.31-33, `/etc/hosts` node line): verify `getent hosts $(hostname)` resolves to the seeded address, `ip link` shows `vmbr0` up on the right NIC, and no hand edits were needed; if identity is wrong, fix the seed and re-image rather than editing the node
- [ ] 2.3 `pvecm` create + add; 3-node quorum; no shared storage, no HA
- [ ] 2.4 ARC cap (`/etc/modprobe.d/zfs.conf`, applies to the `local-zfs` pool) + KSM disabled on all three
- [ ] 2.5 Tailscale on all three nodes (ships in the image, `tailscaled` enabled, not enrolled): `tailscale up` with `staging-pve-01..03` hostnames; tag matching prod node semantics
- [ ] 2.6 Upgrade/rollback smoke test on one node: rebuild the image with a trivial change, `bootc upgrade`, confirm the node boots, rejoins quorum, and guests start; then `bootc rollback` and confirm the previous deployment boots

## 3. Repo parameterization

- [ ] 3.1 `inventory/staging/` + `inventory/production/`; prod inventory carries `pve-01/02/03` @ .21-23
- [ ] 3.2 host identity (name, IP, `staging-` prefix) from inventory/group_vars only — zero per-environment `when:` in roles
- [ ] 3.3 `--check` against staging inventory clean in CI-equivalent local run (lint + syntax-check + check mode)
- [ ] 3.4 Staging apply path documented in README/MIGRATION (manual, workstation, `-i inventory/staging`); CI unchanged (prod only)

## 4. Guest builds (Phase 3 order, synthetic data only)

- [ ] 4.1 `staging-svc-core` (pocket-id, smtp-relay) — OIDC issues a session for a test user. Guests are cloned from the `guest` bootc image with cloud-init seeds; the homelab repo's CI (`test.yml`) has already converged the playbooks (see `ci-tested-playbooks` change) — staging validates the real hardware path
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
