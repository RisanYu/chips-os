#!/system/bin/sh
# Restore the launcher HAP backed up by install.sh (newest backup wins).
set -e
TARGET=/system/app/com.ohos.launcher/Launcher.hap
BAKDIR=/data/launcher-backup

LATEST=$(ls -1t "$BAKDIR" 2>/dev/null | head -1)
[ -n "$LATEST" ] || { echo "FAIL: no backup in $BAKDIR"; exit 1; }
echo "restoring $BAKDIR/$LATEST"

mount -o remount,rw /system 2>/dev/null || {
  DEV=$(grep ' /system ' /proc/mounts | awk '{print $1}' | head -1)
  mount -o remount,rw "$DEV" /system
}
cp "$BAKDIR/$LATEST" "$TARGET"
chmod 644 "$TARGET"
sync
echo "rolled back. now run:  reboot"
