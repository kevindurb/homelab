## 1. Companion image change (kevindurb/bootc: `guest-rootless`)

- [x] 1.1 `core` user uid/gid 1000 baked into image (fail-fast if 1000 taken)
- [x] 1.2 subuid/subgid `core:100000:65536`; linger marker baked; verified at boot (`loginctl list-users`)
- [x] 1.3 Rootless toolchain in image: `shadow-utils`, `passt`, `fuse-overlayfs`, `netavark`, `aardvark-dns`
- [x] 1.4 New `guest` image published (`sha-ed4d279`, signed) — homelab CI green on it

## 2. `podman_quadlet` role rework

- [x] 2.1 Quadlets render to `~core/.config/containers/systemd/` (rendered as root, chowned to core)
- [x] 2.2 Env files: `/etc/containers/env/<unit>.env`, owner core, mode 0600
- [x] 2.3 `[Install] WantedBy=default.target`; linger ensured per host
- [x] 2.4 Networks stay per-guest (`homelab`), created by core; `:z` kept on local binds, NFS untouched
- [x] 2.5 `XDG_RUNTIME_DIR=/run/user/1000` via `runuser -u core -- env ...` everywhere (no sudo dependency)
- [x] 2.6 User-scope systemctl for reload/is-active/start; system `daemon-reload` untouched except legacy removal path (dropped — greenfield repo)
- [x] 2.7 User-manager reload after quadlet render; restart handlers run as core

## 3. Guest roles conversion

- [x] 3.1 All quadlet-consuming roles converted centrally in `podman_quadlet` (no per-role unit path changes needed)
- [x] 3.2 `/srv` ownership: converge hands root-owned files under `/srv` to uid 1000 (only files still root-owned → idempotent; subuid-owned files untouched); ansible-rendered configs become core-owned (still readable)
- [x] 3.3 smtp-relay publishes `2525:25`; `svc-core.yml` advertises tailscale TCP 25 → `127.0.0.1:2525`; `target_port` support added to `common` role; stub fixture updated
- [x] 3.4 jellyfin: `core` joins `render`+`video`; drone-04: `core` joins `cdrom`+`disk`
- [x] 3.5 drone-04: no systemd timers exist in-role; `handbrake-transcode` re-execs as `core` when invoked as root; makemkv runs as a user quadlet via common role path
- [ ] 3.6 omada: rootless host networking unverified (needs live guest) — verify in staging
- [x] 3.7 `core` membership/linger/`/srv` ownership handled in `podman_quadlet` (no per-guest user state in `common` needed)

## 4. Test fixtures and CI

- [x] 4.1 Fixtures converge unchanged (roles target core via `runuser`; molecule runs as root, which can `runuser`)
- [x] 4.2 `tests/verify/common.yml` rewritten: linger check, user-instance generator path (`/run/user/1000/.../default.target.wants`), user `systemctl cat`, assertion that system manager does NOT know the quadlet units; unit paths in verify files updated to `/home/core/.config/containers/systemd/`
- [x] 4.3 Idempotence gate passes — CI molecule legs green (two converge-related flakes fixed: early file ordering + altfiles group merge)
- [x] 4.4 Nested rootless userns works on GitHub-hosted runners — all 8 molecule legs boot the image and converge green (also reproduced locally on arm64)
- [x] 4.5 No hardcoded system `systemctl` checks remain (grep-verified); no Makefile entrypoints exist

## 5. Verification on real-ish systems

- [ ] 5.1 Staging (stage-2) converge from cold boot: units start, ports reachable, reboot test passes
- [ ] 5.2 Immich smoke: postgres/ml/server healthy; test upload
- [ ] 5.3 NFS read from media + immich guests; write from immich to `/media/immich`
- [ ] 5.4 drone-04: makemkv sees optical drives as core; handbrake helper works as core
- [ ] 5.5 Rollback drill: revert change, converge, confirm system quadlets return (nothing to clean — no hosts have ever run the old role)

## 6. Docs and sequencing

- [x] 6.1 `MIGRATION.md`: rootless core-user note added to target architecture
- [x] 6.2 Cross-linked `guest-rootless` (bootc); merge order respected: image published first, homelab CI green against it
- [x] 6.3 Risk register lives in `design.md` (SELinux `:z`, nested CI userns, FCOS packages, omada)
