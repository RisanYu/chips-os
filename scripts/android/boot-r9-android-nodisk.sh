#!/bin/bash
# Boot the verification overlay with the M0 (container) kernel and the Android rootfs disk
# attached, so M1 can be exercised on the fast WHPX VM instead of the TCG GPU VM.
#   usage: bash boot-r9-android.sh [bzImage-path]
cd "$(dirname "$0")"
QEMU="F:/smartisan duo/.work/qemu-win/qemu-system-x86_64.exe"
KERNEL="${1:-F:/smartisan duo/.work/android/bzImage-android}"
[ -f "$KERNEL" ] || { echo "no kernel at $KERNEL — copy /home/duo/r3-android/bzImage there first"; exit 1; }
"$QEMU" \
  -machine q35,accel=whpx:tcg -cpu max -smp 4 -m 4096 \
  -rtc base=localtime \
  -kernel "$KERNEL" \
  -initrd "F:/smartisan duo/.work/boot-r3/ramdisk.img" \
  -append "quiet console=tty0 console=ttyS0,115200n8 audit=0 hardware=adl.linux ohos.boot.sn=1a2b3c4d enforcing=0 i915.force_probe=* panic=30" \
  -drive "file=F:/smartisan duo/.work/aesthetic/aesthetic-r8.qcow2,if=none,id=hd,format=qcow2" \
  -device ich9-ahci,id=ahci \
  -device ide-hd,drive=hd,bus=ahci.0 \
  -drive "file=F:/smartisan duo/.work/android/android-rootfs.img,if=none,id=ard,format=raw" \
  -device virtio-blk-pci,drive=ard \
  -device virtio-vga,xres=1920,yres=1080 \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:5556-:5555 \
  -device virtio-net-pci,netdev=net0 \
  -device qemu-xhci -device usb-kbd -device usb-tablet,id=tab0 \
  -qmp tcp:127.0.0.1:4446,server=on,wait=off \
  -serial tcp:127.0.0.1:4456,server=on,wait=off \
  -monitor none -display none \
  > "F:/smartisan duo/.work/android/qemu-android-nodisk.log" 2>&1 &
echo "android trial qemu pid $! (QMP 4446, serial 4456, rootfs disk = /dev/vdb)"
