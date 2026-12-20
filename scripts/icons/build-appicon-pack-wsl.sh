#!/bin/bash
# Build the Chips OS app-icon theme pack from the redrawn Smartisan icon set.
# Only sensible app icons are taken (skip 9.png, splash/launcher debris, framework resources),
# capped by file size so the pack stays installable.
set -eu
SRC="/mnt/f/smartisan duo/.work/ss-icons/icons/drawable"
STAGE=/home/duo/appicons-pack
OUT="/mnt/f/smartisan duo/.work/chips-os-appicons.zip"
MAX_KB="${1:-40}"

rm -rf "$STAGE"; mkdir -p "$STAGE"
n=0
for f in "$SRC"/*.png; do
  b=$(basename "$f")
  case "$b" in
    *.9.png) continue;;
    ic_launcher*) continue;;
    abc_*|btn_*|material_*|preference_*|notification_*) continue;;
  esac
  sz=$(( $(stat -c %s "$f") / 1024 ))
  [ "$sz" -le "$MAX_KB" ] || continue
  cp -f "$f" "$STAGE/$b"
  n=$((n+1))
done
echo "staged $n icons, $(du -sh "$STAGE" | cut -f1)"
cd "$STAGE"
rm -f "$OUT"
zip -q -r "$OUT" .
ls -la "$OUT"
sha256sum "$OUT"
echo ICONPACK_DONE
