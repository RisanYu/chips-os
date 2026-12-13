#!/bin/bash
# Generic watcher: emit when a WSL kernel build log reaches its DONE marker or the
# make process disappears.  usage: watch-kernel-build.sh <logpath> <label>
LOG="$1"; LABEL="${2:-kernel}"
cd "F:/smartisan duo/.work/android" || exit 1
for i in $(seq 1 80); do
  if grep -q "ANDROID_KERNEL_DONE" "$LOG" 2>/dev/null; then
    echo "${LABEL}_DONE $(grep -E '^KREL=|^[0-9a-f]{64}' "$LOG" | tr '\n' ' ')"
    exit 0
  fi
  alive=$(MSYS_NO_PATHCONV=1 wsl -e bash -lc 'pgrep -f "bzImage modules" | wc -l' | tr -d '\r\n')
  if [ "$alive" = "0" ] && ! grep -q "ANDROID_KERNEL_DONE" "$LOG" 2>/dev/null; then
    echo "${LABEL}_EXITED: $(tail -4 "$LOG" | tr '\n' ' ')"
    exit 0
  fi
  sleep 60
done
echo "${LABEL}_WATCH_TIMEOUT"
