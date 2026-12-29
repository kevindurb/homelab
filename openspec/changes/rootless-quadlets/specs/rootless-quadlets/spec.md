## ADDED Requirements

### Requirement: All containers run as an unprivileged user
Every podman quadlet on every service guest and on drone-04 SHALL run as the unprivileged `core` user (uid 1000) via that user's systemd instance. No quadlet SHALL remain a system unit running as root after this change lands.

#### Scenario: Converge completes on a staging guest
- **WHEN** a guest playbook converges on a virgin stage-\* guest
- **THEN** `systemctl --user -M core@ list-units --type=service` (or equivalent as the `core` user) shows each rendered quadlet's `podman-*.service` as loaded and enabled
- **AND** the system instance (`systemctl list-units`) shows no `podman-*.service` units

#### Scenario: drone-04 keeps its containerized tooling
- **WHEN** the drone-04 playbook converges
- **THEN** the makemkv quadlet and its timers run as `core` user units, and the optical devices are accessible via `core`'s group membership rather than root

### Requirement: User units start at boot without an interactive login
The `core` user SHALL have systemd lingering enabled, and each rendered quadlet unit SHALL be wired so it starts at boot.

#### Scenario: Reboot brings the stack up
- **WHEN** a converged guest is rebooted with no human login
- **THEN** the guest's quadlets start automatically and their published ports become reachable

### Requirement: /srv ownership matches the uid-1000 ownership model
All mutable application state under `/srv` SHALL be owned by uid 1000 / gid 1000. Ansible-rendered configuration files mounted read-only into containers SHALL NOT require container-user write access and MAY remain root-owned.

#### Scenario: Immich stack writes its database
- **WHEN** the immich postgres container initializes its data directory under `/srv/immich/postgres`
- **THEN** the directory is writable by the container's root (host uid 1000) without any idmapped mount or host-side chown beyond the converge-time `chown -R 1000:1000`

#### Scenario: NFS media stays compatible
- **WHEN** a media container reads from the NFS export mounted at `/media`
- **THEN** access works exactly as before the conversion, because the export is owned by uid 1000 and the container's root maps to host uid 1000

### Requirement: Published ports are unprivileged
No quadlet SHALL publish a port below 1024. The smtp-relay service SHALL publish host port 2525, and the advertised tailscale service target SHALL reference `127.0.0.1:2525`.

#### Scenario: smtp-relay reachable via tailnet after conversion
- **WHEN** the svc-core playbook converges
- **THEN** the smtp-relay container publishes 2525:25, `tailscale serve` advertises the `smtp-relay` TCP service targeting `tcp://127.0.0.1:2525`, and no host sysctl (e.g. `ip_unprivileged_port_start`) is modified

### Requirement: SELinux confinement is preserved for local volumes
Quadlet bind mounts of local `/srv` paths SHALL retain `:z` labeling, and NFS bind mounts SHALL remain without `:z` under the mount's `context="system_u:object_r:container_file_t:s0"` option. SELinux SHALL remain enforcing.

#### Scenario: Local state dir relabels cleanly for the unprivileged user
- **WHEN** a role renders a quadlet with `:z` on a `/srv` path owned by uid 1000
- **THEN** the container starts and the files carry the `container_file_t` label with no denials in the audit log

### Requirement: Device access is group-mediated, not root-mediated
Containers requiring host devices (jellyfin `/dev/dri`, drone-04 optical drives) SHALL gain access via membership of the `core` user in the owning group (`render`/`video`/optical), not via running as root.

#### Scenario: Jellyfin gets GPU access without root
- **WHEN** the media guest converges with `jellyfin_gpu_passthrough` enabled
- **THEN** the jellyfin container can open `/dev/dri/renderD*` while running as host uid 1000

### Requirement: Per-guest network trust model is unchanged
Each guest SHALL keep a single rootless podman network per guest (the existing `homelab` network semantics) shared by that guest's containers; no cross-guest networking is introduced.

#### Scenario: Immich stack resolves its members by name
- **WHEN** the immich stack converges
- **THEN** `immich-server` resolves `immich-postgres` and `immich-valkey` by container name over the per-guest rootless network
