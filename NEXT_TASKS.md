# NEXT_TASKS.md — 当前最高优先级待办清单

## Wave 2 本地修订后的验证

- [x] 核对并修订六个显示槽的 ABI、覆盖方法及基类链接符号，完成本地 arm64e C++ 样例编译。
- [x] 核对 Mesa `85fda3b` 的目标条件以及 Darwin 补丁上下文，修订目标发现与交叉配置。
- [x] 根据 [Run 53099409473](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53099409473) 修订本机 zstd 链接路径和两处 lipo 参数顺序，本地检查记录见 `logs/wave2_graphics_preflight.log`。
- [x] 已重跑独立验证，见 Run 53100671658。最小 FFI 静态检查通过。
- [x] Run 53102731983 在 macos-15 通过共享 LLVM 预检、三个本机工具链接及独立 arm64e PanVK 构建。
- [x] 为独立 PanVK 增加产物归档、哈希与源码版本记录，本地预检通过。
- [x] 已从 Run 53104004941 下载独立 PanVK 归档并验证 SHA-256、源码版本及 arm64e 架构。
- [x] 增加独立显示对象编译入口并通过本地替身验证。
- [x] 使用哈希校验后的 26C5035r 内核集合和 VMAPPLE XNU 编译记录编译完整显示对象，Run 53106478074 通过。
- [x] 完成 Wave 2 全链路静态审计并一次性落地全部修复（`483` 槽 + 3 个 `IOAVFamily` trampoline + 5 处反汇编实证结构体偏移 + `AGXAccelerator : public IOAccelerator` + 完整 `arm64e-apple-darwin` `NativeAdrenoMetal.bundle` 构建 + `gpu-addon=1` / `offline-legacy-*` 打包启动参数），本地 7 项静态预检全部通过。
- [x] 提交并推送 `5c5a90d`、`8dac72a` 至 Gitea 与 GitHub，串行跑通 Wave 2 双路主 CI：`build-macos27-kernel`（Run `53112176796`）与 `build-panvk-metal-bundle`（Run `53114067917`），产物已下载核验。
- [x] 修正 `scripts/linux/pack_vendor_boot_wave2.py` 第 5 步外层 `TB375FCESP` 封装并在 WSL2 完成打包，产出 `artifacts/vendor_boot-macos27-12gb.img`（`67,108,864 B`，ramdisk `47.99 MiB`，SHA-256 `dde6d7cc8a6a7ebd9dcedd4f9e1281317c77618a318df96755237d075f4e4c07`），已备份 Run #16 基线 `vendor_boot-macos27-12gb-run16-text.img`。
- [ ] **待用户确认**：(1) 将 `scripts/linux/pack_vendor_boot_wave2.py` 与进度文档提交并推送到 Gitea/GitHub；(2) 使用 `fastboot flash vendor_boot_a artifacts/vendor_boot-macos27-12gb.img` 刷入实机验证 macOS 27.3 图形桌面点亮与 Mali-G615 PanVK 硬件加速。

---

## 一、需要用户人工配合的前置操作（按优先级排序）

- [x] **1. 连接联想平板执行只读硬件核验、备份、解锁与 12 GiB 数据提取（已完成！）**
  - 已确认并完成：**`TB375FC` (`P98300DA2`, `mt6897`/`mt8792`)**、**12 GiB RAM (`0x40000000–0x33fffffff`)**、**256 GB UFS (`lua2_size=0x3b96000000`)**、**天马 144Hz 屏（`nt36532_dsi_vdo_144hz_tianma_lcm_drv`，FB `0xfc16f000`）**；已完成 8 分区 ReadBack 只读备份、降级 `ZUI 16.0.20.091`、解锁 BL（`ro.boot.flash.locked=0`）并刷回原厂 `lk.img`，拉齐 12 个 `/vendor/firmware/` 闭源固件与 `live-fdt.dtb` / `iomem.txt`。
- [x] **2. 重启主机进入 BIOS 开启 Intel VT-x 并编出 12 GiB 专属 UEFI（已完成！）**
  - 已基于实机 `iomem.txt` + `live-fdt.dts` 生成 `patches/tb375fc-12gb-MemoryMapLib.c`（71 条描述符，0 间隙/0 重叠，100% 覆盖全部 46 个 `/reserved-memory` 节点）并在 WSL2 编出 `artifacts/SILICIUM_UEFI-12gb.fd` 与 `artifacts/uefi-boot-12gb.img`。
- [x] **3. 12 GiB UEFI 首次点亮**（用户测试 1，写入 boot_a 后进入菜单）。
- [x] **3a. 隔离启动回归并实现 `macOS 27.3` XNU 裸机实机首启（已全部通关！）**
  - 完成四步排障（详见[排障手册](docs/17_TB375FC_UEFI启动回归与macOS内核加载排障.md)）：(1) 确认 `fastboot flash` 下 A（`670e62b5`）与 B（`893b3163`）均正常点亮；(2) 小 FAT16 探针（`a996e71c`）实机通关 M3；(3) 将 `StartUniXnuApplication()` 移至 `EndOfDxe` 后的 `DeviceBootManagerAfterConsole()`（`c911113d`）解决 `LoadImage XnuLz.efi: Access Denied`；(4) 开启 `-v serial=0 vc-text=1` 并修补 `kernel.macho` 两处 `vc_colors` 32bpp Alpha 通道（`0x00RRGGBB -> 0xFFRRGGBB`, `5e862b4b`），**实机 0 Panic 跑通 `AMFI`/`ACM`/`APFS v3288.60.7`/`ASP`/`bsd_init` 至 `Waiting on boot-uuid-media`**！
- [ ] **4. 方案 B（全内置 256 GB UFS LUN2 安全尾部）：制作 `macOS 27.3` APFS 根系统卷并冲刺完整桌面**
  - 核定本机 256 GB UFS LUN2（`lua2_size = 0x3b96000000`, `4096 B/block`）精确 GPT 分区表与安全尾部 LBA 区间（严禁破坏原厂保留分区与 Android 系统槽位）；
  - 提取/组装 `macOS 27.3 (26C5035r)` APFS OS/Data 卷与 TrustCache/RootPolicies，编译/注入 `NativeAdrenoMetal.bundle`、`metal2vulkan`、`libvulkan_panfrost.dylib` 及本机提取的 `/vendor/firmware/` 闭源固件，对齐 `boot-uuid` 并写入 UFS 实机启动 `launchd` 与完整桌面。

---

## 二、解锁上述前置条件后 Agent 可立即执行的任务（纯 macOS 27.3 路线）

- [ ] **任务 A（WSL2 激活后立即执行）**：运行 `bash scripts/linux/setup_environment.sh --with-xnu-toolchain`，基于 `forks/UniXNU-tb375fc` 的 `dev/macos-mali-panvk`（`feat/mali-panvk-m2v2 @ 200084e`），在 WSL2 原生 ext4 `$HOME/lenovo-appleos-work` 中复现 `uefi-tb375fc`、`UniXNU.efi`、`XnuLz.efi` 及 macOS 27.3 XNU 内核（含 `Tb375fcMaliDriver` + `Tb375fcConnSys` Wi-Fi 6 驱动）。
- [ ] **任务 B（平板核验后立即执行）**：根据 `logs/hardware_info.json` 核定 **12 GB RAM 物理内存布局**（审查 `xnu-start-s-ram8g.patch` 的 `0x1C000000` 448 MiB 引导页表钳位与 `darwinboot-memory-excluded`）、面板固件（天马 vs BOE）及 128 GB / 256 GB 安全 UFS LBA 边界。
- [ ] **任务 C（刷机前强制门禁）**：指导并协助用户准备对应型号/地区的官方 SP Flash Tool V6 救砖包（含签名 `DA_BR.bin` + `da.auth`），完成 Preloader VCOM 全分区只读备份（`backups/`）与 `/vendor/firmware/` 闭源固件提取（含 `mali_csffw.bin`、`WIFI_RAM_CODE_soc7_0_1_1.bin`、`soc7_0_ram_wmmcu_1_1_hdr.bin`、`novatek_ts_fw_*.bin`）。
- [ ] **任务 D（M1 介入阶段）**：在 M1 MacBook Air 上编译 `NativeAdrenoMetal.bundle`、`metal2vulkan (87a869f)`、`libvulkan_panfrost.dylib`（Mesa PanVK v11）并封装 macOS 27.3 (`26C5035r`) 系统镜像。
