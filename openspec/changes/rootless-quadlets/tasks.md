## 1. Companion image change (kevindurb/bootc: `guest-rootless`)

- [ ] 1.1 Ensure `guest` image creates `core` user uid 1000 / gid 1000 with home dir and linger enabled (`/var/lib/systemd/linger/core`)
- [ ] 1.2 Ensure image provides subuid/subgid ranges for `core` (e.g. via `/etc/subuid`, `/etc/subgid` or `useradd -U`)
- [ ] 1.3 Ensure image provides rootless toolchain: `shadow-utils`, `passt` (or `slirp4netns`), `netavark`, `aardvark-dns`, `fuse-overlayfs`, `podman` ≥ 5
- [ ] 1.4 Publish new `ghcr.io/kevindurb/guest:latest` (renovate/CI) and confirm the tag the CI fixtures consume

## 2. `podman_quadlet` role rework

- [ ] 2.1 Render quadlets to `~core/.config/containers/systemd/` (become_user core) instead of `/etc/containers/systemd/`
- [ ] 2.2 Render env files core-owned 0600 under `/srv/<unit>/` (or `~core/`), drop root `/etc/containers/env`
- [ ] 2.3 Change `[Install] WantedBy=` to `default.target`; ensure `loginctl enable-linger core` runs once per host
- [ ] 2.4 `[Container]` lines: default `Network=homelab` per-guest user network; keep `:z` on local binds, no `:z` on NFS binds
- [ ] 2.5 Set `XDG_RUNTIME_DIR=/run/user/1000` (and `DBUS_SESSION_BUS_ADDRESS`) in the task environment for all user-unit operations
- [ ] 2.6 Replace `ansible.builtin.systemd` (system) with user-scope handling (`become_user: core` + environment) for start/daemon_reload
- [ ] 2.7 Keep `podman_network` creation as a core-user operation (`podman network create homelab` as core)

## 3. Guest roles conversion

- [ ] 3.1 Convert every role calling `podman_quadlet` (svc-core, svc-apps, svc-monitoring, media/jellyfin, immich, svc-arr, drone04_media, omada) to run quadlet tasks as `core`
- [ ] 3.2 `chown -R 1000:1000` all `/srv` state dirs (loop over role-created paths); keep ansible-rendered configs root-owned, 0640 root:root (read-only mounts)
- [ ] 3.3 smtp-relay: publish `2525:25`; update `playbooks/svc-core.yml` tailscale target to `127.0.0.1:2525`; update `inventory/group_vars/all/vars.yml`/fixtures accordingly
- [ ] 3.4 jellyfin: add `core` to `render` (+`video` if present) via common role; makemkv on drone-04: add `core` to optical group(s) (`cdrom`/`optical` as appropriate after `rpm -q`/`getent group` check)
- [ ] 3.5 drone-04: convert makemkv quadlet + handbrake/makemkv systemd timers to user units under core (linger covers boot start)
- [ ] 3.6 omada: verify rootless host-networking works (or document exception); ports 8043/8843 etc. unprivileged so no sysctl needed
- [ ] 3.7 Update `roles/common` to create/verify `core` membership, linger, and `/srv` ownership baseline

## 4. Test fixtures and CI

- [ ] 4.1 Update molecule/test fixtures to converge as-root-but-target-core (or add a core user in fixtures with linger)
- [ ] 4.2 Update `tests/verify/*.yml`: assert `systemctl --user` (as core) shows units loaded/enabled; assert no root `podman-*.service` units exist
- [ ] 4.3 Idempotence gate: second converge reports `changed=0` with user units
- [ ] 4.4 CI workflow: confirm guest container permits nested unprivileged userns; if not, move quadlet-verify into a VM-based job or document the limitation
- [ ] 4.5 Makefile/test entrypoints updated if unit checks are hardcoded to system systemctl

## 5. Verification on real-ish systems

- [ ] 5.1 Staging (stage-2) converge of one guest from cold boot: all units start, ports reachable, reboot test passes
- [ ] 5.2 Immich smoke: postgres/ml/server healthy; media paths readable; upload a test asset
- [ ] 5.3 nfs media read from media + immich guests; write from immich to `/media/immich`
- [ ] 5.4 drone-04: makemkv sees optical drives as core; handbrake timer fires
- [ ] 5.5 Rollback drill: revert role, converge, confirm system quadlets return and `/srv` perms are harmless

## 6. Docs and sequencing

- [ ] 6.1 Update `MIGRATION.md`: rootless model in architecture section; sequencing note (this lands before stage-2 guests are provisioned)
- [ ] 6.2 Cross-link the `guest-rootless` bootc change; require it merged + image published before stage-2 provisioning begins
- [ ] 6.3 Note residual risk register (SELinux denials to watch, CI nested-userns status) in the change or stage-2 notes
