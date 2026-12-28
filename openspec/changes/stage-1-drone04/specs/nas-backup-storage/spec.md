# nas-backup-storage Specification

## Purpose

Drone-04 holds the only off-node copies the migration depends on: the
pre-cutover point-in-time dump of every k8s volume, and the steady-state
Proxmox backup target. Both must exist, be sized, and be verified before any
k8s node is wiped.

## ADDED Requirements

### Requirement: Dedicated datasets on rust
The `rust` pool SHALL carry two new filesystems: `rust/backups/pve` (vzdump
NFS target, quota sized for the guest set, grows into monthly retention) and
`rust/pre-pve` (one-shot cutover dumps). `/media` and its quota MUST NOT be
impacted; existing consumers (jellyfin, immich paths) MUST NOT see changed
mount semantics.

#### Scenario: datasets exist with quotas
- **WHEN** the change is applied
- **THEN** `zfs list rust/backups/pve rust/pre-pve` shows both datasets with
  quotas and mountpoints under `/mnt/rust/...` consistent with existing
  dataset conventions

### Requirement: NFS export restricted to the cluster
`rust/backups/pve` SHALL be exported over NFS to exactly the six PVE nodes
(192.168.42.21-23 prod, 192.168.42.31-33 staging) with root-squash
disabled for that export only (PVE mounts as root), everything else on
drone-04 unchanged.

#### Scenario: export visible from a PVE node
- **WHEN** a PVE installer or PVE node mounts the export
- **THEN** it mounts read-write by root and can create directories; a random
  other LAN host gets `access denied`

### Requirement: Pre-migration dump path verified
The migration runbook MUST execute its per-node snapshot/send/recv procedure
on a throwaway dataset on the k8s nodes before any node is wiped, and the
result MUST be verified by mounting the received snapshot clone read-only
and spot-checking contents.

#### Scenario: dry-run dump
- **WHEN** the dry run executes `zfs snapshot`, `zfs send`, and `zfs recv`
  for a disposable dataset
- **THEN** the received clone mounts read-only and its file inventory matches
  the source

#### Scenario: real dump is attempted with no prior verification
- **WHEN** pre-flight verification evidence is absent
- **THEN** the migration runbook refuses to proceed (documented gate, human-enforced)

### Requirement: Backup target usable by Proxmox
The NFS export SHALL be registerable as PVE storage of type `nfs` able to
hold vzdump archives with the agreed retention (daily×7, weekly×4, monthly×3).

#### Scenario: retention config lands with Phase 2
- **WHEN** Phase 2 (PVE install) completes
- **THEN** `pvesm status` lists the backup store and a test `vzdump` of a
  scratch VM/CT succeeds against it
