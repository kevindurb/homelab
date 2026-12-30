## 1. bootc repo (separate repo: ~/projects/bootc)

- [x] 1.1 Add `sudo` to `containers/proxmox-ve/Containerfile`. Pushed as 5413c75.
- [x] 1.2 Diagnose fresh-boot hang: pmxcfs refuses to start (hostname not resolvable to a non-loopback address) → `multi-user.target` never completes → `cloud-final` never runs → `/run/lima-ssh-ready` never written → `limactl start` times out at "user session is ready for ssh". Fixed with `pve-hostname-hosts.service` (runs before `pve-cluster.service`, maps hostname to primary global IPv4, idempotent, `# pve-hostname-hosts` marker). Pushed as af1b250.
- [x] 1.3 Fix broken sed address in the unit script (GNU sed rejects `\#…#` as an address) — commit cd62691. Verified live on node 1: unit ran, `/etc/hosts` gained the mapping, `pve-cluster`/`pve-sdn-commit`/`pve-firewall-commit`/`pveproxy` all active, `multi-user.target` active, `/run/lima-ssh-ready` present.
- [x] 1.4 CI published the fixed image (manifest signed; verified by rebuild + boot).

## 2. homelab repo

- [x] 2.1 Delete `lab/nodes/Containerfile`.
- [x] 2.2 Update `lab/build-nodes.sh`: drop the overlay build; raw disks installed straight from the published image; added `OCI_DIR` escape hatch for the podman-store missing-blob failure (verified working).
- [x] 2.3 Update `lab/README.md`: no overlay in Layout; hostname is `lima-<instance>`; routing via lima DHCP/cloud-init; `pve-hostname-hosts.service` + root-key seeding documented; podman-store workaround documented; verification note refreshed.
- [x] 2.4 `lab/setup-cluster.sh`: seed root keypairs on all nodes and authorize joiners in node 1's `/etc/pve/priv/authorized_keys` so `pvecm add --use_ssh` works non-interactively (verified: 3-node quorate cluster forms after this fix).

## 3. Rebuild and verify (clean slate)

- [x] 3.1 First rebuild (af1b250 image): nodes booted but `limactl start` hung — root-caused to the sed bug; fixed in cd62691. Disks deleted.
- [x] 3.2 Rebuilt from the fixed image (OCI layout): all 3 disks installed; `limactl start` returns cleanly on all three nodes.
- [x] 3.3 Verified on each node: hostname `lima-lab-pve-N`; `ip route` shows DHCP default via 192.168.104.2; `sudo -n true` ok; `pve-cluster` active; `/run/lima-ssh-ready` present; `cloud-init` "error" is only lima's benign `00-lima.boot.sh` exit 1.
- [x] 3.4 `./lab/setup-cluster.sh` → quorate 3-node cluster (`pvecm status`: 3 votes, 3 members).

## 4. Housekeeping

- [ ] 4.1 Commit homelab changes; note the cross-repo dependency (bootc 5413c75, af1b250, cd62691) in the commit message.
- [ ] 4.2 Rollback path documented in design.md (revert homelab commit; rebuild from previous image).
