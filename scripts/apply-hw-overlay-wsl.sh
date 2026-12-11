#!/bin/bash
# Build the Revolution III x86 hardware-enablement overlay (modules, firmware, coldplug loader) inside WSL.
#   apply-hw-overlay-wsl.sh stage        -> assembles /home/duo/r3-hw-stage/root and a tarball
#                                          (.work/qemu-x86/r3-hw.tar.gz) for in-guest trial installs
#   apply-hw-overlay-wsl.sh <image.img>  -> writes the overlay into the image: kernel on the ESP,
#                                          modules/firmware/coldplug under /vendor, /lib/{modules,firmware} symlinks
set -euo pipefail
REPO="/mnt/f/smartisan duo"
HW=/home/duo/r3-hw
FW=/home/duo/linux-firmware
STAGE=/home/duo/r3-hw-stage

FW_ITEMS=(
  WHENCE LICENSE LICEN[CS]E.*
  regulatory.db regulatory.db.p7s
  i915 amdgpu radeon nouveau
  nvidia/gm10x nvidia/gm20x nvidia/gp10x nvidia/gp102 nvidia/gv100 nvidia/tu10x nvidia/tu102
  'intel/ibt-*' intel/sof intel/sof-tplg
  'iwlwifi-*.ucode'
  ath10k ath11k/QCA6390 ath11k/WCN6855 ath9k_htc 'ath3k-*.fw' ar3k 'ar7010*.fw' 'ar9170*.fw' 'carl9170*.fw' 'htc_7010*.fw' 'htc_9271*.fw'
  rtw88 rtw89 rtlwifi rtl_bt rtl_nic
  mt76 mt7650.bin mt7662.bin mt7662u.bin mt7610.bin mt76x0.bin mt76x2.bin mt7925
  brcm qca mediatek mrvl ti-connectivity zd1211
  rt2561.bin rt2561s.bin rt2661.bin rt3070.bin rt3071.bin rt3090.bin rt3290.bin rt3370.bin rt73.bin
  rtl8192eufw.bin rtl8192cufw.bin rtl8188eufw.bin rtl8712u.bin
)

KVER=$(ls "$HW/lib/modules" | head -1)
[ -d "$HW/lib/modules/$KVER" ] || { echo "no staged modules"; exit 1; }
[ -f "$HW/lib/modules/$KVER/modules.dep" ] || { echo "modules.dep missing"; exit 1; }

echo "== staging"
rm -rf "$STAGE"
ROOT="$STAGE/root"
mkdir -p "$ROOT/vendor/lib/modules" "$ROOT/vendor/firmware" "$ROOT/vendor/bin" "$ROOT/vendor/etc/init"
cp -a "$HW/lib/modules/$KVER" "$ROOT/vendor/lib/modules/"
(
  cd "$FW"
  for item in "${FW_ITEMS[@]}"; do
    for path in $item; do
      if [ -e "$path" ]; then cp -a --parents "$path" "$ROOT/vendor/firmware/"; fi
    done
  done
)
cp "$REPO/scripts/hw/hw-coldplug.sh" "$ROOT/vendor/bin/hw-coldplug.sh"
chmod 755 "$ROOT/vendor/bin/hw-coldplug.sh"
cp "$REPO/scripts/hw/hw-coldplug.cfg" "$ROOT/vendor/etc/init/hw-coldplug.cfg"

python3 - "$HW/lib/modules/$KVER" "$ROOT/vendor/bin/hw-modalias.map" <<'PY'
import sys
moddir, out = sys.argv[1], sys.argv[2]
def esc(pattern):
    res = []
    for ch in pattern:
        if ch.isalnum() or ch in '*?[]-:_,.+@=':
            res.append(ch)
        else:
            res.append('\\' + ch)
    return ''.join(res)
lines = ['# Generated from modules.alias by scripts/apply-hw-overlay-wsl.sh; shell glob patterns.', 'hw_alias_module() {', 'case "$1" in']
count = 0
for line in open(f'{moddir}/modules.alias'):
    parts = line.split()
    if len(parts) >= 3 and parts[0] == 'alias':
        lines.append(f"{esc(parts[1])}) echo {' '.join(parts[2:])} ;;")
        count += 1
lines += ['esac', '}']
open(out, 'w').write('\n'.join(lines) + '\n')
print('alias entries:', count)
PY

echo "modules: $(find "$ROOT/vendor/lib/modules" -name '*.ko*' | wc -l), firmware: $(du -sh "$ROOT/vendor/firmware" | cut -f1), total: $(du -sh "$ROOT" | cut -f1)"
[ -s "$ROOT/vendor/firmware/i915" ] || true
if [ ! -d "$ROOT/vendor/firmware/i915" ]; then echo "WARNING: no i915 firmware staged (firmware source incomplete?)"; fi

if [ "${1:-stage}" = "stage" ]; then
  echo "== tarball"
  rm -f "$STAGE/r3-hw.tar.gz"
  tar -C "$ROOT" -czf "$STAGE/r3-hw.tar.gz" vendor
  cp "$STAGE/r3-hw.tar.gz" "$REPO/.work/qemu-x86/r3-hw.tar.gz"
  ls -la "$REPO/.work/qemu-x86/r3-hw.tar.gz" | awk '{print $5, $9}'
  echo HW_STAGE_DONE
  exit 0
fi

IMG="${1:?usage: apply-hw-overlay-wsl.sh stage | <image> [--no-kernel]}"
if [ -n "$(sudo -n losetup -j "$IMG")" ]; then
  echo "IMAGE_BUSY"
  exit 1
fi
L=$(sudo -n losetup -f --show -P "$IMG")
cleanup() {
  sync
  for m in /mnt/hw1 /mnt/hw6 /mnt/hw7; do sudo -n umount "$m" 2>/dev/null || true; done
  sudo -n losetup -d "$L" 2>/dev/null || true
}
trap cleanup EXIT
sudo -n mkdir -p /mnt/hw1 /mnt/hw6 /mnt/hw7
sudo -n mount "${L}p1" /mnt/hw1
sudo -n mount "${L}p6" /mnt/hw6
sudo -n mount "${L}p7" /mnt/hw7

if [ "${2:-kernel}" = "kernel" ]; then
  echo "== kernel"
  sudo -n cp /mnt/hw1/boot/bzImage "$HW/bzImage.prev"
  sudo -n cp "$HW/bzImage" /mnt/hw1/boot/bzImage
fi

echo "== vendor"
sudo -n rm -rf /mnt/hw7/lib/modules /mnt/hw7/firmware
sudo -n mkdir -p /mnt/hw7/lib/modules /mnt/hw7/bin /mnt/hw7/etc
sudo -n cp -a "$ROOT/vendor/lib/modules/." /mnt/hw7/lib/modules/
sudo -n cp -a "$ROOT/vendor/firmware" /mnt/hw7/
sudo -n cp -a "$ROOT/vendor/bin/hw-coldplug.sh" "$ROOT/vendor/bin/hw-modalias.map" /mnt/hw7/bin/
sudo -n chown -R 0:0 /mnt/hw7/lib/modules /mnt/hw7/firmware /mnt/hw7/bin/hw-coldplug.sh /mnt/hw7/bin/hw-modalias.map

echo "== init service (JSON config imported by /system/etc/init.cfg)"
sudo -n cp -a "$ROOT/vendor/etc/init/hw-coldplug.cfg" /mnt/hw7/etc/init.hw.cfg
sudo -n chown 0:0 /mnt/hw7/etc/init.hw.cfg
sudo -n python3 "$REPO/scripts/hw/init_import.py" /mnt/hw6/system/etc/init.cfg

sync
df -h /mnt/hw1 /mnt/hw6 /mnt/hw7 | awk '{print $1, $4, $5, $6}'
echo HW_OVERLAY_DONE
