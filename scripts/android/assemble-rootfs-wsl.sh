#!/bin/bash
# Assemble the Android rootfs from the downloaded Waydroid x86_64 images:
#   waydroid-system-x86_64.zip -> system.img (sparse ext4)  -> rootfs/system
#   waydroid-vendor-x86_64.zip -> vendor.img (sparse ext4)  -> rootfs/vendor
# Output: /home/duo/android-rootfs  (plus a tar-free layout the launcher can pivot into)
# Idempotent: re-running re-extracts only what is missing.
set -e
IM=/home/duo/android-images
R=/home/duo/android-rootfs
mkdir -p "$R" "$IM/unz"

have() { command -v "$1" >/dev/null 2>&1; }
if ! have simg2img; then
  echo "installing android-sdk-libsparse-utils (simg2img)..."
  sudo -n apt-get install -y android-sdk-libsparse-utils >/dev/null 2>&1 || \
    sudo -n apt-get install -y simg2img >/dev/null 2>&1 || \
    echo "WARN: no simg2img — will try direct loop mount of the .img instead"
fi

for pair in "waydroid-system-x86_64.zip:system" "waydroid-vendor-x86_64.zip:vendor"; do
  z="$IM/${pair%%:*}"; part="${pair##*:}"
  [ -f "$z" ] || { echo "MISSING $z"; continue; }
  if [ ! -f "$IM/unz/$part.img" ]; then
    echo "== extracting $part.img from $z"
    ( cd "$IM/unz" && unzip -o -q "$z" "*.img" && for f in *.img; do
        case "$part" in system) [ -f "$f" ] && [ -z "${f##*system*}" ] && mv -f "$f" system.img;; esac
        case "$part" in vendor) [ -f "$f" ] && [ -z "${f##*vendor*}" ] && mv -f "$f" vendor.img;; esac
      done )
  fi
  img="$IM/unz/$part.img"
  [ -f "$img" ] || { echo "MISSING $img after unzip"; continue; }

  raw="$IM/unz/$part.raw"
  if [ ! -f "$raw" ]; then
    if have simg2img && simg2img "$img" "$raw" 2>/dev/null; then
      echo "== $part: sparse -> raw ($raw)"
    else
      cp "$img" "$raw"; echo "== $part: assumed already raw"
    fi
  fi

  mnt="$IM/mnt-$part"; mkdir -p "$mnt"
  if ! mountpoint -q "$mnt"; then
    sudo -n mount -o loop,ro "$raw" "$mnt"
  fi
  dst="$R/$part"
  if [ ! -d "$dst" ] || [ -z "$(ls -A "$dst" 2>/dev/null)" ]; then
    echo "== copying $part rootfs tree (this takes a few minutes)"
    sudo -n mkdir -p "$dst"
    sudo -n rsync -a "$mnt/" "$dst/" || sudo -n cp -a "$mnt/." "$dst/"
  fi
  sudo -n umount "$mnt" || true
done

# container-side mount points Android init expects
for d in data tmp storage dev proc sys var run; do sudo -n mkdir -p "$R/$d"; done
sudo -n chown -R root:root "$R"
echo "rootfs size:"; du -sh "$R" 2>/dev/null | tail -1
ls "$R" | tr "\n" " "; echo
echo ASSEMBLE_DONE
