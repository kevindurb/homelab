# Migrating from k3s to Proxmox VE

Replaces the current Kubernetes cluster (3x EliteDesk minis as workers, 3x
Mac minis as control plane, drone-04 as storage/NFS) with three Proxmox VE
nodes on the minis, running everything else as guests. drone-04 stays
as the NAS. The old k8s repo is archived; this repo is the successor.

Guest OS decision (2026-12): service guests boot the `ghcr.io/kevindurb/guest`
Fedora-bootc image (see `kevindurb/bootc` change `guest-image`) — each guest
is a VM booted from that image, configured by this repo's Ansible. HAOS
remains a VM appliance. LXC is no longer used for guests.

Status per phase is tracked in §7.

## Stage model — read this first

**Stage 0 contacts no host. Not SSH, not API, not read-only, not "just this
once". If it opens a connection to any machine, it is not Stage 0.**

1. **Stage 0 — `stage-0-bootstrap`**: repo, CI, docs, vault wiring. Hermetic:
   everything is verified by lint and syntax checks only.
2. **Stage 1 — `stage-1-drone04`**: first contact, drone-04 only, additive
   changes only (ACL, `apply.yml`/`drift.yml`, datasets, nfs export, rehearsal).
3. **Stage 2 — `stage-2-staging-cluster`**: build the whole thing once on a
   scratch PVE cluster (`stage-pve-01/02/03`, 192.168.42.31-33) made from the
   retired Haswell desktops. Empty/synthetic data, `staging-` hostnames on the
   shared tailnet. k8s untouched; downtime has not started.
4. **Phases 1–4** (§4): freeze & dump → rebuild the PVE cluster from the
   staging-proven playbooks → inject data → soak & clean up. Downtime starts
   at Phase 1 and shrinks to the cutover itself.

The full plan is §4; the stage rule above is the one invariant everything
else hangs off.


## 1. Target architecture

```
pve-01 (PVE node, 192.168.42.21)       pve-02 (PVE node, 192.168.42.22)
├── svc-core        VM  (pocket-id,      ├── haos        VM (HAOS qcow2)
│    smtp-relay)                         │    Zigbee dongle USB passthrough
├── svc-apps        VM                  │    HA add-ons: mosquitto,
│    homer, golink, linkding,          │    zigbee2mqtt, tailscale
│    miniflux, mealie, calibre(-web),  │    media        VM
│    kiwix, dufs, syncthing, romm,     │    jellyfin (VAAPI, /dev/dri),
│    scrypted                           │    navidrome, audiobookshelf
├── svc-monitoring  VM                  ├── omada (VM, host network, static LAN IP)
│    prometheus, grafana,
│    alertmanager, gatus

pve-03 (PVE node, 192.168.42.23)
├── immich          VM    (postgres + redis + machine-learning)
└── svc-arr         VM    (sonarr, radarr, prowlarr, bazarr,
                           qbittorrent, seerr)

drone-04 (unchanged role): Fedora CoreOS, bare metal
  rust pool, /media NFS export, sanoid, makemkv + handbrake-transcode
  quadlets + systemd timers, nut + nut_exporter (UPS USB),
  rust/backups/pve (vzdump target, NFS-exported to prod + staging nodes),
  rust/pre-pve      (one-shot pre-migration cutover dump)
```

A staging replica of this layout exists as `stage-pve-01/02/03` on
192.168.42.31-33 (see Stage 2 in §4). It runs the same playbooks with
`staging-`-prefixed guest names on the shared tailnet and carries no real
data.

Notes:

- **No HA, by design.** No shared storage, no fencing, no pvesr. A lost node
  is restored from the last vzdump; a whole-cluster loss restores from
  `rust/pre-pve` until that's deleted post-soak, then from vzdump archives.
- **No Kubernetes anywhere.** All guests get systemd + quadlets; config comes
  from this repo via Ansible. Quadlets run rootless as the unprivileged
  `core` user (uid/gid 1000, matching the NFS export's ownership); the
  system instance carries no app units. See the `rootless-quadlets` change.
- **Guest type:** one bootc VM per guest for everything, including HAOS
  (which stays an HAOS appliance image). Guests boot
  `ghcr.io/kevindurb/guest` (fedora-bootc + tailscale + podman + cloud-init);
  PVE clones the image per guest and cloud-init provides identity (hostname,
  SSH key). No LXCs anywhere; Ansible configures, never installs packages
  (the image owns packages).
- **Jellyfin** keeps hardware transcode via `/dev/dri` passed through to the
  media VM (same Vega 11 as today, no other passthrough gymnastics).
- **Monitoring** replaces the old kube-prometheus stack: node_exporter on all
  four machines, scraped by in-guest prometheus; alertmanager → smtp-relay
  (svc-core) → email. healthchecks.io (hosted) is reached directly from each
  guest/host via a systemd timer ping; the self-hosted healthchecks instance
  is gone.
- **UPS**: nut runs on drone-04 (UPS USB moves there), exposing nut
  metrics to prometheus via nut_exporter.


### Service discovery: Tailscale Services

Every app is a Tailscale Service: `<app>.beaver-cloud.ts.net`, HTTPS on 443
(or raw TCP for smtp-relay and syncthing-sync). No port numbers anywhere,
same DNS shape as the old k8s ingress. Each guest enrolls with a category
tag (`tag:idp` / `tag:apps` / `tag:media` / `tag:monitoring` / `tag:infra`)
and advertises its services with `tailscale serve --service=svc:<name>`.

Services are defined in the admin console (Services page); the tailnet
policy (`tailscale/policy.hujson`) auto-approves guest tags and grants
access (app users → app services, media users → media services, etc.).
Defining a service = one console action; grants flow through normal PRs.
Service → host mapping:

| Service | Host | Local port | Tag |
|---|---|---|---|
| `idp` | svc-core | 1411 | `tag:idp` |
| `smtp-relay` | svc-core | 25 (tcp) | `tag:idp` |
| `grafana` `prometheus` `alertmanager` `gatus` | svc-monitoring | 3000/9090/9093/8080 | `tag:monitoring` |
| `jellyfin` `navidrome` `audiobookshelf` | media | 8096/4533/13378 | `tag:media` |
| `sonarr` `radarr` `prowlarr` `bazarr` `qbittorrent` `seerr` | svc-arr | 8989/7878/9696/6767/8080/5055 | `tag:apps` |
| `immich` | immich | 2283 | `tag:media` |
| `homer` `golink` `linkding` `miniflux` `mealie` `calibre-web` `calibre` `kiwix` `dufs` `syncthing` `romm` `scrypted` | svc-apps | 8081/8082/9090/8080/9000/8083/8086/8084/5000/8384/8085/11080 | `tag:apps` |
| `syncthing-sync` | svc-apps | 22000 (tcp) | `tag:apps` |

Monitoring services (`grafana`, `prometheus`, `alertmanager`, `gatus`)
are reachable only by `group:admins` via policy — no app-user grant covers
`tag:monitoring`. The service definition itself doesn't gate anything;
grants do.

## 2. Storage and backups

- PVE nodes boot the `proxmox-ve` bootc image (`kevindurb/bootc`, published
  to `ghcr.io/kevindurb/proxmox-ve`): composefs root capped (~150 GiB) on
  each NVMe, **not** ZFS root. The remainder of the NVMe is the `local-zfs`
  pool for guest zvols. ZFS ARC capped at ~4 GiB
  (`/etc/modprobe.d/zfs.conf`); KSM disabled (`ksmtuned` off). Nodes are
  upgraded by rebuilding the image and `bootc upgrade`, never by apt; both
  staging and prod nodes follow this. Ansible owns `/etc` only.
- Per-guest disks: `local-zfs` zvols; media files live on drone-04's rust pool
  (`/media`, NFS) and are *not* copied — paths stay identical.
- **Pre-migration dump (one-shot):** quiesce apps → `zfs snapshot -r
  k8s/volumes` on each mini → `zfs send | ssh drone-04 zfs recv rust/pre-pve/<node>/...`
  → verify by mounting a snapshot clone read-only on drone-04 and spot-checking
  per-app data (a table here, config files there; count files per PVC namespace).
  This is the point-of-no-return gate: nothing gets wiped before this verifies.
- **Steady state:** nightly vzdump over NFS to `rust/backups/pve`
  (`--mode snapshot`; stop-mode fallback for HAOS if guest-agent misbehaves).
  Retention: daily×7, weekly×4, monthly×3. Alert on backup failure. The
  staging cluster runs the same job against the same export for as long as
  it exists — a rehearsal of the job and restore path, not a second backup.
- **Immich**: vzdump of the VM is crash-consistent (WAL replay covers it);
  add a `pg_dump` sidecar into rust for a logical second copy. Immich's media
  library (`/media/immich`, ~318 GiB) is *not* backed up anywhere today and
  doesn't change.
- **Off-site (future):** Proxmox Backup Server at a friend's house. Not
  scheduled yet. vzdump-to-rust is the only backup until then; rust is a
  single point of failure for everything.
- After a 4-week soak with no restores needed, `rust/pre-pve` is destroyed.

## 3. GitOps / CI design

Everything is applied by GitHub Actions; nothing is edited on the hosts.

```
.github/workflows/
  policy.yml   PR: gitops-acl-action `test`   ; push to main: `apply`
  lint.yml     ansible-lint + yamllint + ansible-playbook --syntax-check
  apply.yml    PR: tailscale join → `ansible-playbook --check --diff`
               push to main: tailscale join → full apply (concurrency-limited)
  test.yml     PR + main + weekly: converge playbooks in molecule/podman
               against ghcr.io/kevindurb/guest (systemd container with the
               ostree units masked), assert units render and the second
               converge is idempotent; node roles are render-checked
  drift.yml    weekly `--check --diff`; opens/updates an issue on any drift
```

- Runner: GitHub-hosted, joins the tailnet as an ephemeral node via
  `tailscale/github-action` (OIDC federation, `tag:gha`). No static keys or
  SSH private keys in GitHub. SSH access to hosts is Tailscale SSH, ACLed to
  `tag:gha` → PVE hosts + guests on tcp/22 only.
- Staging is applied **manually** from a workstation against
  `inventory/staging` (`staging-` hostnames, 192.168.42.31-33). CI targets
  production only. One playbook tree serves both; environments differ only
  via inventory/group_vars, never via conditionals inside roles.
- Secrets: `ANSIBLE_VAULT_PASSWORD` is the only GitHub secret. App secrets
  live in ansible-vault in this repo (option to switch to bws-at-apply-time
  later).
- Scope discipline: **CI applies configuration to existing machines only.**
  Creating/destroying PVE guests is a manual `workflow_dispatch` or local
  run — never automatic on merge.
- Merge policy: PRs run policy-test + lint + check; on this (free, private)
  repo there is **no enforced branch protection** (requires Pro), so the gate
  is self-discipline plus a red CI — never merge with red checks. (If the repo
  ever moves to a Team/Pro org, require the checks for real.)
- `ansible-playbook --check` is advisory, not a gate: some tasks can't check;
  failures there block-only if they actually fail, not on spurious "changed".
- The tailnet policy is **only** edited in git after migration (console edits
  are overwritten by the next apply). The 2026-12-28 manual console edits must
  be folded into the imported `tailscale/policy.hujson` before first apply.

## 4. Migration phases

### Stage 0 — `stage-0-bootstrap` (contacts no machine at all)

Hard rule: **nothing in Stage 0 opens an SSH/API connection to any host.**
Scope is repo, CI definition, docs. Zero connection attempts, not even
read-only ones.

- [x] `kevindurb/homelab` created (this repo)
- [x] Import live tailnet policy → `tailscale/policy.hujson` (2026-12-28)
- [x] Create Tailscale federated identity (policy_file scope) + GitHub
      `TS_OAUTH_ID` / `TS_AUDIENCE` / `TS_TAILNET` secrets; policy apply via CI
- [x] Ansible skeleton: inventory, `ansible.cfg`, `roles/common`; lint CI only
- [x] `ANSIBLE_VAULT_PASSWORD` secret + placeholder vault file
- [x] MIGRATION.md + README document the stage boundary

### Stage 1 — `stage-1-drone04` (first contact, drone-04 only, additive only)

First stage that talks to a live host — and only drone-04. No k8s object is
read differently, let alone modified, except one throwaway zvol used to
rehearse the Phase 1 dump procedure.

- [ ] ACL PR: additive `tag:gha` + SSH grant to drone-04's tag (no removals)
- [ ] `apply.yml` + `drift.yml`; first run via `workflow_dispatch` + `--check`
- [ ] drone-04: datasets `rust/backups/pve`, `rust/pre-pve`; NFS export of
      `rust/backups/pve` to the minis and the staging nodes
      (192.168.42.21-23, 192.168.42.31-33); nut + nut_exporter staged via
      `dummy-ups` validation (NOT activated; UPS stays on drone-03)
- [ ] Throwaway-dataset rehearsal: snapshot → send → recv → read-only verify
- [ ] Inventory facts for drone-04 recorded

### Stage 2 — `stage-2-staging-cluster` (staging PVE, k8s untouched)

The pre-November drone-01/02/03 — three Haswell desktops (i5-4590,
16/24/16 GiB DDR3, 480 GB Team NVMe each, SATA SSDs unused for the pool) —
become a scratch cluster: **`stage-pve-01/02/03`, 192.168.42.31-33**.
Installed from the `proxmox-ve` bootc image (composefs root on the NVMe,
`local-zfs` pool on the remainder), 3-node pvecm, no shared storage, no HA —
the same recipe as production, built from the same playbooks. Guests run
under `staging-` hostnames on the shared tailnet with **empty/synthetic
data only**.

Everything Phases 2–3 will do on the minis is executed here first:

- [ ] Build + publish `ghcr.io/kevindurb/proxmox-ve`; install the three
      Haswells from a bootc-generic ISO (no baked identity; per-node
      NoCloud seed — hostname, `/etc/hosts` line, root SSH key, static
      `vmbr0` — attached from first power-on); composefs root capped,
      `local-zfs` on the remainder; ARC cap; KSM off; Secure Boot off
- [ ] `pvecm` 3-node quorum; no shared storage, no HA
- [ ] Repo parameterized: `inventory/staging` + `inventory/production`;
      host identity from inventory/group_vars, never role conditionals
- [ ] All Phase-3 guests built from the prod playbooks, `staging-` prefixed,
      validated against the Phase 3 checklist (responds, pocket-id auth,
      metrics in grafana, vzdump succeeds)
- [ ] Nightly vzdump on staging → `rust/backups/pve`; one test restore into
      staging; backup-failure alert exercised once
- [ ] Runs as long as needed; the green checklist gates the cutover proposal

**No real data ever lands on staging.** The real-data path is proven by the
Stage 1 rehearsal and the `rust/pre-pve` dumps, not by staging. Full
detail: openspec change `stage-2-staging-cluster`. Cutover rebuilds prod
from these playbooks — never a staging→prod image restore.

### Phase 1 — freeze & dump (downtime begins)

Stage 2 must be green first; after it is, downtime is measured in hours,
not weeks.

- [ ] Scale all k8s apps to zero; confirm no writes
- [ ] Per mini: `zfs snapshot -r k8s/volumes`; `zfs send` each stream to
      `rust/pre-pve/<node>/`
- [ ] Verify: mount snapshot clones read-only on drone-04; spot-check every
      former PVC namespace (postgres tables, config files, file counts)
- [ ] Save list of what was running (argocd app list) for cross-check later

### Phase 2 — build the cluster (downtime continues)

A re-execution of the Stage 2 procedure on the minis — every step already
ran on staging. Expect differences only where hardware differs (GPU, NIC
enumeration), not in the playbooks.

- [ ] Wipe drone-01/02/03; install from the same `proxmox-ve` bootc image
      and ISO + seed procedure proven on staging; hostnames `pve-01..03`,
      static IPs 192.168.42.21–23 (carried by the per-node seeds, no DHCP
      reservations); Secure Boot stays off
- [ ] UPS cutover: move the USB from drone-03 to drone-04, switch `nut`
      from `dummy-ups` to the live driver, verify `upsc`, then delete the
      k8s `nut` deployment
- [ ] `modprobe.d` ARC cap; disable KSM; create `local-zfs` conventions
- [ ] `pvecm create/add` → 3-node quorum; no shared storage; no HA
- [ ] On drone-04: wire vzdump NFS target on PVE (datacenter storage),
      nightly job, retention above; failure → email via smtp-relay (once
      svc-core exists, wire real alerting)
- [ ] Export/record: rust NFS mount for `/media` ready for guests

### Phase 3 — guests (restore order)
Each guest: `bootc install` the `ghcr.io/kevindurb/guest` image to a fresh
VM disk (or clone a template VM) → cloud-init seed (hostname, SSH key) →
boot → Ansible from this repo (tailscale services + quadlets + config) →
restore data → vzdump baseline. Guest OS and packages come from the image;
Ansible owns configuration only.
This is the same procedure Stage 2 validated, run with production data:
payloads come from the `rust/pre-pve` dumps; staging carried empty or
synthetic data only.

1. `svc-core` (pocket-id, smtp-relay) — everything else OIDC-logs-in later
2. `svc-monitoring` (prometheus, grafana, alertmanager, gatus)
3. `haos` (HAOS image, dongle passthrough, addons: mosquitto, zigbee2mqtt,
   tailscale)
4. `media` (jellyfin + `/dev/dri`, navidrome, audiobookshelf)
5. `svc-arr` (sonarr, radarr, prowlarr, bazarr, qbittorrent, seerr)
6. `immich` (postgres restore from dump or SQL dump; media path
   `/media/immich` unchanged)
7. `svc-apps` (homer, golink, linkding, miniflux, mealie, calibre(-web),
   kiwix, dufs, syncthing, romm, scrypted)
8. `omada` (TP-Link controller; fixed LAN IP; adoption target for APs)
9. `drone-04` quadlets: makemkv, transcode timers

Validation per guest: service responds on its tailnet name, auth works via
pocket-id, logs clean, metrics present in grafana, vzdump of the guest
succeeds.

### Phase 4 — soak & clean up
- [ ] 1–2 week soak; keep `rust/pre-pve`
- [ ] Repoint anything still referencing old names (DNS is already
      tailnet-based; ACLs carry over with new tags)
- [ ] Wipe `rust/pre-pve` after soak
- [ ] Remove k3s remnants from drone-04 (agent, configs, `/var/lib/rancher`);
      keep NAS/NFS/sanoid untouched
- [ ] Unimatrix Mac minis: powered off, shelved (or re-purpose — TBD)
- [ ] Archive `kevindurb/k8s` on GitHub (read-only, no delete)
- [ ] `kevindurb/infra` stays archived as-is (reference only)
- [ ] Decommission the 5 in-flight OpenSpec changes in the old repo
      (add-volsync-backups, migrate-secrets-to-bitwarden, deploy-arr-suite,
      add-obsidian-livesync, configure-node-ntp-pool) — they die with the
      archive; the secret-management decision moves to vault-or-bws above

## 5. Explicitly abandoned

- Kubernetes, Argo CD, k3s — entire control plane, KubeVirt (idle), all
  operators, zrepl mesh (superseded by vzdump + one-shot cutover dump)
- The 5 OpenSpec changes listed above (see Phase 4)
- SealedSecrets / BSM operator / in-cluster secrets machinery — secrets now
  live in ansible-vault (or bws at apply time)
- `kevindurb/infra` as a live repo (already archived; tailnet policy moves
  here)

## 6. Open decisions

- Off-site backups (PBS at a friend's house): deferred, not scheduled.
  Until then rust is the only backup copy.
- ansible-vault vs bws at apply time: **decided — ansible-vault**, with
  `ANSIBLE_VAULT_PASSWORD` as the only GitHub secret.
- `omada` node placement (pve-02 assumed; any node works).
- Immich restore mechanics: VM restore vs fresh install + pg_dump restore —
  decide at restore time based on VM backup fidelity test.
- Unimatrix minis: shelve vs partial reuse (e.g., as an off-site PBS box is
  *not* preferred — see above; PBS lives at a friend's).
- Hostnames: **decided — `pve-01..03`** (staging twins `stage-pve-01..03`
  @ 192.168.42.31-33). Supersedes the earlier "keep drone-01..03" call;
  tailnet-stable service names carry over, node names change.
- Tailnet for staging: **decided — same tailnet, `staging-` hostname
  prefix**; no second tailnet, no ACL fork.
- Staging data: **decided — empty/synthetic only.** Real data moves only
  via `rust/pre-pve` at cutover.
- Staging lifespan: **decided — indefinite.** Retirement of the Haswells
  after cutover is deferred, not decided.
- Cutover mechanics: **decided — wipe minis, rebuild from the staging-proven
  playbooks, inject dumps from `rust/pre-pve`.** No staging→prod image or
  vzdump restore.
- Node OS: **decided — `proxmox-ve` bootc image** (`kevindurb/bootc`,
  `ghcr.io/kevindurb/proxmox-ve`) instead of the PVE ISO + apt. Composefs
  root capped on the NVMe; `local-zfs` pool on the remainder holds guest
  zvols; no ZFS root. Upgrades are image rebuild → `bootc upgrade`, one
  node at a time, staging first; `bootc rollback` is the hypervisor-only
  escape hatch. Install via bootc-generic ISO (`just build-image` in
  kevindurb/bootc; no user blueprint — identity comes from per-node
  NoCloud seeds). Accepted risks stay from
  the image README (unstable base, trixie PVE skew, unsigned kernel,
  rollback scope). Open sub-points: NVMe root size at install time
  (~150 GiB default); whether image rebuilds stay manual or move into
  kevindurb/bootc CI before cutover.

## 7. Status

- Stage 0 (`stage-0-bootstrap` change): implemented, in review (repo + lint CI only; vault secret pending)
- `ci-tested-playbooks` change: in progress — full Phase 3 playbook tree written,
  plus `test.yml` (boots `ghcr.io/kevindurb/guest` per matrix leg, converges,
  asserts, idempotence gate). Blocked on Stage 1 merge order indirectly; CI
  becomes a merge gate once the guest image publishes
- Stage 1 (`stage-1-drone04` change): in progress
- Stage 2 (`stage-2-staging-cluster` change): proposed 2026-12-28; blocked on Stage 1. Node OS is the `proxmox-ve` bootc image, not the PVE ISO (see §2/§6); no hardware yet — tasks stay unchecked until the Haswells are available
- Phases 1–4: not started; Phase 1 begins only after Stage 2 is green


