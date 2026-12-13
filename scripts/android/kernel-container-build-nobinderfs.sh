#!/bin/bash
# M0: rebuild the x86 kernel with the Android-container fragment merged on top of the
# hardware-enabled .config, then stage bzImage + modules under /home/duo/r3-android.
# Reversible: the running image keeps its current kernel until apply-android-overlay.sh
# writes the new bzImage into a verification overlay (never stage16.raw).
set -e
SRC=/home/duo/smartisan-duo/.work/x86/kernel/linux/linux-5.10
FRAG=/home/duo/rev3-android-nobinderfs.fragment.config
OUT=/home/duo/r3-android-nb
export PATH=/home/duo/smartisan-duo/.work/x86/prebuilts/clang/ohos/linux-x86_64/llvm/bin:$PATH
sed "s/^CONFIG_ANDROID_BINDERFS=y/# CONFIG_ANDROID_BINDERFS is not set/" "/mnt/f/smartisan duo/scripts/kernel-android-container.fragment.config" > "$FRAG"
cd "$SRC"

if [ ! -f .config.pre-android ]; then
  sudo -n cp -p .config .config.pre-android
fi

echo "== merging container fragment"
sudo -n cp -p .config.pre-android .config
sudo -n scripts/kconfig/merge_config.sh -m .config "$FRAG"
sudo -n env PATH="$PATH" make ARCH=x86_64 LLVM=1 LLVM_IAS=1 olddefconfig
for opt in CONFIG_USER_NS CONFIG_FHANDLE CONFIG_CGROUP_PIDS CONFIG_CGROUP_DEVICE \
           CONFIG_OVERLAY_FS; do
  grep -q "^${opt}=y" .config || { echo "MISSING $opt after olddefconfig"; exit 1; }
done
echo "== fragment verified"

echo "== building bzImage + modules"
sudo -n env PATH="$PATH" make ARCH=x86_64 LLVM=1 LLVM_IAS=1 -j8 bzImage modules
KREL=$(make -s ARCH=x86_64 LLVM=1 LLVM_IAS=1 kernelrelease)
rm -rf "$OUT"; mkdir -p "$OUT"
sudo -n env PATH="$PATH" make ARCH=x86_64 LLVM=1 LLVM_IAS=1 modules_install \
  INSTALL_MOD_PATH="$OUT" INSTALL_MOD_STRIP=1
cp arch/x86/boot/bzImage "$OUT/bzImage"
sudo -n chown -R duo:duo "$OUT"
sha256sum "$OUT/bzImage"
echo "KREL=$KREL"
echo ANDROID_KERNEL_DONE
