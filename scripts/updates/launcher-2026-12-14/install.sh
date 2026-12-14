#!/system/bin/sh
# Revolution III · launcher-only incremental update (x86 image v0.3.0)
# Replaces /system/app/com.ohos.launcher/Launcher.hap. Does not touch /data, the kernel,
# modules or firmware. Run as root on the device (serial console, hdc shell, or adb).
set -e

TARGET=/system/app/com.ohos.launcher/Launcher.hap
NEW=${1:-/data/Launcher.hap}
EXPECT=75dd4e0898e7f4c7bab478770712943eb740ea4c895f305db4507eef9cbee4cc
BAKDIR=/data/launcher-backup

[ -f "$NEW" ] || { echo "FAIL: $NEW not found (copy the HAP there first)"; exit 1; }
[ -f "$TARGET" ] || { echo "FAIL: $TARGET not found — is this the Revolution III x86 image?"; exit 1; }

if command -v sha256sum >/dev/null 2>&1; then
  GOT=$(sha256sum "$NEW" | awk '{print $1}')
  if [ "$GOT" != "$EXPECT" ]; then
    echo "FAIL: sha256 mismatch"
    echo "  got      $GOT"
    echo "  expected $EXPECT"
    exit 1
  fi
  echo "sha256 ok: $GOT"
else
  echo "WARN: no sha256sum on this shell, skipping integrity check"
fi

DEV=$(grep ' /system ' /proc/mounts | awk '{print $1}' | head -1)
echo "system partition: ${DEV:-unknown}"
mount -o remount,rw /system 2>/dev/null || mount -o remount,rw "$DEV" /system || {
  echo "FAIL: could not remount /system read-write."
  echo "      If the whole root is read-only, boot with 'androidboot.force_normal_boot=0' or"
  echo "      check that the kernel cmdline has 'enforcing=0'."
  exit 1
}

mkdir -p "$BAKDIR"
STAMP=$(date +%Y%m%d-%H%M%S)
cp "$TARGET" "$BAKDIR/Launcher.hap.$STAMP"
echo "backup: $BAKDIR/Launcher.hap.$STAMP"

cp "$NEW" "$TARGET"
chmod 644 "$TARGET"
sync
echo "installed. now run:  reboot"
