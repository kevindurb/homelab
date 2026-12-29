## MODIFIED Requirements

### Requirement: Rendered artifacts are verified, not just written
After converge, CI SHALL assert the rendered result, including generation of podman quadlet units and presence/validity of rendered configuration files, without starting application containers.

#### Scenario: Quadlet units are generated
- **WHEN** a guest defines quadlets and the converge finishes
- **THEN** the `core` user's systemd instance reports the corresponding `podman-*.service` units as loaded and enabled, proving the quadlet files parsed and the user-session generator accepted them

#### Scenario: Config content is what the role intended
- **WHEN** the converge finishes
- **THEN** each role's sentinel files match their declared content (upstream URLs, image tags, paths), checked by a dedicated verify play
