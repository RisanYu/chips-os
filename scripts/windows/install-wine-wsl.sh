#!/bin/bash
# Windows-app support, the feasible way: a Debian rootfs + Wine64 + Xvfb, run inside the
# same invisible container launcher we already verified for Android (android_container).
# NOT an NT kernel: Wine reimplements the Win32 API in user space; a real NT kernel would
# need a VM + a licensed Windows image, which is a different (heavier) product decision.
#
# Run AFTER debootstrap finished /home/duo/win-rootfs.
set -e
R=/home/duo/win-rootfs
[ -d "$R/bin" ] || { echo "rootfs not ready: $R"; exit 1; }

sudo -n cp /etc/resolv.conf "$R/etc/resolv.conf"
for m in dev proc sys; do
  mountpoint -q "$R/$m" || sudo -n mount --bind "/$m" "$R/$m"
done
mountpoint -q "$R/dev/pts" || sudo -n mount --bind /dev/pts "$R/dev/pts"

sudo -n chroot "$R" /bin/bash -c '
  set -e
  echo "deb https://mirrors.aliyun.com/debian bookworm main" > /etc/apt/sources.list
  apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends \
    wine64 xvfb x11-utils procps ca-certificates
  wine64 --version
'

echo "== headless Windows exe test (Wine built-in notepad under Xvfb)"
sudo -n chroot "$R" /bin/bash -c '
  export WINEPREFIX=/root/.wine WINEDEBUG=-all
  xvfb-run -a -s "-screen 0 1024x768x24" wine64 notepad &
  sleep 25
  pgrep -a notepad || pgrep -a wine || true
  ls /root/.wine 2>/dev/null | head -4
'
echo WINE_INSTALL_DONE
