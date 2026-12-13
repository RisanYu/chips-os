#!/bin/bash
# M1 install into the verification overlay (never stage16.raw itself):
#   1) copy the launcher into p6 (/system/bin/android_container)
#   2) create a raw ext4 disk that will hold the Android rootfs, visible to both
#      WSL (/mnt/f/...) and the Windows QEMU (F:/...)
set -e
OVR="/mnt/f/smartisan duo/.work/aesthetic/aesthetic-r8.qcow2"
BIN=/home/duo/android-build/android-container-ohos
MNT=/mnt/aesthetic-p6
DISK="/mnt/f/smartisan duo/.work/android/android-rootfs.img"
BACK_WSL="/mnt/f/smartisan duo/.work/stage16.raw"
BACK_WIN="F:/smartisan duo/.work/stage16.raw"

if [ ! -f "$BIN" ]; then echo "missing $BIN — run build-android-tools-wsl.sh first"; exit 1; fi

# --- rootfs disk (4 GB sparse ext4)
if [ ! -f "$DISK" ]; then
  echo "== creating $DISK (4 GB sparse ext4)"
  truncate -s 4G "$DISK"
  mkfs.ext4 -q -L android-rootfs "$DISK"
fi

# --- launcher into p6
qemu-img rebase -u -b "$BACK_WSL" -F raw "$OVR"
if pgrep -a qemu-nbd >/dev/null 2>&1; then sudo -n qemu-nbd --disconnect /dev/nbd0 || true; sleep 1; fi
sudo -n modprobe nbd max_part=16
sudo -n qemu-nbd --connect=/dev/nbd0 "$OVR"
for i in $(seq 1 20); do [ -b /dev/nbd0p6 ] && break; sleep 1; done
sudo -n mkdir -p "$MNT"
sudo -n mount /dev/nbd0p6 "$MNT"
sudo -n cp -f "$BIN" "$MNT/system/bin/android_container"
sudo -n chmod 755 "$MNT/system/bin/android_container"
ls -l "$MNT/system/bin/android_container"
sudo -n sync
sudo -n umount "$MNT"
sudo -n qemu-nbd --disconnect /dev/nbd0
qemu-img rebase -u -b "$BACK_WIN" -F raw "$OVR"
echo AC_INSTALL_DONE
