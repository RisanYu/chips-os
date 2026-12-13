#!/bin/bash
# One watcher for both long jobs: emits a line when the M0 kernel build or the
# Waydroid rootfs download reaches a terminal state, then exits.
cd "F:/smartisan duo/.work/android" || exit 1
kdone=0
ddone=0
while [ $((kdone + ddone)) -lt 2 ]; do
  if [ $kdone -eq 0 ] && grep -q "ANDROID_KERNEL_DONE" kernel-build.log 2>/dev/null; then
    echo "KERNEL_DONE $(grep -E '^KREL=|^[0-9a-f]{64}' kernel-build.log | tr '\n' ' ')"
    kdone=1
  fi
  if [ $kdone -eq 1 ] && [ $ddone -eq 0 ]; then :; fi
  st=$(MSYS_NO_PATHCONV=1 wsl -e bash -lc 'systemctl is-active android-imgs 2>/dev/null' | tr -d '\r\n')
  if [ $ddone -eq 0 ] && { [ "$st" = "inactive" ] || [ "$st" = "failed" ] || [ "$st" = "unknown" ]; }; then
    sz=$(MSYS_NO_PATHCONV=1 wsl -e bash -lc 'ls -l /home/duo/android-images/*.zip 2>/dev/null | awk "{print \$5}" | tr "\n" ","')
    echo "DOWNLOAD_SETTLED state=$st sizes=$sz"
    ddone=1
  fi
  alive=$(MSYS_NO_PATHCONV=1 wsl -e bash -lc 'pgrep -f "bzImage modules" | wc -l' | tr -d '\r\n')
  if [ $kdone -eq 0 ] && [ "$alive" = "0" ] && ! grep -q "ANDROID_KERNEL_DONE" kernel-build.log 2>/dev/null; then
    echo "KERNEL_BUILD_EXITED: $(tail -4 kernel-build.log | tr '\n' ' ')"
    kdone=1
  fi
  sleep 90
done
echo WATCH_DONE
