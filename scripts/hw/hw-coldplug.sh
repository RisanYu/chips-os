#!/system/bin/sh
# Coldplug for the x86 image: OpenHarmony has no udev, so kernel modules are matched by hand.
# Each present device exposes a modalias under /sys; hw-modalias.map (generated from modules.alias
# at image build time) maps it to a module, and modules.dep supplies dependencies.
# Pure shell on purpose: the guest toybox grep/tr are unreliable on this image.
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

# Prefer the firmware bundled in /vendor for every request made from here on.
# Early built-in drivers keep using the initramfs copy of /lib/firmware.
if [ -w /sys/module/firmware_class/parameters/path ]; then
  echo /vendor/firmware > /sys/module/firmware_class/parameters/path
  echo "firmware path: $(cat /sys/module/firmware_class/parameters/path)"
fi

loaded() {
  case "$MODULES" in
    *"$1 "*) return 0 ;;
  esac
  return 1
}

dep_line() {
  local line
  while IFS= read -r line; do
    case "$line" in
      "$1":*) echo "${line#*:}"; return 0 ;;
    esac
  done < "$DEP"
  return 1
}

find_file() {
  local line
  while IFS= read -r line; do
    case "$line" in
      *"/$1.ko":*) echo "${line%%:*}"; return 0 ;;
    esac
  done < "$DEP"
  return 1
}

load_one() {
  local path="$1" base name deps dep
  base=${path##*/}
  name=${base%.ko}
  loaded "$name" && return 0
  deps=$(dep_line "$path") || return 1
  for dep in $deps; do
    load_one "$dep"
  done
  if insmod "$MODDIR/$path"; then
    echo "loaded $base"
    MODULES=$(cat /proc/modules)
  else
    echo "FAILED $base"
  fi
}

load_module() {
  local file
  file=$(find_file "$1") || return 1
  load_one "$file"
}

if [ -f "$EXTRA" ]; then
  while IFS= read -r mod; do
    [ -n "$mod" ] || continue
    load_module "$mod"
  done < "$EXTRA"
fi

round=0
while [ "$round" -lt 4 ]; do
  round=$((round + 1))
  before=$(cat /proc/modules | wc -l)
  find /sys/devices -name modalias 2>/dev/null | while IFS= read -r f; do
    m=$(cat "$f" 2>/dev/null)
    [ -n "$m" ] || continue
    mod=$(hw_alias_module "$m")
    [ -n "$mod" ] || continue
    mod=${mod//_/-}
    load_module "$mod"
  done
  after=$(cat /proc/modules | wc -l)
  echo "round $round: $before -> $after modules"
  [ "$after" -gt "$before" ] || break
  sleep 1
done
echo "coldplug done: $(cat /proc/modules | wc -l) modules"