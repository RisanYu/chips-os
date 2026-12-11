#!/system/bin/sh
# Coldplug for the x86 image: OpenHarmony has no udev, so kernel modules are matched by hand.
# Each present device exposes a modalias under /sys; hw-modalias.map (generated from modules.alias
# at image build time) maps it to a module, and modules.dep supplies the load order.
KVER=$(uname -r)
MODDIR=/vendor/lib/modules/$KVER
DEP="$MODDIR/modules.dep"
ALIAS_MAP=/vendor/bin/hw-modalias.map
EXTRA=/vendor/etc/hw-extra-modules
LOG=/data/local/tmp/hw-coldplug.log

exec >"$LOG" 2>&1
echo "coldplug start $(date) kernel $KVER"
if [ ! -f "$DEP" ] || [ ! -f "$ALIAS_MAP" ]; then
  echo "missing modules.dep or alias map"
  exit 0
fi
. "$ALIAS_MAP"

loaded() {
  grep -q "^$1 " /proc/modules
}

# $1: path relative to MODDIR, e.g. kernel/drivers/gpu/drm/amdgpu/amdgpu.ko
load_one() {
  path="$1"
  base=$(basename "$path")
  name=$(echo "$base" | sed 's/\.ko\(\.[a-z]*\)\{0,1\}$//')
  loaded "$name" && return 0
  line=$(grep -m1 "^$path:" "$DEP")
  [ -n "$line" ] || return 1
  deps=${line#*:}
  for dep in $deps; do
    load_one "$dep"
  done
  if insmod "$MODDIR/$path"; then
    echo "loaded $base"
  else
    echo "FAILED $base"
  fi
}

if [ -f "$EXTRA" ]; then
  while read -r mod; do
    [ -n "$mod" ] || continue
    line=$(grep -m1 "/${mod}.ko" "$DEP")
    [ -n "$line" ] && load_one "${line%%:*}"
  done < "$EXTRA"
fi

round=0
while [ "$round" -lt 4 ]; do
  round=$((round + 1))
  before=$(wc -l < /proc/modules)
  find /sys/devices -name modalias 2>/dev/null | while read -r f; do
    m=$(cat "$f" 2>/dev/null)
    [ -n "$m" ] || continue
    mod=$(hw_alias_module "$m")
    [ -n "$mod" ] || continue
    mod=$(echo "$mod" | tr '_' '-')
    line=$(grep -m1 "/$mod\.ko" "$DEP")
    [ -n "$line" ] || continue
    load_one "${line%%:*}"
  done
  after=$(wc -l < /proc/modules)
  echo "round $round: $before -> $after modules"
  [ "$after" -gt "$before" ] || break
  sleep 1
done
echo "coldplug done: $(wc -l < /proc/modules) modules"
