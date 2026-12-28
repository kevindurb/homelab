# ups-monitoring Specification

## Purpose

The UPS currently reports through the k8s `nut` pod on drone-03 (the `hardware/ups`
node). It must keep working until the cluster is dismantled. Stage 0 prepares
drone-04 to take over — packages installed, config written and validated
against a dummy driver — without touching the live feed. The actual cutover
(USB move + k8s `nut` removal) happens in the Phase 2 wipe window.

## ADDED Requirements

### Requirement: NUT is staged on drone-04, inactive
`nut` and `nut_exporter` SHALL be installed on drone-04 with configuration
validated against NUT's `dummy-ups` driver. The real driver SHALL NOT be
enabled against the physical UPS in this stage, and the k8s `nut` deployment
SHALL remain untouched.

#### Scenario: staged but not live
- **WHEN** Stage 0 completes
- **THEN** the UPS USB cable is still in drone-03, the k8s `nut` pod is still
  Running with fresh metrics, and drone-04 has a validated config + a dummy-ups
  test log proving the stack works

### Requirement: Staged config is real, not a placeholder
The `ups.conf`/`upsd.conf`/`upsmon.conf` written during staging SHALL be the
production configs except for the driver name (`dummy-ups` vs the live HID
driver), so Phase 2 is a one-line driver change plus a USB move.

#### Scenario: cutover is mechanical
- **WHEN** Phase 2 runs its UPS step
- **THEN** switching driver, moving the cable, and starting `upsd` yields a
  working `upsc` output on the first try

### Requirement: Metrics exposed for Prometheus
`nut_exporter` (or an agreed equivalent) SHALL expose UPS metrics on an
HTTP endpoint reachable only from the internal network and Tailscale, so the
new monitoring VM can scrape it without credentials.

#### Scenario: scrape from monitoring guest
- **WHEN** svc-monitoring (future) scrapes the endpoint
- **THEN** it returns UPS charge/load/runtime metrics in Prometheus format

### Requirement: Graceful shutdown policy defined
A documented policy SHALL exist for what happens on low battery: which hosts
shut down at which thresholds (at minimum: drone-04 itself last, PVE nodes and
critical guests first via shutdown ordering), even if full automation is
deferred. The document lives in this repo.

#### Scenario: low battery event (human procedure)
- **WHEN** utility power fails and the UPS crosses the documented threshold
- **THEN** the documented runbook (SHUTDOWN.md) tells the operator exactly
  what to do, in order
