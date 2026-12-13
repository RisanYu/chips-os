#!/bin/bash
# Build the container launcher (host build for mechanics smoke test + OHOS build for the image)
# and run the smoke test against a synthetic rootfs, so M1 is validated before the Android
# rootfs download finishes.
set -e
SRC="/mnt/f/smartisan duo/.work/android"
OUT=/home/duo/android-build
mkdir -p "$OUT"

cat > "$OUT/test_init.c" <<'EOF'
#include <stdio.h>
#include <string.h>
#include <unistd.h>
int main(void) {
  FILE *f = fopen("/proc/self/uid_map", "r");
  char line[128] = {0};
  if (f) { if (fgets(line, sizeof(line), f)) {} fclose(f); }
  printf("AC_TEST pid=%d host=%s\n", (int)getpid(), "android");
  fflush(stdout);
  f = fopen("/proc/mounts", "r");
  char m[256];
  int shown = 0;
  while (f && fgets(m, sizeof(m), f) && shown < 12) {
    if (strstr(m, " /dev") || strstr(m, " /proc") || strstr(m, " /sys") || strstr(m, "binder")) {
      printf("AC_TEST mount %s", m);
      shown++;
    }
  }
  if (f) fclose(f);
  for (const char *d = 0; d < 1; d++) {}
  return 0;
}
EOF

echo "== host build"
gcc -O2 -static -o "$OUT/android-container-host" "$SRC/android_container.c"
gcc -O2 -static -o "$OUT/test-init" "$OUT/test_init.c"

echo "== synthetic rootfs smoke test"
R=/home/duo/android-build/rootfs-test
rm -rf "$R"; mkdir -p "$R/bin" "$R/proc" "$R/sys"
cp "$OUT/test-init" "$R/bin/init"
chmod +x "$R/bin/init"
"$OUT/android-container-host" "$R" -- /bin/init

echo "== OHOS target build (for the image)"
LLVM=/home/duo/smartisan-duo/.work/x86/prebuilts/clang/ohos/linux-x86_64/llvm/bin
SDK=/home/duo/smartisan-duo/.work/x86/prebuilts/ohos-sdk/linux/11/native
SYSROOT=$SDK/sysroot
if [ -x "$LLVM/clang" ]; then
  "$LLVM/clang" --target=x86_64-linux-ohos --sysroot="$SYSROOT" \
    -B"$SYSROOT/usr/lib/x86_64-linux-ohos" \
    -O2 -static -o "$OUT/android-container-ohos" "$SRC/android_container.c" 2>&1 | tail -5
  [ -f "$OUT/android-container-ohos" ] && file "$OUT/android-container-ohos" || echo "OHOS link failed"
fi
echo AC_TOOLS_DONE
