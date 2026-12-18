# UEFI（EFI）引导 — 现状、修复与验证

## 结论

Revolution III 的 x86 镜像**已经带 GRUB 的 EFI 引导器**（`\EFI\BOOT\BOOTX64.EFI`、`EFI/BOOT/GRUB.CFG`
都在第一分区的 FAT32 里），但第一分区的 GPT 类型码是 **`Linux filesystem`（0FC63DAF-…）而不是
`EFI System Partition`（C12A7328-F81F-11D2-BA4B-00A0C93EC94D）**。

- edk2/OVMF 固件比较宽松，会去扫 FAT 分区，所以在 QEMU 里其实能引导；
- **Dell（XPS 13 9343）这类严格按规范实现的固件只把类型码为 ESP 的分区当系统分区**，
  因此在这类机器上根本不会出现引导项，也找不到 `\EFI\BOOT\BOOTX64.EFI` —— 表现就是"点了 UEFI 启动没反应/直接进 BIOS"。

修复只需要**改一个分区类型码**，不用重新分区、不用重装。

## 已验证（2026-12-18，OVMF + WHPX）

| 阶段 | 操作 | 结果 |
| --- | --- | --- |
| 引导链 | 不改任何东西，OVMF 直接引导 | `BdsDxe: starting Boot0001 "UEFI QEMU HARDDISK"` → GRUB EFI → 6.6.22 内核（`dell_smbios`/RETBleed 日志）→ OH 用户态（HiLogAdapter） |
| 问题 | 默认 `OpenHarmony` 条目只有 `console=tty0` | 串口看不到内核日志，排障困难 |
| 修复 | `sgdisk -t 1:C12A7328-F81F-11D2-BA4B-00A0C93EC94D` + 给条目补 `console=ttyS0,115200n8` | 分区类型变为 EFI System；串口可见完整引导过程 |
| 证据 | 修复后 OVMF 冷启动 | `.work/efi/serial-after.log`、`.work/efi/uefi-desktop.png`（1920×1080，UEFI 路径启动到 OH 锁屏：上滑解锁 / 09:19 / 2026年12月18日星期五 / 农历丙午年冬月初十） |

`Linux version` 这类标记在日志里看不到是正常的：GRUB 条目带 `quiet`，KERN_INFO 级别被压掉了。

## 脚本

- `scripts/efi/apply-uefi-boot-wsl.sh <image>` —— 对**镜像文件**（raw/qcow2）一次做完两件事：
  1. p1 类型码改成规范 ESP GUID；
  2. `EFI/BOOT/GRUB.CFG` 的 `OpenHarmony` 条目补 `console=ttyS0,115200n8`，并设 `default=0`/`timeout=2`
     （原文件备份为 `GRUB.CFG.bak`）。
  在 WSL 里跑（需要 `sudo -n`、`qemu-nbd`、`sgdisk`）。注意 nbd 连上后要等一下才能读 GPT，脚本里已加延时。
- `scripts/efi/fix-esp-guid-wsl.sh <image> [partnr]` —— 只改类型码（给已经刷到机器上的盘做离线修复时也适用）。
- `scripts/efi/verify-uefi-boot.sh [before|after] [秒]` —— Windows QEMU（WHPX）+ OVMF pflash 的 A/B 引导验证，
  串口写文件并统计标记词。OVMF 用 `share/edk2-x86_64-code.fd`（3.5 MiB）配 `edk2-i386-vars.fd` 副本做
  pflash unit=1，**不能**用 `-bios` 直接塞（尺寸不匹配会报 `could not load PC BIOS`）。

## 已经刷好镜像的机器怎么修（不用重装）

用任意 Linux live USB 启动，然后：

```sh
# 确认目标盘（nvme 机器通常是 /dev/nvme0n1）
lsblk -f
sgdisk -p /dev/nvme0n1                 # 看 1 号分区现在的类型码
sgdisk -t 1:C12A7328-F81F-11D2-BA4B-00A0C93EC94D /dev/nvme0n1
sgdisk -p /dev/nvme0n1                 # 应显示 EFI System
```

重启进 BIOS/Boot Manager，应出现 "UEFI OS"/"OpenHarmony" 引导项。
若仍没有，可在 BIOS 里手动指定 `\EFI\BOOT\BOOTX64.EFI`（部分 Dell 固件支持"选择引导文件"）。

## 已发布的修复包

`rev3-efi-boot-fix-20261218.zip`（3,889 B，sha256 `1ab7b620131f954cf714f38af49f8fc4ae05bf40b4fe55df0c893d72bdaf688a`）
→ <https://github.com/RisanYu/openharmony-tnt-desktop/releases/tag/efi-boot-fix-20261218>
内含 `fix-esp-guid-live-usb.sh`、已补串口输出的 `GRUB.CFG`、README 与 SHA256SUMS。

带 EFI 引导修复的完整镜像由 `scripts/efi/build-uefi-image-wsl.sh` 产出
（stage16 → 硬件使能 → 当前 launcher HAP → EFI 修复 → 分卷 + 校验）。

## 带 EFI 引导的完整镜像（已发布）

Release [`v0.3.1-revolution-iii-uefi`](https://github.com/RisanYu/openharmony-tnt-desktop/releases/tag/v0.3.1-revolution-iii-uefi)：

- `rev3-uefi-x86_64.img` = 8,589,934,592 B，sha256 `a2242e47348955c7fca5afe65d3945cb5e38b99fc30406ae6c0c43cf3e66390e`
- 分卷 1800 MB × 4 + 1,040,187,392 B（`…img.part0` … `part4`），公开 digest 与本地 `SHA256SUMS.txt` **逐块核对一致**
- 组装：`cat …part0 …part1 …part2 …part3 …part4 > rev3-uefi-x86_64.img && sha256sum -c SHA256SUMS.txt`
- 内容：stage16 → 6.6.22 内核 + 359 模块 + 341 MB 固件 + 冷插 → 多窗口 launcher HAP（`ac59a518…`）→ EFI 修复
- 构建脚本：`scripts/efi/build-uefi-image-wsl.sh`（`resume` 参数可跳过前两步）；
  发布脚本：`scripts/efi/publish-uefi-image-wsl.sh`（资源必须用 `curl -T` 流式 PUT，
  `--data-binary` 会把 1.8 GiB 全读进内存直接 out of memory）

## 还没做

- 真机 XPS 13 9343 的 UEFI 启动尚未实测（本机无法物理验证）。
- 没有做 Secure Boot 签名（镜像里是未签名的 GRUB），要开 Secure Boot 需自签 MOK 或关闭该选项。
