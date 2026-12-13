#!/bin/bash
# G0: GPU-capable verification VM inside WSL (KVM + virgl).
# The Windows QEMU has no 3D, so any real GL measurement (desktop Mesa G1, container GPU M1/M2)
# happens here. Screenshots: with virtio-gpu-gl, QMP `screendump` may capture the scanout as
# black because the guest renders into host-side buffers — prefer in-guest capture, and keep the
# gtk window as the visual check.
set -e
BASE="/mnt/f/smartisan duo/.work"
IMG=/home/duo/android-gpu.qcow2
KERNEL=${1:-/home/duo/r3-hw/bzImage}      # pass /home/duo/r3-android/bzImage after M0
QMP=127.0.0.1:4466
SERIAL=127.0.0.1:4476

if [ ! -f "$IMG" ]; then
  qemu-img create -f qcow2 -b "$BASE/stage16.raw" -F raw "$IMG"
fi

if [ ! -e /dev/kvm ]; then
  echo "no /dev/kvm — enable nested virt (wsl --update + .wslconfig nestedVirtualization=true)"
fi

mkdir -p /home/duo/android-vm
setsid bash -c "qemu-system-x86_64 \
  -machine q35,accel=kvm -cpu host -smp 4 -m 4096 \
  -rtc base=localtime \
  -kernel '$KERNEL' \
  -initrd '$BASE/boot-r3/ramdisk.img' \
  -append 'quiet console=tty0 console=ttyS0,115200n8 audit=0 hardware=adl.linux ohos.boot.sn=1a2b3c4d enforcing=0 i915.force_probe=* panic=30' \
  -drive 'file=$IMG,if=none,id=hd,format=qcow2' -device ich9-ahci,id=ahci -device ide-hd,drive=hd,bus=ahci.0 \
  -vga none -device virtio-gpu-gl-pci,xres=1920,yres=1080 \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:5566-:5555 -device virtio-net-pci,netdev=net0 \
  -device qemu-xhci -device usb-kbd -device usb-tablet \
  -qmp tcp:$QMP,server=on,wait=off -serial tcp:$SERIAL,server=on,wait=off \
  -display egl-headless \
  > /home/duo/android-vm/qemu.log 2>&1" < /dev/null &
echo "android gpu vm starting; log /home/duo/android-vm/qemu.log; QMP $QMP serial $SERIAL"
