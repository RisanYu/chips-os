#!/bin/bash
# Make a Revolution III x86 image UEFI-bootable:
#   1) partition 1 (FAT, already holds \EFI\BOOT\BOOTX64.EFI = GRUB EFI) -> EFI System type GUID,
#      otherwise strict firmware (Dell/XPS) never scans it for the fallback path.
#   2) add console=ttyS0,115200n8 to the "OpenHarmony" entry so a UEFI boot is observable/debuggable
#      on serial like the -kernel test VMs, and give the menu a short timeout.
#   usage: bash apply-uefi-boot-wsl.sh <image-file>
set -eu
IMG="${1:?usage: apply-uefi-boot-wsl.sh <image-file>}"
sudo -n modprobe nbd max_part=16 2>/dev/null || true
sudo -n qemu-nbd -f raw -c /dev/nbd0 "$IMG"
trap 'sudo -n qemu-nbd -d /dev/nbd0 || true' EXIT
# nbd needs a moment before the GPT is readable, otherwise sgdisk hits EINVAL on the MBR
sleep 3
sudo -n blockdev --rereadpt /dev/nbd0 2>/dev/null || true
sleep 1

echo "== step 1: ESP type GUID =="
sudo -n sgdisk -i 1 /dev/nbd0 | grep -iE 'GUID code|type code' || true
sudo -n sgdisk -t 1:C12A7328-F81F-11D2-BA4B-00A0C93EC94D /dev/nbd0
sudo -n sgdisk -i 1 /dev/nbd0 | grep -iE 'GUID code|type code' || true

echo "== step 2: serial console in EFI grub entry =="
sudo -n mkdir -p /mnt/esp1
sudo -n mount /dev/nbd0p1 /mnt/esp1
CFG=/mnt/esp1/EFI/BOOT/GRUB.CFG
[ -f "$CFG.bak" ] || sudo -n cp "$CFG" "$CFG.bak"
sudo -n python3 - "$CFG" <<'PY'
import sys, re
p = sys.argv[1]
s = open(p, encoding='utf-8', errors='ignore').read()
orig = s
# add serial console to the OpenHarmony entry only (Recovery already has it)
s = s.replace(
    'linux /boot/bzImage quiet console=tty0 audit=0',
    'linux /boot/bzImage quiet console=tty0 console=ttyS0,115200n8 i8042.notimeout i8042.nomux i8042.reset audit=0')
if 'set timeout=' in s:
    s = re.sub(r'set timeout=\S+', 'set timeout=2', s, count=1)
else:
    s = s.replace('set menu_color_normal', 'set timeout=2\nset menu_color_normal', 1)
if 'set default=' not in s:
    s = s.replace('set timeout=2', 'set default=0\nset timeout=2', 1)
if s == orig:
    print('WARN: no change applied (pattern mismatch)')
open(p, 'w', encoding='utf-8').write(s)
print('cfg bytes', len(s))
PY
echo "-- patched entry --"
sudo -n grep -n -A2 'menuentry "OpenHarmony"' "$CFG" | head -12
sudo -n grep -n 'console=ttyS0' "$CFG"
sync
sudo -n umount /mnt/esp1
echo UEFI_BOOT_APPLIED
