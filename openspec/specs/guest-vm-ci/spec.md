# guest-vm-ci Specification

## Purpose

Defines how this repository proves in CI — without any hardware or a live
tailnet — that its Ansible guest playbooks converge on a virgin machine
to the state the repo declares. The artifact under test is the real
production guest image (`ghcr.io/kevindurb/guest`), booted per run as a
privileged systemd container.

## Requirements

### Requirement: Guest playbooks converge in CI from a cold start
Every guest-facing playbook SHALL, when run against a fresh container
started from `ghcr.io/kevindurb/guest:latest`, complete successfully with
no manual intervention.

#### Scenario: Cold-start converge
- **WHEN** the CI workflow runs a guest matrix leg on a clean checkout
- **THEN** a container is started from the current `:latest` guest image
  with the ostree deployment machinery masked (`/dev/null` bind mounts)
- **AND** an Ansible converge of that leg's playbook completes with zero
  failed tasks

#### Scenario: Connection is self-contained
- **WHEN** the container starts in CI
- **THEN** ansible reaches it via the podman connection plugin (no SSH, no
  host keys, no cloud-init seed), and no credential enters the image

### Requirement: Convergence is idempotent
After the first successful converge, re-running the same playbook SHALL
report zero changed tasks.

#### Scenario: Second run changes nothing
- **WHEN** the converge is run a second time in the same container
- **THEN** the PLAY RECAP shows `changed=0` for the host and the job fails
  otherwise

### Requirement: Rendered artifacts are verified, not just written
After converge, CI SHALL assert the rendered result, including generation
of podman quadlet units and presence/validity of rendered configuration
files, without starting application containers.

#### Scenario: Quadlet units are generated
- **WHEN** a guest defines quadlets and the converge finishes
- **THEN** `systemd` reports the corresponding `*.service` units as loaded
  and enabled, proving the quadlet files parsed and the generator accepted
  them

#### Scenario: Config content is what the role intended
- **WHEN** the converge finishes
- **THEN** each role's sentinel files match their declared content (upstream
  URLs, image tags, paths), checked by a dedicated verify play

### Requirement: CI never touches the tailnet or real secrets
CI runs SHALL NOT join a tailnet, and SHALL NOT require any production
secret; fixture values stand in for every vault reference.

#### Scenario: No tailnet enrollment
- **WHEN** the converge completes in CI
- **THEN** `tailscaled` is active but unenrolled, all service advertisements
  skipped, and `tailscale serve status --json` shows no advertised services
- **AND** the service advertisement path itself is exercised against a
  stubbed `tailscale` binary that only logs argv, never opens a socket; an
  assertion confirms the expected `serve --service=` calls were made

#### Scenario: Missing vault reference fails loudly
- **WHEN** a role references a variable absent from both fixtures and
  inventory defaults
- **THEN** the converge fails with an undefined-variable error, not with a
  skipped or silently wrong configuration

### Requirement: Node roles are render-tested
Hypervisor-facing roles (kernel parameters, modprobe/sysctl, vzdump job
definition) SHALL be validated by rendering and content assertion without a
PVE host.

#### Scenario: Node config renders correctly
- **WHEN** the node-render job runs
- **THEN** the rendered files (e.g. `zfs.conf` ARC cap, `ksm` off switch,
  vzdump job definition) match the declared templates, and nothing is
  applied to any host

### Requirement: The gate is binding but scoped
The workflow SHALL block merging on failure for changes under `roles/`,
`playbooks/`, `tests/`, `inventory/`, and `group_vars/`; documentation-only
changes SHALL NOT trigger the guest legs.

#### Scenario: Docs-only PR stays green without running guest legs
- **WHEN** a PR touches only Markdown files
- **THEN** the guest legs are skipped and the required checks still pass

#### Scenario: Broken role blocks merge
- **WHEN** a PR breaks a guest role such that the converge or idempotence
  gate fails
- **THEN** the workflow reports failure on the PR
