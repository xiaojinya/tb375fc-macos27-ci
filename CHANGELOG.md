# CHANGELOG.md — 项目变更日志

## 2027-01-01 Wave 2 双路 CI 全线通过与镜像打包完成

- 提交 `8dac72a` 补齐 `LegacyDisplayGlue26C5035r.cpp` 中 `native_legacy_gpu_bind`/`native_legacy_gpu_delivered` stub，串行跑通双路主 CI：
  - `build-macos27-kernel`（[Run 53112176796](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53112176796)）：`tb375fc-macos27-kernel-sealed-53112176796-1.zip`（`37,007,748 B`，SHA-256 `b39695de...`）。
  - `build-panvk-metal-bundle`（[Run 53114067917](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53114067917)）：`tb375fc-macos27-panvk-metal-53114067917-1.zip`（`10,233,946 B`，SHA-256 `5e06dc11...`）。
- 修正 [pack_vendor_boot_wave2.py](scripts/linux/pack_vendor_boot_wave2.py) 第 5 步外层 `TB375FCESP` FAT16 + `unixnu.toml` + `PLATFORM` fragment 写入，在 WSL2 成功打包 `artifacts/vendor_boot-macos27-12gb.img`（`67,108,864 B`，ramdisk `47.99 MiB`，SHA-256 `dde6d7cc8a6a7ebd9dcedd4f9e1281317c77618a318df96755237d075f4e4c07`），并备份 Run #16 文本基线 `artifacts/vendor_boot-macos27-12gb-run16-text.img`。

## 2027-01-01 Wave 2 全链路静态修复（`5c5a90d`）

- 修复 [build_tb375fc_macos27_desktop.py](scripts/macos/build_tb375fc_macos27_desktop.py) 与 [tb375fc-desktop-kern-exec.patch](patches/tb375fc-desktop-kern-exec.patch)：剔除 `IOMobileFramebufferLegacy` 虚表尾部全 0 对齐填充（`483` 槽）；补齐 3 个 `IOAVFamily` trampoline 与 `IOAVFamily` 预加载；修正 `26C5035r` 反汇编实证结构体偏移（`kRequestDropReasons=0x470`、`kRequestSwapInfoA/B=0x440/0x448`、`kNotifyMask/LastTime=0x78/0x80`）；新增 `26C5035r` `AGXAccelerator : public IOAccelerator` 驱动与 272 槽 PAC 对齐。
- 修复 [build_tb375fc_panvk_metal.py](scripts/macos/build_tb375fc_panvk_metal.py) 与 [build-macos27.yml](.github/workflows/build-macos27.yml)：补齐 15 个上游 `AdrenoMetal` 补丁与 PanVK v11 无冲突适配、4 个 `llvm-as` `.air` fixture、6 个 `NMB_*` 环境变量、`arm64e-apple-darwin` + `-Z build-std=std,panic_unwind` 构建、`NativeAdrenoMetalPlugin.mm` 头文件路径修正、4K 签名与 `arm64e` Mach-O 校验，以及 CI `zstd` / `rust-src` 依赖。
- 修复 [pack_vendor_boot_wave2.py](scripts/linux/pack_vendor_boot_wave2.py)：补齐 `gpu-addon=1`、`gpu-bundle-system=1`、`fb-half=2`、`offline-legacy-pm/phase/validate/retire/cpu-present` 启动参数与 `AGXAccelerator` 内核符号校验。

## 2027-01-01 Wave 2 CI 复核

- `1c40e7b` 已推送到两个 main。[Run 53106478074](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53106478074) 使用 VMAPPLE XNU 编译记录完成完整 NativeLegacyDisplay 源文件编译，验证 arm64e 对象。

- 增加独立显示对象的 macos-15 工作流及公开 XNU 编译记录准备脚本。

- 增加 `--legacy-display-object-only`，独立编译显示驱动并验证 Mach-O 架构，本地验证见 `logs/wave2_legacy_display_object_preflight.log`。

- `e822c1e` 已推送到两个 main。[独立验证](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53104004941) 两项均通过，独立 PanVK dylib 已下载且通过本地哈希及架构验证。

- 独立 PanVK 工作流增加 dylib、SHA256SUMS 和源码提交记录的归档步骤。本地预检见 `logs/wave2_panvk_artifact_preflight.log`。

- `ecdb577` 已推送至两个 main。[独立验证](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53102731983) 两项均通过，确认共享 LLVM 修复了 mesa_clc 链接，成功交叉编译 arm64e PanVK 动态库。

- 为 PanVK 的本机编译工具启用共享 LLVM，增加调用 Clang、LLVM 和 zstd 的链接与运行预检。WSL LLVM 18 样例通过，见 `logs/wave2_shared_llvm_check.log`。

- `39704c3` 已推送至两个 main。[独立 CI 复跑](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53100671658) 的认证 FFI 检查通过，PanVK 在本机 mesa_clc 链接阶段报告四个 llvm::abi 未定义符号。

- 针对 `96de430` 实跑结果，补充本机 zstd 搜索路径和链接预检，修正两处架构检查，并限定 FFI 反汇编检查的函数范围。见 `logs/wave2_graphics_preflight.log`。

- 核对 `8be2cb9` 的 [GitHub Actions Run 53018072273](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53018072273)，保存完整内核任务日志至 `logs/gh_run_53018072273_164164114673.log`。记录 6 个显示 ABI 编译错误、PanVK 调度阶段取消及 Rust 桥构建输入缺口。此次变更仅更新交接文档并保存日志。
- 后续本地修订补齐六个显示虚函数槽位及链接符号。PanVK 通过 Meson 目标元数据构建，并新增独立构建入口。Rust/C 经认证的 FFI 完成对象级验证，Apple 最终链接留待后续。
- 新增手动触发的独立图形验证工作流，在 macOS 上检查 PanVK dylib 及最小 Rust/C FFI 的架构与回调指令。
- [独立 CI 首轮实跑](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53099409473)确认 Mesa 三个本机目标均已生成，`mesa_clc` 链接时缺少 `zstd`。最小 FFI 完成 Apple 工具链编译和链接，架构检查因 `lipo` 参数顺序退出。

## [0.4.0] - 2026-12-31（史诗级里程碑：`macOS 27.3` XNU 裸机实机 0 Panic 启动至 `Waiting on boot-uuid-media`！）

### Verified on Hardware (TB375FC 12 GiB Tianma)
- **四步排障全线通关（M0–M6 + XNU 首启）**：详见 [17_TB375FC_UEFI启动回归与macOS内核加载排障.md](docs/17_TB375FC_UEFI启动回归与macOS内核加载排障.md)。
  - **步骤 1 & 2**：在同一 `fastboot flash boot_a` 路径下，基线 A（`670e62b5`）与候选 B（`893b3163`，内置 `SIZE_256MB` `DarwinBoot`）均一次点亮 `Project Silicium + UniXNU` 菜单，确认此前无限重启源于 `SPFlashToolV6` 写入路径差异。
  - **步骤 4（小 FAT16 探针）**：新增 [build_vendor_boot_probe_fat16.py](scripts/linux/build_vendor_boot_probe_fat16.py)（`a996e71c`），实机通关 M3，证实 `091` 原厂 LK 直接放行裸 FAT16 `vendor_boot_a` 并投递至 `0x66F00000`。
  - **根因破案 #1（`LoadImage XnuLz.efi: Access Denied`）**：定位为 `DeviceBootManagerBdsEntry()` 在 `EndOfDxe` 前启动 `UniXNU` 触发 `SecurityStubDxe/Defer3rdPartyImageLoad.c:371` 拦截；新增 [build_uefi_endofdxe.sh](scripts/linux/build_uefi_endofdxe.sh) 将 `StartUniXnuApplication()` 移至 `DeviceBootManagerAfterConsole()`（`uefi-boot-12gb-vboot-endofdxe.img`，SHA-256 `c911113d...`），实机通关 M4–M6 亮绿条跳转 XNU 入口 `0x1C4CBC490`。
  - **根因破案 #2（帧缓冲文本控制台 & MT6897 OVL Alpha 通道）**：核实 `macOS 27.3` 使用 `-v serial=0 vc-text=1`（[repack_vendor_boot_vctext.py](scripts/linux/repack_vendor_boot_vctext.py)），进一步定位 `video_console.c:1276` 32bpp 白色为 `0x00FFFFFF`（Alpha=`0x00`）被 MT6897 OVL 硬件混成全透明；新增 [repack_vendor_boot_alpha.py](scripts/linux/repack_vendor_boot_alpha.py) 离线修补 `kernel.macho` 两处 `vc_colors`（`0xf2f8`、`0x19b9a0`）为 `0xFFRRGGBB`（`vendor_boot-macos27-12gb.img`，SHA-256 `5e862b4b...`），并通过 [verify_macos27_artifacts.py](scripts/linux/verify_macos27_artifacts.py) 全链路回读与 `EDK2 LzmaDec.c` 校验。
  - **实机最终现象**：绿条后满屏清晰输出白色 XNU 启动日志，`AMFI`、`AppleCredentialManager`、`CoreAnalyticsHub`、`dlil`、`APFS v3288.60.7`、`Apple System Policy`、`bsd_init()` 全部 0 Panic 通过，停在 `rooting via boot-uuid` → `Waiting on boot-uuid-media`（等待方案 B 内置 UFS APFS 根卷）。

## 2026-12-30 启动回归离线审查

- 根据用户测试 1–5 更新实机进度。核对本地 boot v4、固件卷和 vendor_boot 分片表，见 `logs/uefi_boot_1_5_review.log`。无设备操作。原厂 PLATFORM 为 25,820,221 B，另有 1,033,159 B RECOVERY。XnuLz 优先查找已注册加载协议，见 `forks/xiaoxin-pad-pro-12.7-2025-ipados27/uefi/XnuLzPkg/Application/XnuLz/XnuLz.c:397–422`。 详见[四步排障手册](docs/17_TB375FC_UEFI启动回归与macOS内核加载排障.md)。

## [0.3.0] - 2026-12-30（重大里程碑：实机解锁 BL + 12 GiB 天马屏实机取证 + 12 GiB 专属 UEFI 编译通过）

### Added & Verified
- **实机安全解锁与全套取证完成**：
  - 通过 `SPFlashToolV6` 完成 8 个出厂唯一分区只读备份（`proinfo`/`nvram`/`nvcfg`/`nvdata`/`persist`/`protect1`/`protect2`/`seccfg`）；
  - 未触碰 `preloader_a/b` 安全降级至 `ZUI 16.0.20.091`，通过已验 MD5（`2c01c2ecf1768555d75abf0e42cf7a78`）工程 `lk_a` 正式解锁 BL（`ro.boot.flash.locked=0`, `verifiedbootstate=orange`）并刷回原厂 `lk.img`；
  - 通过 Magisk `init_boot_a` 提取 `iomem.txt`、`live-fdt.dtb`（反编译 `live-fdt.dts` 852 KB）、`dmesg_full.txt` 与 12 个 `/vendor/firmware/` 闭源固件，实证锁定 **144Hz 天马屏（`nt36532_dsi_vdo_144hz_tianma_lcm_drv`）**、**Framebuffer `0xfc16f000`** 与 **12 GiB DRAM（`0x40000000–0x33fffffff`）**。
- **12 GiB 天马屏专属 UEFI 编译通过**：
  - 新增 [tb375fc-12gb-MemoryMapLib.c](patches/tb375fc-12gb-MemoryMapLib.c)（71 条描述符，0 间隙/0 重叠覆盖完整 12.00 GiB，100% 覆盖实机 46 个 `/reserved-memory` 节点，含 `0x1bfffe000` `dramc-rk0` 与 `0x32c510000–0x33fffffff` `Secure Top 12G`）；
  - 更新 [build_uefi_tb375fc.sh](scripts/linux/build_uefi_tb375fc.sh) 自动应用 12 GiB 补丁，并在 WSL2 成功编出 `artifacts/SILICIUM_UEFI-12gb.fd`（8.0 MiB，SHA-256 `7abc342c6d499c4e543907e5b93975dd48ae9952b90eb9a50e35262b3494be72`）与 `artifacts/uefi-boot-12gb.img`（604 KiB，SHA-256 `670e62b573715a7c1e7f75be6c8fd7020647dc6accfff5422c816e4e08c6b0f4`）。
- **私有 Gitea 同步**：主仓已绑定 `ssh://gitea-agy/xmeng/pad2macos.git` 并推送 `main`。

## [0.2.0] - 2026-12-30（重大里程碑：云端 `macos-26` 编出 137 MiB `macOS 27.3` `arm64e` 预链接内核并本机解密验签）

### Added & Verified
- **GitHub Actions `macos-26` 加密 CI 跑通（Run #8 `52704375564`）**：成功编译并预链接纯 **`macOS 27.3 (26C5035r)`** `arm64e` `MH_FILESET` 内核 `kernel.macho`（137 MiB，SHA-256 `e9bc8e1d9fb3877ec17ac6d748caa202a257f979e7cc09029a7efc2539f2a9a1`），经 `CMS AES-256-GCM / RSA-OAEP-SHA256` 加密下载并在本机 WSL2 使用本地私钥验签解密至 `artifacts/macos27-kernel/payload/`。
- **防砖门禁与 `buntos-TB375FC` 审计**：引入 `blackmallangcow/buntos-TB375FC` 的 `buntos-flash`（60/60 单测通过），新增 `verify_recovery_kit.ps1`、`pull_tb375fc_firmware.ps1`、`safe_slot_check.ps1` 与国行 `ZUXOS 1.5.10.103` 救砖与解锁核验清单。

## [0.1.4] - 2026-12-30（实机只读硬件核验完成：确认 TB375FC 12 GiB / 256 GB 国行 ZUXOS 1.5.10.103）

### Verified
- 归档办公室 Codex 只读 ADB 采集报告 [联想小新Pad-Pro-12.7-ADB硬件报告.md](联想小新Pad-Pro-12.7-ADB硬件报告.md)，确认目标机为 **`TB375FC` (`P98300DA2`, `mt6897`/`mt8792`)**、**12 GiB RAM**、**256 GB 存储档**、国行 `ZUXOS_1.5.10.103_260525_PRC`（Android 16，BL 已锁定），`/vendor/firmware/` 包含全部所需 Mali/Wi-Fi 6/Novatek 固件。

## [0.1.3] - 2026-12-30（WSL2 `/opt/unixnu-linux` XNU 交叉编译工具链全量构建通过）

### Added & Verified
- 新增 [build_xnu_toolchain_wsl.sh](scripts/linux/build_xnu_toolchain_wsl.sh)，在 WSL2 Ubuntu 24.04 下零报错构建并验证 `/opt/unixnu-linux`：定制 AArch64 Clang 24（含 `__builtin_xnu_type_*` 补丁）、`cctools-port ld64-956.6`、`migcom`、`iig`、`lzfse` 及 `xcrun`/`plutil`/`codesign` Linux 垫片。

## [0.1.2] - 2026-12-29（WSL2 激活与 TB375FC Mu-Silicium UEFI 全量编译成功）

### Added & Verified
- **WSL2 Ubuntu 24.04 编译环境就绪**：Intel VT-x 开启后完成 Clang 18.1.3 / LLD 18.1.3 / DTC 1.7.0 / NASM / IASL / mtools 安装，新增 [build_uefi_tb375fc.sh](scripts/linux/build_uefi_tb375fc.sh) 与 [build_mtkloader_tb375fc.sh](scripts/linux/build_mtkloader_tb375fc.sh)。
- **端到端 UEFI 固件编译通过**：在 `/root/lenovo-appleos-work/uefi-build` 成功编出 `SILICIUM_UEFI.fd`（8.0 MiB）、`uefi-boot.img`（604 KiB）、`BootShim-planB-100m.bin`（336 B）与 `tb375fc-board.dtb`（1.8 KiB），全部导出至 `artifacts/` 并记录 SHA-256。
- **12 GB 内存映射分析**：审阅 `uefi-tb375fc` `MemoryMapLib.c`（8 GB 止于 `0x23FFFFFFF` + 68 MiB `Secure Top`），明确连机后扩展至 12 GB（`0x33FFFFFFF`）的修改点。

## [0.1.1] - 2026-12-29（路线聚焦：放弃 iPadOS，全面切换至纯 macOS 27.3 `feat/mali-panvk-m2v2`）

### Changed
- **目标系统锁定**：根据用户明确指示，彻底放弃 iPadOS 验证路线，专注裸机原生 **`macOS 27.3 (26C5035r)`** 完整桌面。
- **核心开发分支切换**：将 `forks/UniXNU-tb375fc` 工作分支切换至 `dev/macos-mali-panvk`（基于 `origin/feat/mali-panvk-m2v2 @ 200084e`），源码核实该分支（Boot 161/162）已在 8 GB TB375FC 上实机验证 **Mali-G615 PanVK v11 + AFBC 硬件加速（77–88 FPS）**、**原生 MT6897 ConnSys Wi-Fi 6（`soc7_0` + `MT6637` → `en0`）**、**128 GiB UFS LUN2 APFS 持久化**与 **`AppleSmartBattery`**。
- **12 GB RAM 专项核验**：记录 `patches/xnu-start-s-ram8g.patch` 的 `0x1C000000`（448 MiB）引导页表钳位限制，纳入连机实测后的重点适配项。

## [0.1.0] - 2026-12-29（第一阶段：准备、调研、工具链搭建与多目标编译复现）

### Added
- **项目工作区与协作规范**：初始化独立工作区与 `.gitignore`，编写 `README.md`、`AGENTS.md`、`PROJECT_STATUS.md`、`NEXT_TASKS.md` 与 `CHANGELOG.md`。
- **上游源码与参考仓克隆**：拉取 `UniXNU/UniXNU`（含 23 子模块）及 6 个 `TB375FC` 关联仓（`liimagination/UniXNU-tb375fc` 全 7 分支、`yuannengliang` BOE 版、`sdljwk` 完整 UEFI+CI、`liimagination/tb375fc-ipados27-progress`、`billyham07/UniXNU-tb375fc`、`billyham07/hakios-tb375fc`），全部创建只读上游隔离分支 `dev/lenovo-port-prep`。
- **项目隔离工具链**：搭建 `.venv` (Python 3.12.3)、`tools/zig` (Zig 0.14.0 / Clang 19.1.7)、`tools/cmake` (3.31.6)、`tools/dtc` (DTC 1.8.1) 与 `tools/rust` (rustc/cargo 1.101.0 + `aarch64-apple-ios`/`aarch64-apple-darwin` 目标)。
- **15 份核心技术文档**：完整交付 `docs/01_项目可行性分析.md` 至 `docs/15_Agent交接说明.md`。
- **9 个跨平台自动化脚本**：交付 `scripts/windows/{check_environment,device_info,remote_build}.ps1`、`scripts/linux/{check_environment,setup_environment,build}.sh`、`scripts/macos/{check_environment,setup_environment,build}.sh`。

### Verified
- 成功编译并计算 SHA-256 的 **13 项真实二进制产物**：`libfdt-aarch64.a`、`tb375fc-BootShim.bin`、4 份 `.dtb`、2 份 Apple `.adt`、2 份 ARM64 `libnative_metal_mali_ffi.a`（iPadOS/macOS）、3 份 ARM64 Darwin Mach-O 内核驱动目标码（`Mt6897Spi.macho.o`, `Nvt36532Protocol.macho.o`, `Tb375fcUfsTransport.macho.o`）。
- 全部通过 `NativeMali` Rust 44/44 单元测试、C++ `schema_layout_test`、`ArmDTPlatform`/`ArmCpu`/`stage0` 主机单测及 `UniXNU` `XnuPrelink`/`terminal` 单元测试。
- 实测捕获 Windows 主力机 BIOS Intel VT-x 关闭导致的 WSL2 `HCS_E_HYPERV_NOT_INSTALLED` 阻塞与 `unixnu build package` 下的 `WinError 1314` 符号链接限制。
