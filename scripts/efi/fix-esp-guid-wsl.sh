#!/bin/bash
# Mark partition 1 as an EFI System Partition so UEFI firmware scans it for
# \EFI\BOOT\BOOTX64.EFI. The Revolution III image already ships GRUB EFI there,
# but p1 carries the "Linux filesystem" type GUID, which firmware ignores.
#   usage: bash fix-esp-guid-wsl.sh <image-file> [partnr]
# Works on raw or qcow2 via qemu-nbd. Run from WSL.
set -eu
IMG="${1:?usage: fix-esp-guid-wsl.sh <image-file> [partnr]}"
PART="${2:-1}"
case "$IMG" in
  /mnt/*) PATH_IN_WSL="$IMG" ;;
  *)    PATH_IN_WSL="$IMG" ;;
esac
sudo -n modprobe nbd max_part=16 2>/dev/null || true
sudo -n qemu-nbd -f raw -c /dev/nbd0 "$PATH_IN_WSL"
trap 'sudo -n qemu-nbd -d /dev/nbd0 || true' EXIT
echo "before:"
sudo -n sgdisk -i "$PART" /dev/nbd0 | grep -iE 'GUID code|type code' || true
sudo -n sgdisk -t "${PART}:C12A7328-F81F-11D2-BA4B-00A0C93EC94D" /dev/nbd0
echo "after:"
sudo -n sgdisk -i "$PART" /dev/nbd0 | grep -iE 'GUID code|type code' || true
sync
echo ESP_TYPE_FIXED
