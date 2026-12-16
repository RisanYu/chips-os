#!/bin/bash
# Headless proof that the Debian rootfs runs a Windows PE binary via Wine64 + Xvfb.
# Debian's wine64 package ships the loader at /usr/lib/wine/wine64 and needs
# WINEDLLPATH pointed at the i386-free x86_64 runtime dir; xvfb-run also needs
# xauth (not installed), so we drive Xvfb directly on :99.
R=/home/duo/win-rootfs
for m in dev proc sys; do
  mountpoint -q "$R/$m" || sudo -n mount --bind "/$m" "$R/$m"
done
sudo -n chroot "$R" /bin/bash -c '
  export WINEPREFIX=/root/.wine WINEDEBUG=-all
  export WINEDLLPATH=/usr/lib/x86_64-linux-gnu/wine
  export DISPLAY=:99
  pkill -x Xvfb 2>/dev/null || true
  (Xvfb :99 -screen 0 1024x768x24 > /tmp/xvfb.log 2>&1 &)
  sleep 2
  (/usr/lib/wine/wine64 notepad > /tmp/wn.log 2>&1 &)
  sleep 40
  echo "== processes"
  ps -eo pid,comm,args | grep -E "wine|notepad|Xvfb" | grep -v grep | cut -c1-90 | head -10
  echo "== prefix"
  ls /root/.wine 2>/dev/null
  echo "== notepad log"
  tail -n 6 /tmp/wn.log
  echo "== xwininfo"
  DISPLAY=:99 xwininfo -root -tree 2>/dev/null | grep -iE "notepad|wine" | head -5
'
echo WINE_TEST_DONE
