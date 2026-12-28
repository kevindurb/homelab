# ups-monitoring Specification

## Purpose

The UPS currently feeds UPS data to whatever node holds its USB cable. After
the move it must keep doing so from drone-04, be exported for Prometheus, and
be visible enough to catch a dead battery or failed shutdown path before the
next power event.

## Requirements

### Requirement: NUT runs on drone-04
`nut` (driver for the UPS HID/USB device) SHALL run as a systemd service on
drone-04 after the USB device is moved there. The previous host SHALL have
its NUT packages removed or disabled to avoid split-brain reporting.

#### Scenario: UPS attached to drone-04
- **WHEN** the USB device is moved and drone-04 reboots (or the service is
  started)
- **THEN** `upsc <ups>` returns battery charge, load, and runtime, and the
  previous monitoring host no longer claims the device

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
