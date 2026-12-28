## Context

Stage 0 produced a lint-clean repo with lint-only CI. This stage is the first
time anything reaches a live machine, and the only machine it may reach is
drone-04 (plus one read-only snapshot+send of a throwaway dataset on a k8s
node for the rehearsal). The k8s cluster keeps running throughout; the goal
is to have every piece of the Phase 1+6 machinery pre-flight checked.

drone-04 is Fedora CoreOS: rpm-ostree image-based, so `nut` arrives as a
layered package (`rpm-ostree install nut`) or via container. Package layering
triggers a reboot of drone-04 — acceptable, it's the NAS, but schedule it and
confirm no scrubs/nfs heavy I/O are in flight, and warn before/after because
`/media` will pause briefly. Alternatively nut inside a quadlet avoids the
reboot; decision deferred to implementation with a preference for the layer
if the image supports it cleanly, else quadlet.

## Goals / Non-Goals

**Goals**
- Everything Phase 1+ needs exists and is verified, except the k8s wipe itself.
- The only host touched is drone-04 (+ one throwaway snapshot on a k8s node).
- Every action here is reversible in one command or one `git revert`.

**Non-Goals**
- No PVE install, no inventory for the minis, no k8s changes beyond the
  throwaway zvol, no `/media` changes.
- No tailnet removals; `tag:gha` is purely additive.

## Decisions

1. **ACL before CI apply.** `tag:gha` + `tag:gha -> <drone-04's tag> tcp:22`
   lands as its own PR first; `apply.yml` only exists afterward. Keeps every
   CI run green-by-construction.
2. **First apply is supervised.** Run the first `apply.yml` manually
   (`workflow_dispatch`) with `--check --diff` shown in the log before letting
   `push` trigger it.
3. **nut via rpm-ostree layer preferred, quadlet acceptable.** Constraint:
   no FCOS hacks; if the package isn't in the Fedora repos for this stream,
   the quadlet wins outright.
4. **NFS export `no_root_squash` scoped to the six PVE nodes, one dataset.**
   PVE writes vzdump archives as root; everything else on drone-04 keeps
   squash. The staging trio (192.168.42.31-33) is included because the
   staging cluster rehearses vzdump against this export. Documented; PBS
   off-site remains the real fix for hostile-PVE scenarios.
5. **Rehearsal is a hard gate for Phase 1.** The Phase 1 proposal will
   reference the rehearsal log (timings, byte counts, verification output).

## Risks / Trade-offs

- [drone-04 reboot drops NFS for the duration of nut install] → do it in a
  maintenance window; k8s pods using `/media` are unaffected in correctness
  (they retry), Degraded briefly at worst.
- [rpm-ostree layering surprises] → quadlet fallback documented in the role.
- [ACL PR merged with a too-broad grant] → additive-only review; policy
  workflow tests the grant by source/dst, so a fat-fingered `*` is caught in
  review, not discovered in production.
- [rehearsal snapshot on the live k8s node] → dataset is throwaway, created
  and destroyed within the change; no PVC, no workload, ~1 GiB max.

## Migration Plan

1. ACL PR (`tag:gha`), merge after `test` passes.
2. `apply.yml` + `drift.yml` + `ansible-ci` apply path; first run via
   workflow_dispatch with `--check`; observe; then allow `push`-triggered apply.
3. drone-04 datasets + export; verify from a non-cluster box that the export
   is refused (and from a mini at Phase 2, that it works).
4. nut staged; `dummy-ups` validated; `upsc` output captured for the record.
5. Dump rehearsal on the k8s node; record timings; destroy dry-run data.
6. Inventory facts for drone-04 recorded; tag Stage 1 complete; Phase 1
   (freeze & dump) becomes ready to propose.

Rollback: revert the ACL commit, `exportfs -ua` the pve export, destroy the
two datasets, remove nut packages, remove DryRun artifacts. Nothing else has
changed.

## Open Questions

- Which tag does drone-04 carry today (needed verbatim for the ACL grant)? —
  resolve in the first commit of this change via the console, not by guessing.
- Layer vs quadlet for nut — decide at implementation from what FCOS offers.
