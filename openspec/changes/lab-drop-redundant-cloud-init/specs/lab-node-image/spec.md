## ADDED Requirements

### Requirement: Nodes build from the published base image
The lab SHALL install node disks directly from
`ghcr.io/kevindurb/proxmox-ve`; no per-node overlay image or overlay
Containerfile exists.

#### Scenario: Fresh lab build
- **WHEN** `lab/build-nodes.sh` runs
- **THEN** each node's disk is installed from the published
  `ghcr.io/kevindurb/proxmox-ve:latest` image with no local image build step

#### Scenario: Overlay removed
- **WHEN** the lab directory is inspected
- **THEN** there is no `lab/nodes/Containerfile` and no reference to a
  `lab-pve` local image tag

### Requirement: sudo in the base image
The `proxmox-ve` image SHALL include `sudo`, so `limactl shell <node> -- sudo …`
and `lab/setup-cluster.sh` work without any overlay.

#### Scenario: Passwordless sudo for the lima user after first boot
- **WHEN** a node has booted and cloud-init has run
- **THEN** `sudo` is present and usable by the lima user (NOPASSWD per lima
  cidata), and `limactl shell lab-pve-1 -- sudo pvecm status` succeeds

### Requirement: Hostname from cloud-init
The node hostname SHALL come from lima's cidata via the base image's
cloud-init (`set_hostname`/`update_hostname`); nothing in the lab may bake a
hostname into the image.

#### Scenario: Node comes up with its lima-derived hostname
- **WHEN** a lab node boots for the first time
- **THEN** `hostname` reports `lima-<instance-name>` (e.g. `lima-lab-pve-1`)
  and `getent hosts $(hostname)` resolves

### Requirement: Routing from cloud-init
The node's default route SHALL be provided by cloud-init rendering lima's
DHCP network-config via the ifupdown2 (ENI) renderer; no static default
route may be baked into the image or injected by the lab.

#### Scenario: Default route present after first boot
- **WHEN** a lab node finishes first boot
- **THEN** `ip route` shows a default route via DHCP on the lima NIC
  (eth0) with no lab-managed override unit

### Requirement: pve-hostname-hosts boot unit
The image SHALL ship a systemd oneshot (`pve-hostname-hosts.service`,
ordered before `pve-cluster.service`) that maps the node hostname to its
primary global IPv4 in `/etc/hosts` on every boot (idempotent, marked with
`# pve-hostname-hosts`), so that PVE's pmxcfs can start on DHCP networks
with no seed-provided hosts entry.

#### Scenario: Fresh boot on a DHCP lab node
- **WHEN** a freshly installed lab node boots with no cloud-init seed
- **THEN** `/etc/hosts` contains a non-loopback entry for the hostname
  before `pve-cluster.service` starts, and `pve-cluster` reaches `active`

#### Scenario: Existing mapping is left alone
- **WHEN** `/etc/hosts` already maps the hostname to a non-loopback address
  (e.g. seeded static entry)
- **THEN** the unit exits without adding a duplicate

### Requirement: cloud-init not reinstalled by the lab
The lab SHALL NOT install or upgrade cloud-init; the base image's
configuration (NoCloud-only, ENI renderer, `cloud-init.target` enabled) is
authoritative.

#### Scenario: Base image is the only package source
- **WHEN** the node image is assembled by `build-nodes.sh`
- **THEN** the installed cloud-init is exactly the base image's, with no
  apt transaction from the lab
