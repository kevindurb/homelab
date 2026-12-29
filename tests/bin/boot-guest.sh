#!/usr/bin/env bash
# Boot the guest image in QEMU and wait for SSH. CI entry point for every
# VM leg. Requires: qemu-system-x86, ovmf, cloud-image-utils, podman,
# sfdisk, mkfs.vfat, mkfs.ext4 (Ubuntu: qemu-system-x86, ovmf,
# cloud-image-utils, podman, fdisk, dosfstools, e2fsprogs).
#
# Usage: boot-guest.sh <leg-name>
# Writes state to /tmp/guest-ci-<leg>/ and appends GUEST_* vars to
# $GITHUB_ENV when set. On failure, dumps the serial log.
set -euo pipefail

LEG=${1:?leg name}
IMAGE=${GUEST_IMAGE:-ghcr.io/kevindurb/guest:latest}
WORK=/tmp/guest-ci-${LEG}
DISK="$WORK/disk.raw"
KEY="$WORK/testkey"
SSH_PORT=${SSH_PORT:-2222}
rm -rf "$WORK"
mkdir -p "$WORK"

ssh-keygen -t ed25519 -N '' -f "$KEY" -q

# --- build a raw disk: ESP + verity ext4 root-----------------------------
truncate -s 12G "$DISK"
LOOP=$(sudo losetup -fP --show "$DISK")
trap 'sudo umount /mnt/guest-ci /mnt/guest-ci/boot/efi 2>/dev/null; sudo losetup -d "$LOOP" 2>/dev/null || true' EXIT
printf 'label: gpt\nsize=1GiB, type=U\ntype=L\n' | sudo sfdisk "$LOOP"
sudo mkfs.vfat -F32 -n ESP "${LOOP}p1" >/dev/null
sudo mkfs.ext4 -q -F -O verity -L rootfs "${LOOP}p2"
sudo mkdir -p /mnt/guest-ci
sudo mount "${LOOP}p2" /mnt/guest-ci
sudo mkdir -p /mnt/guest-ci/boot/efi
sudo mount "${LOOP}p1" /mnt/guest-ci/boot/efi

# Install the image into the mounted target. The same key is also baked for
# root as a fallback; the test logs in as the cloud-init-created `ci` user,
# which is what proves the seed worked.
sudo podman run --rm --privileged --pid=host --net=host \
  -v /mnt/guest-ci:/sysroot:Z -v "$WORK":/data:Z "$IMAGE" \
  bootc install to-filesystem \
    --root-ssh-authorized-keys /data/testkey.pub \
    --karg console=ttyS0,115200 \
    /sysroot
sudo umount /mnt/guest-ci/boot/efi
sudo umount /mnt/guest-ci
sudo losetup -d "$LOOP"
trap - EXIT

# --- cloud-init seed -------------------------------------------------------
"$(dirname "$0")/mkseed.sh" "$WORK/seed.iso" "ci-$LEG" "$KEY.pub"

# --- boot ------------------------------------------------------------------
OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS=/usr/share/OVMF/OVMF_VARS_4M.fd
[ -f "$OVMF_CODE" ] || OVMF_CODE=/usr/share/OVMF/OVMF_CODE.fd
[ -f "$OVMF_VARS" ] || OVMF_VARS=/usr/share/OVMF/OVMF_VARS.fd
cp "$OVMF_VARS" "$WORK/OVMF_VARS.fd"

if [ -w /dev/kvm ]; then ACCEL="-accel kvm"; CPU=host; else ACCEL="-accel tcg"; CPU=qemu64; fi
sudo qemu-system-x86_64 -machine q35 $ACCEL -cpu "$CPU" -m 3072 -smp 2 \
  -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
  -drive if=pflash,format=raw,file="$WORK/OVMF_VARS.fd" \
  -drive if=virtio,format=raw,file="$DISK" \
  -drive if=virtio,format=raw,file="$WORK/seed.iso" \
  -netdev user,id=n0,hostfwd=tcp::${SSH_PORT}-:22 -device virtio-net-pci,netdev=n0 \
  -display none -serial file:"$WORK/serial.log" -daemonize -pidfile "$WORK/qemu.pid"
sudo chmod 0644 "$WORK/serial.log" || true

# --- wait for ssh -----------------------------------------------------------
for i in $(seq 1 90); do
  if ssh -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
       -o ConnectTimeout=3 -i "$KEY" -p "$SSH_PORT" ci@127.0.0.1 true 2>/dev/null; then
    echo "guest up after ${i} tries"
    if [ -n "${GITHUB_ENV:-}" ]; then
      {
        echo "GUEST_SSH_PORT=$SSH_PORT"
        echo "GUEST_SSH_KEY=$KEY"
        echo "GUEST_SERIAL_LOG=$WORK/serial.log"
        echo "GUEST_QEMU_PIDFILE=$WORK/qemu.pid"
      } >> "$GITHUB_ENV"
    fi
    exit 0
  fi
  sleep 5
done

echo "guest did not come up; serial log tail:" >&2
tail -200 "$WORK/serial.log" >&2 || sudo tail -200 "$WORK/serial.log" >&2 || true
exit 1
