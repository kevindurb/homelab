# lab/ — local PVE-on-Lima playground

Three arm64 Proxmox VE 9 nodes (the `proxmox-ve` bootc image) running as
nested-virt Lima VMs on an Apple Silicon Mac. For **experimentation only**.
Not connected to the tailnet, the LAN, the k8s cluster, drone-04, or any
production anything. Everything here can be deleted and rebuilt at any time.

Fresh-rebuild verified 2026-12-30 on macOS 27.2 (M3 Max): all three nodes
boot to `limactl start`-ready on their own, `setup-cluster.sh` forms the
3-node `lab` cluster (quorate). Known-benign: `cloud-init status` reports
`error` because lima's `00-lima.boot.sh` exits 1 at the end of the per-boot
script — the guest agent is already installed and functional; ignore it.
One nested guest (`guest1`, Fedora 44 arm64, booted from
`ghcr.io/kevindurb/guest`), cloud-init networking, outbound NAT, SSH from
the host. Guest VM config notes are at the bottom.

## Isolation

- Lima user-v2 network (`192.168.104.0/24`), NAT'd to the internet via macOS.
  VMs can reach each other and the internet; the LAN cannot reach them.
- Web UIs are forwarded to the host only: node 1 → <http://localhost:8001>,
  2 → 8002, 3 → 8003.
- No tailnet enrollment, no NFS exports, no writes outside this directory.

## Layout

- `build-nodes.sh` — pulls the published `proxmox-ve` image, installs raw disks via
  `bootc install to-disk` inside podman (needs `podman machine`, running),
  writes `generated/lab-pve-N.yaml`. No custom image: nodes are installed
  straight from `ghcr.io/kevindurb/proxmox-ve` (sudo included; hostname and
  networking come from lima's cloud-init cidata — nodes come up as
  `lima-lab-pve-N` with a DHCP default route via the user-v2 network). The
  image also ships `pve-hostname-hosts.service`, which maps the hostname to
  the DHCP-assigned address in `/etc/hosts` before `pve-cluster.service`
  starts — without it pmxcfs refuses to boot on a seedless DHCP node and
  the whole boot stalls (no `lima-ssh-ready`, `limactl start` hangs).
- `generated/` — lima yaml per node (gitignored, regenerate via build-nodes.sh)
- `setup-cluster.sh` — post-boot: /etc/hosts, root SSH seeding (root keypairs +
  cross-node authorized_keys so `pvecm add --use_ssh` can push config),
  `pvecm create`/`add`.
- `.gitignore` covers `images/` and `generated/` — those hold disk images.

## Build & boot

```console
$ podman machine start                   # needed for the build only
$ ./build-nodes.sh                       # build + install 3 disks (~15 min)
$ limactl start ./generated/lab-pve-1.yaml   # same for 2 and 3
$ ./setup-cluster.sh                     # hosts + pvecm create/add
```

Wipe and redo: `limactl delete lab-pve-1 lab-pve-2 lab-pve-3`,
`rm -rf images generated`, rerun from `./build-nodes.sh`.

## Access

- UIs: <http://localhost:8001..8003> (root; set the password with
  `limactl shell lab-pve-1 -- sudo passwd root`)
- Shell: `limactl shell lab-pve-N` (passwordless sudo)
- SSH between nodes (root) works out of the box after setup-cluster.sh.

## Guest notes (what worked)

- Storage: root fs is tiny — give the node more room with a new partition
  (`sgdisk -e`, `sgdisk -n 0:0:0 -t 0:8300 -c 0:pve-data`, mkfs.ext4, mount at
  `/mnt/pve-data`, `pvesm add dir pve-local --path /mnt/pve-data --content images,...`).
- Guest image boots with `--bootloader grub` (Fedora bootc layout; `systemd`
  fails with missing EFI binaries). Example flow: build `guest.qcow2/raw` via
  `bootc install to-disk` in the podman machine, `scp` to the node, then
  `qm create … --bios ovmf --machine virt --scsihw virtio-scsi-pci`, attach
  disk + `qm set --boot order=scsi0`. arm64 only.
- Cloud-init from PVE (`--ide2` does NOT work — no IDE bus on aarch64 virt;
  use `--scsi1 <storage>:cloudinit` instead) drives hostname/IP/keys.
- Guest NAT: node needs `net.ipv4.ip_forward=1` + masquerade on `eth0` for
  `vmbr0`'s subnet; persist via sysctl.d + a oneshot unit running nft.
- Podman's local store can end up with a missing blob after a pull (a blob
  referenced by the arm64 manifest absent from the store). Workaround:
  `skopeo copy --override-os linux --override-arch arm64 \
  docker://ghcr.io/kevindurb/proxmox-ve:latest oci:images/proxmox-ve.oci:arm64`,
  then `OCI_DIR=images/proxmox-ve.oci ./build-nodes.sh` — installs from the
  OCI layout instead of podman's store, bypassing podman storage entirely.
  (Needed skopeo v2 registries.conf.)
- Root fs of guests/nodes is composefs (read-only); cloud-init's
  package-upgrade and resize steps fail benignly by design.
- Guest root authorized_keys: pass `--sshkeys` (or cloud-init) with your
  public key; PVE cloud-init drives network/users from NoCloud.
