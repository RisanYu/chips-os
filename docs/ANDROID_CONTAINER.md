# 内置 Android 容器（roadmap #71/#72）

目标：在 Revolution III（OpenHarmony x86_64）里跑一个**用户不可见**的 Android 容器，
Android 应用以 TNT 原生窗口出现——不是"容器里再开一个桌面"。

## 0. 可行性核查结论（2026-12-13 实测）

内核树 `/home/duo/smartisan-duo/.work/x86/kernel/linux/linux-5.10`（Linux 6.6.22），
`.config` 与运行中的 guest 实测：

| 需要的能力 | 现状 | 处置 |
|---|---|---|
| Binder IPC | `CONFIG_ANDROID_BINDER_IPC=y`，`ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"`；guest 里 `/dev/hwbinder`(10:124) `/dev/vndbinder`(10:123) 已存在 | 打开 `CONFIG_ANDROID_BINDERFS=y`，挂 `/dev/binderfs` 并软链三个节点 |
| ashmem / memfd | `CONFIG_ASHMEM=y`、`CONFIG_MEMFD_CREATE=y` | 无需改动 |
| buffer 共享 | `CONFIG_DMA_SHARED_BUFFER=y`、`CONFIG_DMABUF_HEAPS=y`、`CONFIG_DMABUF_HEAPS_SYSTEM=y` | 无需改动 |
| 命名空间 | `NAMESPACES/PID_NS/NET_NS/UTS_NS/IPC_NS=y` | 无需改动 |
| cgroup | `CONFIG_CGROUPS=y` + freezer/cpuset/cpu/memory（guest 已挂 `/dev/cpuset` 等 v1 控制器） | 无需改动 |
| 用户命名空间 | **`# CONFIG_USER_NS is not set`** | 加进 fragment（非特权 LXC / 隔离需要） |
| overlayfs | **`# CONFIG_OVERLAY_FS is not set`** | 加进 fragment（Waydroid 的 system/vendor 合并、可写层需要） |
| 安全策略 | `CONFIG_SECURITY=y`；本镜像启动参数 `enforcing=0` | 容器以 root 运行，SELinux permissive；后续再收 |

图形现实（2026-12-13 复核，**更正先前"内核缺 GPU 驱动"的说法**）：

- 内核 `.config` 里 **`CONFIG_DRM_I915=y`（内建，`DRM_I915_FORCE_PROBE="*"`）与 `CONFIG_DRM_VIRTIO_GPU=y`
  + `DRM_VIRTIO_GPU_KMS=y` 已经打开**，所以 `modules` 目录里找不到 i915.ko——它不在模块里，在内核里。
- 运行中的 guest 实测已有 **`/dev/dri/card0` + `/dev/dri/renderD128`**（`card0-Virtual-1`），KMS 是通的。
- 真正缺的是**用户态 GL**：guest 里 `/vendor/lib64/libgbm.so`、`libEGL.so`、`/vendor/lib64/dri/` 全部不存在
  → 桌面只能软绘。但上一次会话已经把 Mesa 编好并暂存在 **`/home/duo/r3-mesa/chipset-sdk/`**：
  `libgbm / libEGL / libGLESv1_CM / libGLESv2 / libglapi` + `iris_dri.so`（Broadwell 真机）、
  `virtio_gpu_dri.so`（虚拟机 virgl）、`swrast_dri.so / kms_swrast_dri.so / libgallium_dri.so`、`libvulkan_intel.so`；
  配套补丁在 `scripts/patches/third_party_mesa3d/0001-support-virtio-and-software-egl.patch`、
  `0002-expose-bgra-visual-for-virtio.patch`，旧构建备份 `…/.work/x86/mesa3d.iris-swrast.bak`。
  当时装进镜像后 `render_service` 起不来（tasklist #127「Mesa 补丁已打；GPU 加速未建立」），于是回滚。
  **所以 GPU 这条线的工作量主要在"把 Mesa 装回去且不弄坏 render_service"，不是从零开始。**
- 验证环境限制：现在用的 Windows QEMU（v11.1.0）**没有 3D**（无 virglrenderer），guest 里就算装了 Mesa 也只会
  退回 llvmpipe＝还是 CPU。WSL 侧的 QEMU 6.2 **带 `virtio-gpu-gl-pci` 且 `libvirglrenderer.so.1` 已安装**，
  所以 GPU 通路要在 WSL 里起一台 `-device virtio-gpu-gl-pci` 的验证 VM 才测得出来；真机（XPS 13 / HD 5500）
  走 i915 + `iris_dri.so`。

对 Android 容器的直接影响：**容器自带 Mesa**。Waydroid 的 x86_64 vendor 镜像内含自己的 EGL/GLES 与 dri 驱动，
只要把宿主 `/dev/dri`（card0 + renderD128）bind-mount 进容器，Android 侧就能独立用 GPU 合成，
**不依赖 OH 桌面那条 Mesa 修没修好**。因此 Android 应用的流畅度可以先把 GPU 打通，桌面 GPU 并行推进。

下载通道：WSL 可访问 SourceForge（Waydroid 预编译 x86_64 Android 13 镜像）与 images.linuxcontainers.org。

## 1. 架构

```
ArkUI 窗口 (XComponent + OH_NativeImage producer)      ← 每个 Android 窗口一个 TNT 窗口
        ▲ 帧（RGBA shm ring，可选 dmabuf）              ▲ 输入（touch/key/text）
        │                                               │
OH 服务 android_bridge (native, init.cfg 拉起)  ── 极简 Wayland 合成器（libwayland-server）
        ▲                                               │ wl_surface/xdg_shell/wl_seat
        │ unix socket /dev/socket/…                     ▼
容器内 Android userspace（AOSP x86_64，Waydroid rootfs）
  init → ueventd → servicemanager → SurfaceFlinger(hwcomposer Waydroid/HAL) → zygote → app
  namespace: mount/pid/net/ipc/uts（+ userns 打开后）；pivot_root 进 /vendor/android/rootfs
```

为什么走 Wayland 而不是直接改 SurfaceFlinger：Waydroid 已经把 Android 的
gralloc/hwcomposer 改成"把每个 app 表面交给宿主 Wayland 合成器"，我们只需在 OH 侧实现
**极简合成器**（xdg_shell + shm 缓冲 + seat），就能拿到逐窗口的表面，而不是整屏回读。
PoC 阶段允许先用"整屏虚拟显示回读"打通帧泵，再换成逐表面。

## 2. 里程碑

- **M0 内核**：fragment 加 `USER_NS/OVERLAY_FS/ANDROID_BINDERFS`（+ 依赖项），重建 bzImage+modules，
  打进 overlay，guest 里验证 `binderfs` 挂载、`unshare -U` 可用、`overlay` 模块可加载。
  脚本 `.work/android/kernel-container-build-wsl.sh`（fragment `scripts/kernel-android-container.fragment.config`，
  产物 `/home/duo/r3-android`，日志 `.work/android/kernel-build.log`）。
- **G0 GPU 验证台**：在 WSL 里用带 virgl 的 QEMU 起一台验证 VM（`-device virtio-gpu-gl-pci`，
  `-display gtk`/WSLg 或 `egl-headless`），先证明 guest 内 `eglinfo`/`glxinfo` 能拿到 virtio 硬件 GL；
  这台 VM 之后同时用于桌面 Mesa 与容器 GPU 的测量。
- **G1 桌面 GPU**：把 `/home/duo/r3-mesa/chipset-sdk/*` 装进 `/vendor/lib64`(+`dri/`)，
  用 G0 的 VM 复现并定位"装 Mesa 后 render_service 起不来"的根因（怀疑 GBM 后端与 RS 的
  `RS_COMPOSITION_TIMEOUT` 那条老问题叠加，或 `libEGL` 与 OH 自带 `graphic_2d` 符号冲突），
  修好后桌面与容器共用同一套 KMS/GBM。
- **M1 rootfs**：取 Waydroid x86_64 system+vendor 镜像，拼出 rootfs 目录，写容器启动器
  （C：`clone/namespace + pivot_root + cgroup + /dev 绑定`，不依赖外部 LXC 包），
  在 guest 里把 Android 拉到 `servicemanager`/`SurfaceFlinger` 起来，`getprop`、`pm list packages` 能通。
  **容器启动器必须把宿主 `/dev/dri/*`、`/dev/binderfs`、`/dev/ashmem`、cgroup 挂进去**（GPU 直接受益）。
- **M2 帧泵 PoC**：Android 虚拟显示 → shm ring → OH 服务 → ArkUI `XComponent`，
  一个 Android 应用（先用 `com.android.settings` 或自带 demo）作为**单个 TNT 窗口**实时显示，可点。
  接口按 **dmabuf 优先、shm 兜底**设计（G1 完成后切零拷贝）。
- **M3 逐表面 + 输入 + 生命周期**：极简 Wayland 合成器接管，多窗口/缩放/关闭、剪贴板、通知。
- **M4 出厂化**：分区与体积预算（rootfs ≈1.5–2 GB，需重排 x86 镜像分区）、开机自启服务、
  失败降级（容器起不来时桌面不受影响）、RK3568/T606 是否同路。

## 3. 已知风险

- CPU 合成下 1080p Android 动画会掉帧；先以"能看能点"为准，不承诺 60fps。
- OH 的 init 不是 systemd，容器服务的拉起/重启要用 `init.cfg` 服务（参考 `scripts/hw/hw-coldplug.cfg`）。
- Waydroid 镜像是 AOSP 授权（Apache 2.0），可随项目分发；GApps 不装。
- 分区扩容会动到已发布的交付镜像布局，M4 前不碰交付镜像，只在验证 overlay 上做。

## 4. 交接

工作目录 `.work/android/`（脚本与下载物），验证盘仍用 `.work/aesthetic/aesthetic-r8.qcow2` 的副本，
不动 `stage16.raw` / `stage16-capture.raw`。构建/打补丁/起 VM 的通用流程见
`.work/aesthetic/HANDOFF.md` §1–§2（内核重建走 `scripts/kernel-hw-build-wsl.sh` 与
`scripts/apply-hw-overlay-wsl.sh`）。

## 5. 脚本位置

`.work/` 被 gitignore，所以这条线的**可复现脚本入库在 `scripts/android/`**：
`android_container.c`（容器启动器）、`kernel-container-build-wsl.sh` /
`kernel-container-build-nobinderfs.sh`（M0 内核，后者是定稿版）、
`build-android-tools-wsl.sh`（编译 + 合成 rootfs 冒烟测试）、`assemble-rootfs-wsl.sh`（Waydroid zip → rootfs 树）、
`apply-android-overlay-wsl.sh`（装启动器 + 建 rootfs 盘）、`boot-r9-android*.sh`（验证 VM）、
`boot-android-gpu-vm-wsl.sh`（G0 virgl VM）、`watch-*.sh`（长任务监视）。
内核 fragment 在 `scripts/kernel-android-container.fragment.config`。
本文与记忆里的 `.work/android/...` 指的是同一批脚本的运行副本与日志/产物目录。

## 6. 进度（2026-12-13）

- **G0 完成（功能层面）**：WSL 里 `qemu-system-x86_64 -vga none -device virtio-gpu-gl-pci -display egl-headless`
  起得来，guest 内核打印 **`[drm] features: +virgl +edid`** → 3D 通路可用。
  前置修复（已做）：`apt install mesa-utils libgl1-mesa-dri`（带来 `d3d12_dri.so`）+ 把用户加进
  `video/render` 组（否则 `libEGL: failed to open /dev/dri/card0: Permission denied`）。
  限制：WSL 的 `/dev/kvm` 有节点但 KVM 不可用（需 `.wslconfig` 里 `nestedVirtualization=true` + `wsl --shutdown`），
  目前只能 TCG——OH 启动 9 分钟以上并出现 hung task：**功能可验、帧率不可测**。
  脚本 `.work/android/boot-android-gpu-vm-wsl.sh`（QMP 4466 / 串口 4476 / 日志 `/home/duo/android-vm/`）。
- **M1 启动器已写并冒烟通过**：`.work/android/android_container.c` —
  `clone(CLONE_NEWNS|NEWPID|NEWIPC|NEWUTS|NEWNET)` → 私有 tmpfs `/dev`（null/zero/random/urandom/full/console/tty/pts/shm）
  → binderfs 优先、失败退回 legacy 10:122/123/124 → bind `/dev/ashmem`、`/dev/dri`、`/dev/ion`、`/dev/hwbinder`
  → `pivot_root` → 挂 proc/sys → `exec /init`。
  构建 `.work/android/build-android-tools-wsl.sh`：host 版用合成 rootfs 跑通，测试 init 报告 **`pid=1`**、
  `/dev` tmpfs、`/dev/dri` 透传、proc/sys 齐全；OHOS 版 `/home/duo/android-build/android-container-ohos`
  （静态 x86-64，1,064,568 B，`--target=x86_64-linux-ohos` +
  `prebuilts/ohos-sdk/linux/11/native/sysroot`）链接成功。
  WSL 自带内核没开 binderfs（`No such device`），binder 分支要在 M0 内核上复验。
- **M0 定稿（binderfs 必须关）**：`ANDROID_BINDERFS=y` 会让 OH 在 `1.48 s` 静默卡死（对照：同树无 fragment 的
  `r3-hw` 内核 10 s 进用户态；去掉 binderfs、保留 `USER_NS/FHANDLE/CGROUP_PIDS/CGROUP_DEVICE/OVERLAY_FS`
  的 `r3-android-nb` 同样 10 s 正常）。容器改用 legacy binder 节点，启动器已内置该回退。
  内核 sha256 `3d5aa83f0a9e5e21145486dffb5a48b214b9d39077f50799767922630f495f9a`（`/home/duo/r3-android-nb/bzImage`，
  副本 `.work/android/bzImage-nb`）。
- **M1 已在真 OH 上验证**（nb 内核 + 4 GB rootfs 盘 `/dev/vda`）：
  `/mnt/ar/rootfs/bin/ac /mnt/ar/rootfs -- /bin/init` → **`AC_TEST pid=1`**，容器内可见
  `tmpfs /dev`、`/dev/binder`、`/dev/vndbinder`、`/dev/hwbinder`、`/dev/ashmem`、**`/dev/dri`**、`proc`、`sysfs`，退出码 0。
  guest 侧 `grep overlay /proc/filesystems` 有 `nodev overlay`；`/dev/binder`+`/dev/hwbinder` 宿主已存在。
- **两个必须记住的坑**：
  1. **OHOS musl 静态二进制在这台镜像里直接 SIGSEGV**（连 `argc==0` 打印 usage 都崩，exit 139），
     而 WSL 宿主 gcc `-static` glibc 二进制运行正常 → 启动器一律用 host 静态版
     `/home/duo/android-build/android-container-host`（改名装盘为 `ac`）。
  2. **同一个镜像文件被 WSL loop 和 QEMU virtio-blk 同时挂载时没有缓存一致性**：WSL 写入后，
     guest 必须 `umount` 再 `mount /dev/vda` 才看得见新文件（否则报 "inaccessible or not found"）。
     另外 OH 的 devfs 不会自动创建 virtio-blk 节点，需要 `mknod /dev/vda b 254 0`。
- **rootfs 下载**：`systemd-run --unit=android-imgs aria2c -i /home/duo/android-images/urls.txt -x 8 -s 8
  --continue=true --max-tries=0`，日志 `/home/duo/android-images/download.log`。
  **单连接被 SourceForge 限到 ~10 KB/s，多连接能冲到 ~20 MB/s 但会回落**；ETA 数小时，可续传。
  目标 `/home/duo/android-images/waydroid-{system,vendor}-x86_64.zip`。
  **注意**：`.zip` 文件看起来"很大"（847 MB / 190 MB）是因为 aria2 预分配了全长，旁边有同名
  `.aria2` 控制文件时代表**尚未下完**（当时实际进度 8% / 34%）；已重新 `systemd-run --unit=android-imgs`
  续传。判断完成：`systemctl is-active android-imgs` 为 inactive **且** `.aria2` 消失，再 `unzip -t` 校验。
  `assemble-rootfs-wsl.sh` 已就位（unzip → simg2img → loop mount → rsync 到 `/home/duo/android-rootfs`），
  在 zip 不完整时会报 "End-of-central-directory signature not found"，属正常。
