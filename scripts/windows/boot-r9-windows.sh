#!/bin/bash
# Boot the verification overlay with the container-capable kernel (bzImage-bfs: binderfs + legacy)
# and the Debian+Wine rootfs image as /dev/vdb, to exercise Windows apps inside the OH guest.
# Ports: QMP 4446, serial 4456, ssh 5556.
QEMU="F:/smartisan duo/.work/qemu-win/qemu-system-x86_64.exe"
"$QEMU" \
  -machine q35,accel=whpx:tcg -cpu max -smp 4 -m 4096 \
  -rtc base=localtime \
  -kernel "F:/smartisan duo/.work/android/bzImage-bfs" \
  -initrd "F:/smartisan duo/.work/boot-r3/ramdisk.img" \
  -append "quiet console=tty0 console=ttyS0,115200n8 audit=0 hardware=adl.linux ohos.boot.sn=1a2b3c4d enforcing=0 i915.force_probe=* panic=30" \
  -drive "file=F:/smartisan duo/.work/aesthetic/aesthetic-r8.qcow2,if=none,id=hd,format=qcow2" \
  -device ich9-ahci,id=ahci \
  -device ide-hd,drive=hd,bus=ahci.0 \
  -drive "file=F:/smartisan duo/.work/android/windows-rootfs.img,if=none,id=wrd,format=raw" \
  -device virtio-blk-pci,drive=wrd \
  -device virtio-vga,xres=1920,yres=1080 \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:5556-:5555 \
  -device virtio-net-pci,netdev=net0 \
  -device qemu-xhci -device usb-kbd -device usb-tablet,id=tab0 \
  -qmp tcp:127.0.0.1:4446,server=on,wait=off \
  -serial tcp:127.0.0.1:4456,server=on,wait=off \
  -monitor none -display none \
  > "F:/smartisan duo/.work/android/qemu-windows.log" 2>&1 &
echo "windows-container qemu pid $! (QMP 4446, serial 4456, wine rootfs = /dev/vdb)"
