# lab/ — local PVE-on-Lima playground

Three arm64 Proxmox VE 9 nodes (the `proxmox-ve` bootc image) running as
nested-virt Lima VMs on an Apple Silicon Mac. For **experimentation only**.
Not connected to the tailnet, the LAN, the k8s cluster, drone-04, or any
production anything. Everything here can be deleted and rebuilt at any time.

Verified working 2026-12-30 on macOS 27.2 (M3 Max): 3-node cluster `lab`
(quorate) and one nested guest (`guest1`, Fedora 44 arm64, booted from
`ghcr.io/kevindurb/guest`), cloud-init networking, outbound NAT, SSH from
the host. Guest VM config notes are at the bottom.

## Isolation

- Lima user-v2 network (`192.168.104.0/24`), NAT'd to the internet via macOS.
  VMs can reach each other and the internet; the LAN cannot reach them.
- Web UIs are forwarded to the host only: node 1 → <http://localhost:8001>,
  2 → 8002, 3 → 8003.
- No tailnet enrollment, no NFS exports, no writes outside this directory.

## Layout

- `nodes/Containerfile` — per-node overlay on top of the `proxmox-ve` image:
  unique hostname before first boot (PVE derives cluster identity from the
  hostname), `cloud-init` (REQUIRED — lima's boot handshake runs through
  cloud-init; without it limactl never sees the guest as "running"), and the
  routing fix below.
- `build-nodes.sh` — builds overlays, sparse-installs raw disks via
  `bootc install to-disk` inside podman (needs `podman machine`, running),
  writes `generated/lab-pve-N.yaml`.
- `generated/` — lima yaml per node (gitignored, regenerate via build-nodes.sh)
- `setup-cluster.sh` — post-boot: /etc/hosts, root SSH seeding, `pvecm create`/`add`.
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
- Podman's local store can end up with a missing blob after an interrupted
  pull (a blob referenced by the arm64 manifest absent from the store).
  Workaround: `skopeo copy --override-os linux --override-arch arm64
  docker://<img> oci:./img.oci:arm64` and install from the OCI layout —
  bypasses podman storage entirely. (Needed skopeo v2 registries.conf.)
- Root fs of guests/nodes is composefs (read-only); cloud-init's
  package-upgrade and resize steps fail benignly by design.
- Guest root authorized_keys: pass `--sshkeys` (or cloud-init) with your
  public key; PVE cloud-init drives network/users from NoCloud.
