#!/bin/bash
# Build a fresh UEFI-bootable deliverable image:
#   stage16.raw -> copy -> hardware enablement (kernel 6.6.22 + modules + firmware + coldplug)
#              -> current launcher HAP -> EFI fixes (ESP type GUID + serial console)
#              -> split into <=2 GiB parts with checksums.
# Run from WSL. Output: /home/duo/rev3-uefi.img and /mnt/f/.../release-uefi/*.part*
# Run from WSL. Output: /home/duo/rev3-uefi.img and /mnt/f/.../release-uefi/*.part*
#   usage: bash build-uefi-image-wsl.sh [resume]   # resume keeps the already-hw-patched image
set -eu
REPO="/mnt/f/smartisan duo"
IMG=/home/duo/rev3-uefi.img
HAP="$REPO/.work/aesthetic/Launcher-r8.hap"
OUT="$REPO/.work/release-uefi"

if [ "${1:-}" = "resume" ] && [ -f "$IMG" ]; then
  echo "== 1-2 skipped (resume; image already has kernel/modules/firmware) =="
else
  echo "== 1. copy base image =="
  rm -f "$IMG"
  cp "$REPO/.work/stage16.raw" "$IMG"
  sync
  sha256sum "$IMG" | cut -c1-64

  echo "== 2. hardware enablement overlay =="
  bash "$REPO/scripts/apply-hw-overlay-wsl.sh" "$IMG"
fi

echo "== 3. launcher HAP =="
sudo -n modprobe nbd max_part=16 2>/dev/null || true
sudo -n qemu-nbd -f raw -c /dev/nbd1 "$IMG"
sleep 3
for i in $(seq 1 20); do [ -b /dev/nbd1p6 ] && break; sleep 1; done
sudo -n mkdir -p /mnt/rev3-p6
sudo -n mount /dev/nbd1p6 /mnt/rev3-p6
sudo -n cp -f "$HAP" /mnt/rev3-p6/system/app/com.ohos.launcher/Launcher.hap
sudo -n chmod 644 /mnt/rev3-p6/system/app/com.ohos.launcher/Launcher.hap
sudo -n sha256sum /mnt/rev3-p6/system/app/com.ohos.launcher/Launcher.hap
sudo -n umount /mnt/rev3-p6
sudo -n qemu-nbd -d /dev/nbd1
sync

echo "== 4. EFI boot fixes =="
bash "$REPO/scripts/efi/apply-uefi-boot-wsl.sh" "$IMG"

echo "== 5. verify =="
sudo -n qemu-nbd -f raw -c /dev/nbd1 "$IMG"
sleep 3
sudo -n sgdisk -p /dev/nbd1 | sed -n '1,14p'
sudo -n mkdir -p /mnt/rev3-esp
sudo -n mount /dev/nbd1p1 /mnt/rev3-esp
sudo -n ls -la /mnt/rev3-esp/EFI/BOOT
sudo -n grep -c 'console=ttyS0' /mnt/rev3-esp/EFI/BOOT/GRUB.CFG
sudo -n umount /mnt/rev3-esp
sudo -n qemu-nbd -d /dev/nbd1

echo "== 6. publish artifacts =="
mkdir -p "$OUT"
cp -f "$IMG" "$OUT/rev3-uefi-x86_64.img"
cd "$OUT"
sha256sum rev3-uefi-x86_64.img | sed 's|  .*|  rev3-uefi-x86_64.img|' > SHA256SUMS.txt
rm -f rev3-uefi-x86_64.img.part*
split -b 1800m -d -a 1 rev3-uefi-x86_64.img rev3-uefi-x86_64.img.part
sha256sum rev3-uefi-x86_64.img.part* >> SHA256SUMS.txt
ls -la "$OUT"
echo UEFI_IMAGE_BUILD_DONE
