#!/bin/bash
# Freeze the Debian+Wine rootfs (verified headless with notepad under Xvfb) into a
# raw ext4 disk image the OH guest can mount and hand to android-container-host.
#
#   host: chroot /home/duo/win-rootfs  (debootstrap bookworm + wine64 xvfb)
#   out:  /mnt/f/smartisan duo/.work/android/windows-rootfs.img  (ext4, label win-rootfs)
#
# /init inside the rootfs is the container entry: bring up Xvfb with -fbdir so the
# screen is also written to /tmp/xvfb/Xvfb_screen0 (XWD) for evidence, then run wine.
set -e
R=/home/duo/win-rootfs
DISK="/mnt/f/smartisan duo/.work/android/windows-rootfs.img"

# stop test processes by exact comm (never -f: this script's args contain wine paths)
for n in notepad.exe winedevice.exe wineserver64 Xvfb; do sudo -n pkill -9 -x "$n" 2>/dev/null || true; done
sleep 1
for m in proc sys dev/pts dev; do sudo -n umount "$R/$m" 2>/dev/null || true; done

# container entry script
sudo -n tee "$R/init" >/dev/null <<'EOF'
#!/bin/bash
export PATH=/usr/lib/wine:/usr/sbin:/usr/bin:/sbin:/bin
export WINEPREFIX=/root/.wine WINEDEBUG=-all WINEDLLPATH=/usr/lib/x86_64-linux-gnu/wine
export DISPLAY=:99 TMPDIR=/tmp HOME=/root
# the launcher intentionally leaves standard /dev nodes to Android init; create ours here
for n in "null 1 3" "zero 1 5" "random 1 8" "urandom 1 9" "full 1 7" "console 5 1" "tty 5 0"; do
  set -- $n
  [ -e /dev/$1 ] || mknod /dev/$1 c $2 $3
done
chmod 666 /dev/null /dev/zero /dev/random /dev/urandom /dev/full /dev/tty 2>/dev/null
mkdir -p /tmp/xvfb
Xvfb :99 -screen 0 1024x768x24 -fbdir /tmp/xvfb >/tmp/xvfb.log 2>&1 &
sleep 2
exec /usr/lib/wine/wine64 "${WINAPP:-notepad}"
EOF
sudo -n chmod 755 "$R/init"

sudo -n chroot "$R" /bin/bash -c '
  apt-get clean
  rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*.deb /tmp/* 2>/dev/null || true
  rm -rf /usr/share/doc/* /usr/share/man/* /usr/share/info/* 2>/dev/null || true
'

SIZE_M=$(sudo -n du -sm "$R" | cut -f1)
IMG_M=$(( SIZE_M + 512 ))
echo "rootfs ${SIZE_M} MB -> image ${IMG_M} MB"
mkdir -p "$(dirname "$DISK")"
rm -f "$DISK"
dd if=/dev/zero of="$DISK" bs=1M count="$IMG_M" status=none
sudo -n mkfs.ext4 -q -L win-rootfs -d "$R" "$DISK"
echo WINE_IMAGE_DONE
ls -la "$DISK"
