## Context

The migration will stand up ~11 service guests from this repo. Until now the
only executable checks any playbook could get were `yamllint`, `ansible-lint`,
and `--syntax-check` — all pre-execution. The homelab is also changing guest
type: service guests become bootc VMs booted from `ghcr.io/kevindurb/guest`
(Fedora-based; see `kevindurb/bootc` change `guest-image`) instead of Debian
LXCs. CI runs the real playbooks against the exact artifact production will boot.
An earlier iteration of this change booted the image under QEMU in the
runner; that moved to the bootc repo (which owns the image build), while
this repo converges it as a privileged systemd container via molecule's
podman driver — fast enough to run on every relevant PR, and honest about
what it proves (plays converge; the VM boot itself is proven in bootc).

## Goals / Non-Goals

**Goals:**
- Every guest-facing role converges green on the real guest image, in CI,
  on every relevant PR — before staging hardware exists.
- A rendered-artifact gate for things CI cannot run (quadlets, systemd
  units): files render, `daemon-reload` generates units, units are enabled.
- Node-level roles get meaningful automated checks (rendered file content)
  without a PVE host.
- Docs (MIGRATION.md, stage-2 change, README) updated to the bootc-VM
  reality so the written plan matches what CI tests.

**Non-Goals:**
- No PVE host in CI (no pvecm, no zvols, no vzdump execution, no pvesm).
  The node image itself is boot-tested in the bootc repo.
- No real application traffic tests ("does jellyfin answer HTTP") — that is
  the staging checklist's job.
- No tailnet enrollment from CI. Tailscale Services advertisements are
  applied only when `tailscale_enroll` is true (never in CI).
- No changes to `apply.yml` / `drift.yml` semantics (Stage 1 owns those).
- HAOS: untouched (appliance VM, not built from this repo).

## Decisions

1. **Molecule scenarios on podman, not a homegrown VM harness.** Each matrix
   leg runs `molecule test -s <leg>`: the `ghcr.io/kevindurb/guest:latest`
   image boots as a privileged systemd container (`--systemd=always`), with
   the ostree deployment machinery masked via `/dev/null` bind mounts
   (`var.mount`, `ostree-*`) so `/var` stays the image's writable directory.
   The full guest VM boot check (raw-disk `bootc install to-filesystem`,
   QEMU, cloud-init seed) is owned by kevindurb/bootc, where the image is
   built — a green VM boot there validates the artifact, while here we
   validate what the image runs. Idempotence is molecule's built-in
   second-converge check.

2. **No baked credentials.** Molecule reaches the container via
   `podman exec` (the `containers.podman` connection plugin); no SSH keys
   or cloud-init seed are involved. `become: true` is a no-op on the root
   podman connection.

3. **Playbooks connect through explicit group inventory.** Each scenario's
   platform is added to the group its playbook targets (`svc_core`, `nas`,
   …); `tests/fixtures/group_vars/all.yml` is linked into the generated
   inventory as `group_vars/all.yml` so CI overrides match how production
   consumes group_vars.

4. **Fixtures, never vault, in CI.** `tests/fixtures/group_vars/all.yml` defines dumb
   values (`fixture-smtp-password`, etc.) for every vaulted variable the
   roles reference, linked into the molecule inventory as `group_vars/all.yml`. A fixture
   and the real `inventory/group_vars/all/vault.yml` are kept in sync by convention
   (documented in the file header); CI fails loudly if a role references an
   undefined variable, which is the desired coupling.

5. **Per-leg matrix, path-filtered.** Legs: `common+svc-core`, `monitoring`,
   `media`, `arr`, `immich`, `apps`, `misc` (omada + drone-04 quadlets),
   plus a non-booting `node-render` job. Workflow triggers on
   `roles/**`, `playbooks/**`, `tests/**`, `inventory/**`,
   `group_vars/**`, and the workflow itself — doc-only PRs stay free.
   Scheduled weekly cron re-runs everything so a bad `:latest` base image
   surfaces without a PR. `workflow_dispatch` for manual runs.

6. **Assert, don't run, the services.** After converge, a verify play asserts:
   - expected units exist and are enabled (`systemctl is-enabled`),
   - podman-generated units for quadlets exist after `daemon-reload`
     (i.e. the quadlet generator accepted the files),
   - key rendered files carry expected content (grep a sentinel: config
     paths, upstream URLs, image tags),
   - nothing listens that shouldn't (e.g. `tailscaled` active but not
     enrolled; assert `tailscale status` reports logged-out, not up).
   Containers are never started in CI. This keeps legs ~3–6 minutes.

7. **Idempotence is a hard gate.** After the first converge, the workflow
   re-runs the same converge and fails if the PLAY RECAP for any host shows
   `changed>0`. Roles that legitimately mutate state must use
   `changed_when`/`creates:` properly — this is where "ansible-lint was
   green" roles go to die, which is the point.

8. **Node/hypervisor roles are render-tested, not executed.** A
   `node-render` job templates the ARC/KSM/sysctl/modprobe/vzdump files into
   a temp dir and asserts contents; nothing is applied. These roles are
   expected to contain almost no logic beyond templating.

9. **Quadlets are tested via the generator, on the guest VM.** drone-04 is
   FCOS (similar podman/systemd semantics to Fedora), so rendering quadlets
   and running `systemctl daemon-reload` inside the guest VM and asserting
   the generated `*.service` units exist is a faithful-enough test. The
   FCOS-specific parts (rpm-ostree layering) are render/assert only.

10. **`:latest` is tracked deliberately.** A red run caused by the weekly
    base-image rebuild is the system working. If it ever flakes, fix the
    image, don't pin around it. (Pin digest only as an emergency lever,
    documented in the workflow header — not as normal practice.)

## Risks / Trade-offs

- [Floating `:latest` breaks CI without any local change] → weekly cron
  surfaces it on this repo's schedule; fix forward in the image repo.
- [GHA free-tier minutes burned on leg runtime] → path filters + weekly
  cron; observed legs run ~2.5–8 min; svc-apps is the long pole — split or
  trim it if the bill hurts.
- [Podman-in-container diverges from the real VM] → the ostree units are
  masked via `/dev/null` bind mounts (they remount empty `/var` in a
  container); the bootc repo's VM boot test covers what the container
  cannot (ostree deployment, seed handling).
- [Fixtures drift from the real vault schema] → converge fails on undefined
  vars; the fix is one new line in both files. Convention documented in
  `tests/fixtures/group_vars/all.yml` header.
- [Green CI mistaken for "ready for prod"] → staging checklist in
  MIGRATION.md remains the gate; CI only proves the playbooks are
  self-consistent on a fresh guest. Docs updated to say so.
- [`scp`/`sudo` assumptions hardcode `ci` user] → roles use `ansible_user`
  consistently; tests pin `ansible_user=ci` via inventory, not in roles.
- [Quadlet generator output differs between podman versions] → image pins
  Fedora's podman; drift shows up as CI failure on image rebuild, not as
  silent prod drift.

## Migration Plan

1. Land image (`kevindurb/bootc` change `guest-image`) and confirm it pulls
   anonymously.
2. Land this change behind `workflow_dispatch` only (legs runnable, not yet
   required); iterate until all legs green.
3. Enable on `pull_request` + pushes to `main` (still path-filtered).
4. Update MIGRATION.md / stage-2 artifacts / README (same PR or fast
   follow).
5. Staging hardware arrives → stage-2 runs the same playbooks against
   `stage-pve-*` — unchanged inputs, real targets.

Rollback: delete/disable `test.yml`; nothing else depends on it. Playbooks
are ordinary Ansible and remain applicable manually.

## Open Questions

- Final leg list granularity: 8 legs vs. 4 fat ones — decide once leg
  runtimes are measured on the first green run.
- Whether `ci` user should match the future staging admin user name for
  muscle memory (currently `ci`; likely fine either way).
- Whether `ansible-lint` should gain a custom rule forbidding
  `ansible.builtin.package`/`dnf` in guest roles (enforcing the
  image-owns-packages rule) — nice guard, not required for merge.
