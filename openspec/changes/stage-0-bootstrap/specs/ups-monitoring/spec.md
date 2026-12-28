# ups-monitoring Specification

## Purpose

The UPS currently feeds UPS data to whatever node holds its USB cable. After
the move it must keep doing so from drone-04, be exported for Prometheus, and
be visible enough to catch a dead battery or failed shutdown path before the
next power event.

## Requirements

### Requirement: NUT runs on drone-04 alongside the existing deployment
`nut` (driver for the UPS HID/USB device) SHALL run on drone-04 after the USB
device is moved there. The in-cluster Kubernetes `nut` deployment SHALL NOT
be modified or removed in this stage; its retirement belongs to the cleanup
phase after PVE is live. Two readers reporting the same UPS is acceptable
and expected during the transition.

#### Scenario: UPS attached to drone-04
- **WHEN** the USB device is moved and drone-04's nut service is started
- **THEN** `upsc <ups>` returns battery charge, load, and runtime, and the
  existing in-cluster nut continues to run untouched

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
