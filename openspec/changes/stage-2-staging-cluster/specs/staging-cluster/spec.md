# staging-cluster Specification

## Purpose

Define the contract for the staging PVE cluster so the production cutover is
a re-run of a verified procedure rather than a first attempt. Staging exists
to absorb all build-time risk; it never holds production data and never
touches production.

## ADDED Requirements

### Requirement: Staging cluster topology
A 3-node PVE cluster (`stage-pve-01/02/03`, 192.168.42.31-33) SHALL exist on
the retired Haswell hardware, installed from the `proxmox-ve` bootc image
(composefs root; ZFS retained only as the `local-zfs` guest-storage pool),
with 3-node
qdevice-free quorum and no shared storage and no HA, mirroring the prod
topology at reduced size.

#### Scenario: cluster forms
- **WHEN** the three nodes are installed and `pvecm create/add` completes
- **THEN** `pvecm status` shows 3/3 votes and all nodes see each other

### Requirement: Node OS is image-managed
PVE nodes SHALL be installed from and upgraded via the `proxmox-ve` bootc
image; nodes SHALL NOT install packages via apt at apply time. Image changes
roll out as rebuild → `bootc upgrade`, one node at a time, staging first.

#### Scenario: node upgrade rehearsal
- **WHEN** a new `proxmox-ve` image is published to ghcr.io
- **THEN** each staging node upgrades via `bootc upgrade`, reboots into the
  new image, rejoins quorum, and its guests start cleanly

### Requirement: Single playbook tree, environment-scoped inventory
All staging configuration SHALL be applied from the same playbooks as
production, with environment differences confined to `inventory/staging/`
and its group_vars (hostnames, IPs, `staging-` name prefix). Production-
only conditionals inside roles are prohibited.

#### Scenario: one-command parity check
- **WHEN** `ansible-playbook -i inventory/staging/ playbooks/site.yml --check --diff` is run
- **THEN** it completes without referencing staging-specific logic inside roles, and the identical command against `inventory/production/` is the cutover command

### Requirement: Empty-data staging
Staging guests SHALL NOT hold production data. Fixtures are permitted only
to exercise a restore/upgrade procedure, and SHALL be disposable.

#### Scenario: no real data present
- **WHEN** any staging guest or dataset is inspected at any point before cutover
- **THEN** no production user data, media, or database contents are present

### Requirement: Tailnet isolation via naming
Staging guests SHALL join the shared tailnet with a `staging-` hostname
prefix and SHALL NOT register any name used by a production service.

#### Scenario: name collision impossible
- **WHEN** a staging guest registers on the tailnet
- **THEN** its name begins with `staging-` and differs from every prod guest name

### Requirement: Backup loop rehearsed
A nightly vzdump job targeting `rust/backups/pve` SHALL run on staging with
the production retention policy, and at least one guest SHALL be restored
from a vzdump archive into staging before cutover is proposed.

#### Scenario: restore test
- **WHEN** the scheduled job has produced at least one archive
- **THEN** a scratch guest restore from that archive completes and the guest boots

### Requirement: Cutover consumes staging only via the repo
The production cutover SHALL rebuild guests from the playbooks and inject
data from `rust/pre-pve` dumps; no staging disk image, vzdump archive, or
dataset SHALL be used as a production restore source.

#### Scenario: prod build inputs
- **WHEN** Phase 2/3 re-apply the playbooks on `pve-01/02/03`
- **THEN** all inputs come from git and `rust/pre-pve`, not from staging storage
