# Windows 应用支持（Wine 容器）— 现状与验证记录

> 结论先说：**不是内置 NT 内核**。这里走的是可靠、可发布的路线 —— 在 OpenHarmony 宿主里用
> 已经验证过的隐藏命名空间容器，跑一个 Debian rootfs 里的 **Wine64（用户态 Win32 实现）+ Xvfb**，
> 让 Windows PE 程序以原生进程运行。真 NT 内核需要虚拟机 + 授权 Windows 镜像，属另一个产品决策。

## 已验证（2026-12-16）

在 WSL 宿主与 OH 验证 guest 两个环境都跑通，且 guest 侧留下真实帧缓冲抓图：

| 验证 | 方式 | 结果 |
| --- | --- | --- |
| Debian bookworm rootfs + wine64 + xvfb | debootstrap（Aliyun 源）+ `install-wine-wsl.sh` | `wine-8.0 (Debian 8.0~repack-4)` |
| 宿主 chroot 里跑 Wine 自带 notepad | `test-wine-wsl.sh`（Xvfb :99） | `notepad.exe` 进程 + X 窗口 `Untitled - Notepad 721x519` |
| 打进 ext4 盘镜像 | `build-wine-rootfs-image-wsl.sh` | `windows-rootfs.img` 2,462,056,448 B，label `win-rootfs` |
| OH guest 内容器启动 | `boot-r9-windows.sh`（`bzImage-bfs` 内核）+ guest 串口执行 | 容器内 `Xvfb`、`wineserver64`、`wineboot.exe`、`winedevice.exe`、`notepad.exe` 全部在跑 |
| 画面证据 | Xvfb `-fbdir /tmp/xvfb` → `Xvfb_screen0`（XWD）→ `xwd2png.py` | `.work/aesthetic/win-guest-notepad.png`（1024×768，记事本窗口完整可见；evidence 目录被 gitignore，不随仓库提交） |

证据图：`.work/aesthetic/win-guest-notepad.png`（从 guest 容器内 Xvfb 帧缓冲抓取，非合成）。

## 组成

- `scripts/windows/install-wine-wsl.sh` — 在 Debian rootfs 装 `wine64 xvfb x11-utils procps ca-certificates`
  （原脚本里的 `wine64` 直呼不可用：Debian 把 loader 放在 `/usr/lib/wine/wine64`，
  需要 `WINEDLLPATH=/usr/lib/x86_64-linux-gnu/wine`；见 `test-wine-wsl.sh` 的修正写法）。
- `scripts/windows/test-wine-wsl.sh` — 宿主 chroot 无头测试（Xvfb :99 + xwininfo 验证窗口存在）。
- `scripts/windows/build-wine-rootfs-image-wsl.sh` — 清理 rootfs → 写 `/init` → `mkfs.ext4 -d` 出盘镜像。
- `scripts/windows/boot-r9-windows.sh` — 用容器内核 `bzImage-bfs` 启动验证 overlay，并把 wine 根盘挂成 virtio-blk。
  注意：当前挂法是第二块盘但 guest 里枚举为 **`/dev/vda`**（sda 是 IDE 系统盘），需 `mknod /dev/vda b 254 0`。
- `scripts/android/android_container.c` — 通用容器启动器（namespace + pivot_root + 私有 /dev + /dev/dri 直通），
  Debian 直接复用。宿主静态版 `/home/duo/android-build/android-container-host` 打进盘里当 `/ac`。

## 踩过的坑

1. **容器内标准 /dev 节点**：现用启动器二进制不建 `null/zero/...`（当年为 Android init 的 EEXIST 问题移除），
   Debian 的 `/init` 必须自己 `mknod`（已写进 `/init`）。否则 bash 后台命令报
   `cannot redirect standard input from /dev/null`。
2. **TMPDIR**：guest 环境把 `TMPDIR` 继承为 `/data/local/tmp`（容器里不存在）→ wineserver 直接报错；
   `/init` 里显式 `export TMPDIR=/tmp HOME=/root` 并删掉残留的 `/tmp/.X99-lock`。
3. **Wine 32 位缺失**：只装 `wine64`，首次建 prefix 会报 `syswow64\rundll32.exe c0000135`，对 64 位程序无影响；
   遇 32 位 exe 再装 `wine32:i386`（需开 i386 架构）。
4. **镜像内改文件**：guest 挂着 /dev/vda 时不能改；先 guest `umount /mnt/wr`，WSL 侧 loop 挂载改完再 `mount`。
5. **串口 shell 的 `ps | grep`**：toybox grep 对管道偶发 `Invalid argument`，改用 `ps -A` 直接看。

## 还没做（明确未完成）

- **窗口桥接**：Wine 窗口目前只渲染在容器的 Xvfb 虚拟屏里，还没有把它变成 OH 桌面上的原生 TNT 窗口
  （需要 X11 帧抓取/压缩/输入回注 + launcher 侧窗口承载）。
- **打包**：Wine rootfs 盘解压后 ~1.8 GB、镜像 2.3 GB，还没压成可下载的增量包；内核也需要容器能力版本
  （`bzImage-bfs`），不是只换 HAP 就能用 —— 完整增量包要把内核 + 根盘 + launcher 一起设计。
- 只验证了 Wine 自带 notepad；尚未测试真实第三方 exe。
