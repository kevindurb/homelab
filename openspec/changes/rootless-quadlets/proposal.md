## Why

Every service on every guest and on drone-04 runs as a root podman quadlet. A container breakout today is a host compromise, and every guest shares that posture even though none of them need real root — all published ports are above 1024, all NFS data is owned by uid 1000, and all state lives in per-app `/srv` directories. The migration is not yet applied anywhere (stage 1 and 2 are 0/30 tasks, no production host has been cut), so converting now means the staging rehearsal validates the final architecture and no host ever runs the rootful interim state.

## What Changes

- **BREAKING**: `podman_quadlet` renders **user quadlets** for a dedicated unprivileged `core` user (uid 1000) instead of system quadlets; units live in `~core/.config/containers/systemd/`, install into the user's systemd instance, and boot-start via `loginctl enable-linger core`.
- **BREAKING**: All app state directories under `/srv` are chowned to `core` (uid 1000 / gid 1000) to match the uid-1000 NFS ownership model; NFS mounts stay `:ro`/no-label as today.
- `podman_quadlet` targets `become_user=core` runs; ansible-rendered configs remain root-owned and mount read-only.
- smtp-relay: publish host port `2525`; the advertised Tailscale service target moves to `127.0.0.1:2525` (no unprivileged port-lease sysctl).
- `podman_quadlet` grows a `quadlet_userns`/hardening surface only as needed; no change to the one-shared-network-per-guest model.
- CI (`guest-vm-ci` spec): the verify play asserts user-instance units; the CI guest runs converges as `core` with linger; second-convergence idempotence gate unchanged.
- drone-04 (Fedora CoreOS): same conversion — user quadlets, core user, `/srv/makemkv` chowned; optical-device access via group membership instead of root.
- Dependency: the `guest` image gains the rootless toolchain and the `core` user via the companion change in `kevindurb/bootc` (`guest-rootless`); this change is sequenced **before** stage-2 staging provisioning.

## Capabilities

### New Capabilities
- `rootless-quadlets`: user-quadlet topology and lifecycle rules for all service guests and drone-04 — the `core` user contract, unit placement, linger, volume ownership, device access, and the port rule for unprivileged binds.

### Modified Capabilities
- `guest-vm-ci`: the "Quadlet units are generated" requirement changes to assert the user-instance units (`systemctl --user` as `core`) rather than system units; the CI converge runs the playbooks with an unprivileged `core` context.

## Impact

- `roles/podman_quadlet/**`, `roles/*/tasks/main.yml` (become/user context), `defaults` (uid constants), molecule/verify fixtures, `tests/verify/*`.
- `inventory/group_vars/all/vars.yml` (smtp target move), `playbooks/svc-core.yml` (tailscale serve target via existing playbook var), `tests/fixtures/*`.
- NFS ownership model assumed throughout: media files are uid 1000 on the export; no idmapped mounts introduced.
- Drone-04: FCOS — no dnf; anything not already in the image must arrive via the conversion plan (verify with `rpm -q` during stage 1 contact).
- Sequencing: blocks stage-2 (staging rehearsal of this is the point); independent of stage-1 except for drone-04 tasks.
