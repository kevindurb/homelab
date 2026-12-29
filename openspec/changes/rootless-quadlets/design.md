## Context

Today every quadlet in the estate (svc-core, svc-apps, svc-monitoring, media, immich, svc-arr, drone-04, omada) is a **system** unit running as root, rendered by `roles/podman_quadlet` into `/etc/containers/systemd/`. Guests are bootc VMs built from `ghcr.io/kevindurb/guest`; drone-04 is Fedora CoreOS. All app state lives in per-app directories under `/srv` on local disk; all media lives on drone-04's NFS export (`/media`) owned by uid 1000, mounted with `context="system_u:object_r:container_file_t:s0"`. Published ports are all >1024 except smtp-relay (25). Tailscale Services proxy `127.0.0.1:<port>`, so service discovery never depends on a privileged host port. Nothing is deployed yet (stage 1 and stage 2 are both 0/30), so this is the last cheap moment to change the execution model.

A companion change in `kevindurb/bootc` (`guest-rootless`) creates the `core` user (uid 1000) and adds the rootless toolchain to the guest image. This design assumes that image is published and consumed before this repo converges a guest.

## Goals / Non-Goals

**Goals:**
- No quadlet runs as root anywhere, including drone-04.
- Bind-mount `/srv` kept; NFS consumption unchanged; no idmapped mounts.
- Per-guest single shared `homelab` network preserved (stacks keep working).
- Boot-start without login via linger; Ansible-driven converge unchanged in shape (root SSH, become to `core` for user-session steps).
- Land before stage-2 so staging rehearses the final architecture.

**Non-Goals:**
- No named volumes (explicitly rejected — `/srv` stays the single obvious location, matching vzdump restore semantics).
- No per-app users, no rootless-in-rootless nesting beyond what CI requires, no SELinux policy modules, no `sysctl ip_unprivileged_port_start`.
- drone-04 stays on its existing packages — no FCOS layering beyond what conversion requires.
- Tailscale, tailscaled, hardened system services (sshd, node_exporter if present in image) stay as-is; this change only converts podman workloads.

## Decisions

1. **One `core` user (uid 1000) per guest, not per-app users.** The NFS export is uid 1000; mapping container-root → host 1000 makes every `/media` access work exactly as today with zero idmapping. Per-app users would force separate networks (rootless networks are per-user), breaking the immich (4 containers) and arr (qbittorrent↔sonarr/radarr) stacks and the shared `homelab` net. Alternative rejected: `UserNS=auto` on root quadlets — keeps systemd as root and re-creates per-uid variance without removing root from the lifecycle; less blast-radius reduction per unit of complexity.

2. **User quadlets + linger, not `systemd` system units calling podman-as-user.** Quadlet user generators + `loginctl enable-linger core` give the same converge/reboot semantics as today with `default.target` instead of `multi-user.target`. Ansible reaches the user manager via `become_user: core` with `XDG_RUNTIME_DIR=/run/user/1000`.

3. **smtp-relay publishes 2525, tailscale serve targets `127.0.0.1:2525`.** Alternative: `net.ipv4.ip_unprivileged_port_start=25`. Rejected — a host-wide sysctl to satisfy one port; the serve-target change is two variables in the svc-core playbook and zero host state.

4. **`/srv` stays bind mounts; chown `-R 1000:1000` at converge.** Multi-uid images (postgres uid 999 et al.) self-correct inside the userns (container root chowns its data dir to mapped subuids), as today with real root. Named volumes rejected for now: they auto-manage userns ownership but hide state under `~core/.local/share/containers/storage`, complicating 3am restores; revisit only if `:z`-as-unprivileged-user fails verification (see Risks).

5. **SELinux: keep `:z` on local `/srv` volumes; keep NFS mounts unlabeled (`context=` mount option, no `:z`).** The unprivileged user owns the local dirs, so relabeling targets files it controls. If relabeling proves impossible in practice, fall back is `:Z`→named volume or `label=disable` per-container — decided by staging evidence, not in advance.

6. **Device pass-through via group membership.** `core` joins `render`/`video` (jellyfin VAAPI) and the optical device groups (drone-04 makemkv). No root, no capability widening beyond the device nodes.

7. **drone-04 (FCOS) converts to the same model**, verifying `shadow-utils`/`pasta`(or `slirp4netns`)/`netavark`/`aardvark-dns` presence via `rpm -q` during stage-1 contact before scheduling the conversion. If FCOS lacks something, the fallback is documenting drone-04 as a known-exception rather than layering packages.

8. **CI changes are part of the converge contract**, not an afterthought: the guest CI container must permit nested unprivileged userns creation; the verify play asserts the user instance, not the system instance. The image must ship the rootless toolchain — verified here via the bumped `:latest` in the staging rehearsal.

## Risks / Trade-offs

- [Rootless `:z` on core-owned local dirs may fail or silently not label] → staging/CI rehearsal asserts container can write AND label; fallback is per-path named volumes (decision 4 reversible).
- [Nested rootless podman in GitHub-hosted CI runners hits userns/sysctl limits] → guest CI container already runs privileged-ish; if unprivileged-userns is blocked, run the quadlet-verify step in a VM-based job instead; tracked as a tasks.md risk item.
- [immich postgres/ml multi-uid writes to `/srv/immich/*` break in subtle ways] → first staging checklist item; revert-to-rootful per-guest is the documented rollback.
- [drone-04 conversion touches a bare-metal NAS holding the only media copy] → conversion only after drone-04 NFS consumers (media/immich) are verified on staging; `rust` pool snapshot before and after.
- [Env files move from root-only `/etc/containers/env` to core-owned paths] → same 0600 semantics, still outside git, vault-sourced; no plaintext exposure increase.
- [Linger failure means silent no-start on reboot] → CI asserts units enabled (linger) and a reboot test in stage 2 gates the cutover.

## Migration Plan

1. Land `kevindurb/bootc#guest-rootless`; publish new `guest` image (CI).
2. Land this change's infra: `podman_quadlet` rework, group memberships, svc-core port change, fixtures, CI.
3. Stage-2 builds the staging cluster from the new image; full rehearsal including reboot tests and immich postgres restore.
4. drone-04 conversion is scheduled inside stage-1/stage-2 boundary work: verify FCOS packages (step 7 above), snapshot `rust`, converge, verify makemkv/handbrake.
5. Prod cutover inherits whichever path staging validates; no dual-mode (root+rootless) coexistence in steady state.

Rollback at any stage: re-run with the reverted `podman_quadlet` (system quadlets return; `/srv` ownership 1000:1000 is harmless to root containers). No data migration either direction.

## Open Questions

- Exact FCOS package set for drone-04 (`rpm -q shadow-utils passt slirp4netns netavark aardvark-dns`) — blocked on stage-1 access.
- Whether `omada` (host network) stays `network: host` rootless or moves to a published-ports model — host networking works rootless but pins us to one container per port space; keep host networking unless omada complains.
- Whether the CI verify step runs as `core` via `become` on the container or via a second systemd session — implementation detail for tasks.md.
