#!/bin/bash
# UEFI (OVMF) A/B verification for the Revolution III x86 image.
#   phase "before": p1 type GUID = Linux filesystem  -> firmware must NOT find an ESP
#   then scripts/efi/fix-esp-guid-wsl.sh flips p1 to EFI System
#   phase "after":  firmware loads \EFI\BOOT\BOOTX64.EFI (GRUB EFI) -> kernel -> OH init
# Usage: bash verify-uefi-boot.sh [before|after] [seconds]
cd "$(dirname "$0")/../.."
# Windows QEMU cannot open MSYS-style /f/... paths, so prefer the drive-letter form.
ROOT="$(pwd -W 2>/dev/null || pwd)"
QEMU="$ROOT/.work/qemu-win/qemu-system-x86_64.exe"
QIMG="$ROOT/.work/qemu-win/qemu-img.exe"
BASE="$ROOT/.work/stage16.raw"
IMG="$ROOT/.work/efi/efi-test.qcow2"
BIOS="$ROOT/.work/qemu-win/share/edk2-x86_64-code.fd"
VARS="$ROOT/.work/efi/ovmf-vars.fd"
# QEMU ships only an i386 vars template at the matching 540672-byte size; reuse it.
[ -f "$VARS" ] || cp "$ROOT/.work/qemu-win/share/edk2-i386-vars.fd" "$VARS"
PHASE="${1:-before}"
SEC="${2:-70}"
SER="$ROOT/.work/efi/serial-$PHASE.log"

if [ "$PHASE" = "before" ]; then
  rm -f "$IMG"
  "$QIMG" create -f qcow2 -b "$BASE" -F raw "$IMG" >/dev/null
fi

"$QEMU" -machine q35,accel=whpx:tcg -cpu max -smp 4 -m 4096 -rtc base=localtime \
  -drive "file=$IMG,if=none,id=hd,format=qcow2" -device ich9-ahci,id=ahci -device ide-hd,drive=hd,bus=ahci.0 \
  -drive "if=pflash,unit=0,file=$BIOS,readonly=on" \
  -drive "if=pflash,unit=1,file=$VARS" \
  -device virtio-vga,xres=1920,yres=1080 \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -device qemu-xhci -device usb-kbd -device usb-tablet \
  -qmp tcp:127.0.0.1:4496,server=on,wait=off -monitor none -display none \
  -serial "file:$SER" > "$ROOT/.work/efi/qemu-$PHASE.log" 2>&1 &
PID=$!
echo "$PHASE qemu pid $PID, serial $SER (${SEC}s)"
sleep "$SEC"
python "$ROOT/.work/efi/qmpquit.py" 4496
sleep 3
kill -TERM $PID 2>/dev/null; wait $PID 2>/dev/null
echo "== serial tail =="
tail -c 700 "$SER" 2>/dev/null | tr -d '\r'
echo
echo "== markers =="
for m in "UEFI Interactive Shell" "No bootable" "GRUB loading" "Booting Revolution" "Linux version" "init: " "boot.completed"; do
  n=$(grep -c "$m" "$SER" 2>/dev/null)
  echo "$m = $n"
done
