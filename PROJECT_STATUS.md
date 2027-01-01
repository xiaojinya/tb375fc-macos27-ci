# PROJECT_STATUS.md — 项目当前进度状态

## 2027-01-01 Wave 2 图形桌面双路 CI 全线通过与镜像打包完成（待实机刷机验证）

- **双路主 CI 全部一次跑通（`main @ 8dac72a4`，`macos-15` + Xcode 26.3）**：
  1. **`build-macos27-kernel`（[Run 53112176796](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53112176796)，耗时 16 分 10 秒，全 21 步 `success`）**：完整编译并静态链接 `NativeLegacyDisplay`（483 槽 + 3 个 `IOAVFamily` trampoline + `native_legacy_gpu_bind/delivered` stub）、`AGXAccelerator`（272 槽 PAC + `IOGraphicsFamily` 延迟注册）、`Tb375fcMaliDriver`、`Tb375fcDummyEth`（400 槽 PAC）、`Tb375fcPower`，通过 prelink 与 post-prelink `--sync-pac`。已下载加密产物 `artifacts/tb375fc-macos27-kernel-sealed-53112176796-1.zip`（`37,007,748 B`，SHA-256 `b39695dee41fbb4786b1e1cfbcda062e7eb149c8738fb3142259e702d0cfa829`）。
  2. **`build-panvk-metal-bundle`（[Run 53114067917](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53114067917)，耗时 13 分 45 秒，全 15 步 `success`）**：完整交叉编译 `arm64e` Mesa PanVK v11（`libvulkan_panfrost.dylib`, `19,896,896 B`）+ `metal2vulkan 87a869f` + `NativeAdrenoMetal`（`11,787,152 B`）+ 4K 签名 + `panvk-metal.trustcache.v2`（`72 B`）。已下载产物 `artifacts/tb375fc-macos27-panvk-metal-53114067917-1.zip`（`10,233,946 B`，SHA-256 `5e06dc11a471e8519fb221553baf5485f063ab6dc98b2f64ebbe32046528fd23`）。
- **WSL2 打包 Wave 2 `vendor_boot-macos27-12gb.img` 完成并通过全项回读验证**：
  - 修正 `scripts/linux/pack_vendor_boot_wave2.py` 第 5 步外层 `TB375FCESP` FAT16 + `unixnu.toml` + `PLATFORM` fragment 写入逻辑以严格对齐 Run #16 实机格式。
  - 已备份 Run #16 文本模式实机基线至 `artifacts/vendor_boot-macos27-12gb-run16-text.img`（SHA-256 `4b31a579c2b29d266f6802bbab3dfd16ef253d45dbd7393d06497ddb8a04e354`）。
  - 产出 Wave 2 镜像 **`artifacts/vendor_boot-macos27-12gb.img`**：`67,108,864 B`（精确 64 MiB，总 ramdisk `47.99 MiB`，外层 FAT16 `47 MiB`，内含 `kernel-wave2.lzma` `24.29 MiB` + `fatpart-wave2.lzma` `20.74 MiB` + 合并 `NGPUADD2` addon `9.47 MiB` / 7 文件 + 5-blob TrustCache `451,392 B` + `0x1E9600000` 7.65 GiB ADT），**SHA-256：`dde6d7cc8a6a7ebd9dcedd4f9e1281317c77618a318df96755237d075f4e4c07`**。
  - 已通过 `fsck.fat`、Wave 2 全内核符号核验（含 `__ZTV14AGXAccelerator`）、EDK2 `LzmaDec.c` 字节级校验及 `vendor_boot` FAT 回读验证；**待用户确认后刷入 `vendor_boot_a` 实机点亮 macOS 27.3 图形桌面**。

## 2027-01-01 Wave 2 全链路审计与本地一次性修复

- 基于 Codex 交接成果（`1c40e7b`，已验证 `arm64e` PanVK dylib `c517cde9...` 与 `NativeLegacyDisplay.o` 单对象编译），完成 Wave 2 全链路（内核显示/GPU 加速器 + 完整 `NativeAdrenoMetal.bundle` + `vendor_boot` 打包参数）深度静态审计并一次性落地全部修复（待用户确认后提交并触发主 CI）：
  1. **内核显示与加速器（`scripts/macos/build_tb375fc_macos27_desktop.py` + `patches/tb375fc-desktop-kern-exec.patch`）**：剔除 `IOMobileFramebufferLegacy` 虚表尾部全 0 填充（`484 → 483` 槽）；补齐 3 个 `IOAVFamily` trampoline（`_native_legacy_ioav_timing` / `_colors` / `_color`）与 `IOAVFamily` 预加载；按 `26C5035r` `kernelcache.decompressed` 反汇编修正 `kRequestDropReasons=0x470`、`kRequestSwapInfoA=0x440`、`kRequestSwapInfoB=0x448`、`kNotifyMask=0x78`、`kNotifyLastTime=0x80`；新增 `AGXAccelerator : public IOAccelerator`（`26C5035r` 272 槽 PAC 对齐 + `IOGraphicsFamily` 延迟注册，发布 `MetalPluginName=NativeAdrenoMetal`）。
  2. **完整 Metal 插件与 CI（`scripts/macos/build_tb375fc_panvk_metal.py` + `.github/workflows/build-macos27.yml`）**：补齐 15 个上游 `AdrenoMetal` 补丁 + PanVK v11 适配（解决 `0014` 在 `memory.rs`/`staging.rs` 的重叠）、4 个 `llvm-as` `.air` fixture、6 个 `NMB_*` 环境变量、`edition = "2024"`/`libc`/`sha2` 依赖、`arm64e-apple-darwin` + `-Z build-std=std,panic_unwind` 编译、`NativeAdrenoMetalPlugin.mm` 的 `Tb375fcMaliABI.h` 路径修正、4K 签名与 `arm64e` Mach-O 断言；主 CI 补齐 `zstd` 与 `rust-src` 组件。
  3. **Wave 2 打包脚本（`scripts/linux/pack_vendor_boot_wave2.py`）**：补齐 `gpu-addon=1`、`gpu-bundle-system=1`、`fb-half=2`、`offline-legacy-pm=1`、`offline-legacy-phase=4`、`offline-legacy-validate=1`、`offline-legacy-retire=1`、`offline-legacy-cpu-present=1` 启动参数及 `AGXAccelerator` 内核符号验收。
  4. **本地 7 项静态预检全部通过**（Python 语法、YAML 合法性、真实 `26C5035r` KC 483 槽与 15 个 trampoline 生成、`IOAccelerator` 272 槽与符号核验、上游 15 补丁/着色器 IR 存在性、打包启动参数完整性、`tb375fc-desktop-kern-exec.patch` hunk 行数校验）。

## 2027-01-01 Wave 2 CI 复核

- [Run 53106478074](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53106478074)（双远端 main `1c40e7b`）通过独立显示对象验证。26C5035r 内核集合哈希匹配，VMAPPLE bootstrap 虽退出 2，仍生成有效的 IOPlatformExpert 编译记录。完整 `NativeLegacyDisplay.o` 编译通过，537,864 B，Mach-O 为 arm64e KER00 OBJECT，SHA-256 为 `80b1bd6edf3c7c8da513629f2b028342387dd1e17c00c1b34d2363269a4fe1fa`。证据见 `logs/gh_run_53106478074_164450699819.log:6643`。TB375FC 内核最终链接待验证。

- 新增 macos-15 独立显示对象工作流。[首次运行](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53105945955) 的 26C5035r 内核集合哈希通过，T8122 编译配置在生成记录前触发 SPTM 配置检查，见 `logs/gh_run_53105945955_164449038447.log:4637`。工作流改用 Apple 公开的 VMAPPLE 配置准备独立编译记录。TB375FC 内核链接和实机显示仍待验证。

- 本地新增独立显示对象编译入口 `--legacy-display-object-only`。它复用 26C5035r ABI 生成及 XNU 编译记录，产出原始 arm64e Mach-O 对象。本地替身验证通过，见 `logs/wave2_legacy_display_object_preflight.log`。工作区和 WSL 项目缓存尚未定位到实际内核集合与 XNU 编译记录，整文件编译待验证。

- [Run 53104004941](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53104004941)（双远端 main `e822c1e`）独立 PanVK 与认证 FFI 均通过。已下载归档并匹配 GitHub 归档哈希，核验源码版本和 arm64e Mach-O 动态库。产物位于 `artifacts/panvk-arm64e-53104004941-1/`，dylib 大小 20,701,720 B，SHA-256 为 `c517cde9ee4a74eaeee7e88adf521010cc0ff88c22707379b53b5e36d80ae972`。

- 本地已为独立 PanVK 工作流添加已验证 dylib 的上传步骤，归档同时包含 SHA-256 和三项源码提交号。WSL 样例通过哈希复核、版本记录和修改后拒绝校验，见 `logs/wave2_panvk_artifact_preflight.log`。CI 上传待实跑。

- 最新结果：[Run 53102731983](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53102731983)（双远端 main `ecdb577`）两项均通过。三项本机工具与 arm64e PanVK 动态库（20,701,720 B）均链接成功，见 `logs/gh_run_53102731983_164439128218.log:2770`。最小 FFI 样例通过架构及认证分支检查，见 `logs/gh_run_53102731983_164439127857.log:132`。工作流未上传动态库，尚无实机运行结果。

- 本地已改用共享 LLVM 和 clang-cpp 构建 Mesa 本机工具。上轮日志 `logs/gh_run_53100671658_164432759078.log:592` 确认找到 clang-cpp，静态模式仍选择分拆库。新增的 C++ 预检在 WSL LLVM 18 编译和运行通过，见 `logs/wave2_shared_llvm_check.log`。Homebrew LLVM 23 实跑待验证。

- [Run 53100671658](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53100671658) 对应双远端 main 提交 `39704c3`。最小 Rust/C FFI 的 arm64e 链接和回调内 braaz 检查通过，见 `logs/gh_run_53100671658_164432758838.log:122`。PanVK 已通过 zstd 预检，两个本机工具链接完成，mesa_clc 仍缺少 libclangCodeGen.a 引用的四个 llvm::abi 符号，见 `logs/gh_run_53100671658_164432759078.log:1404`。尚未进入交叉构建。

- 本地已修订 Run 53099409473 的两处失败。为本机 LLVM 链接添加 Homebrew zstd 库目录，提前检查 zstd、z 和 xml2 链接。两处 lipo 均改为文件在前，认证指令检查限定在回调函数内。本地语法和样例检查见 `logs/wave2_graphics_preflight.log`，macOS 实跑待确认。

- 据用户交接，Run #16 已在本机 12 GiB `TB375FC` 裸机启动到 `macOS 27.3 (26C5035r)` 多用户文本控制台，仍待验证图形桌面。实机证据由用户指向 `backups/截图/`。本次复核范围为 Wave 2 CI。
- [GitHub Actions Run 53018072273](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53018072273) 对应 `8be2cb9`。内核任务 `164164114673` 在 `NativeLegacyDisplay.cpp` 报 6 个 `override` 错误。此前 bootstrap 链接按上游设计发生在构建驱动归档之前，后续最终链接尚未执行。完整日志见 `logs/gh_run_53018072273_164164114673.log:1304`，26C5035r 槽位证据见 `logs/legacy_vtable_slots_26C5035r.txt:19`。
- PanVK 任务 `164164114255` 在 15 分钟后取消，Runner 为空且无执行步骤，日志接口返回 404。API 未给出取消原因。上一轮 `mesa_clc` 失败见 `logs/gh_run_53016462275_164158759032.log:826`，本轮 Meson 参数尚无执行结果。
- Rust 桥有可从源码确认的构建缺口。`scripts/macos/build_tb375fc_panvk_metal.py:185` 仅复制桥入口，缺少同目录模块、AIR 编译期输入、依赖声明和 `arm64e` 目标配置。固定上游 `8d507ac` 的构建入口使用 Rust 1.98.0、`rust-src` 和 `build-std`，并校验 translator 补丁状态。Wave 2 无新镜像。

### 独立显示与 PanVK 本地修订

- 显示生成器将六个 26C5035r 方法放回原虚表槽位并校验内核集合符号地址。编译前另存一份与基类精确签名一致的显示驱动源码。Clang arm64e 样例编译确认六个覆盖和六个基类引用，见 `logs/wave2_local_abi_meson.log`。
- PanVK 按 Meson 目标元数据构建三个本机工具，经 native file 将绝对路径交给交叉构建。`--panvk-only` 可独立输出 dylib。WSL 样例验证了三个可执行目标的构建、交叉配置的确切路径解析及共享库目标的构建。固定 Mesa 源码的 29 个受补丁影响文件均通过补丁应用检查，见 `logs/wave2_local_abi_meson.log` 与 `logs/wave2_local_mesa_patch.log`。
- Rust/C FFI 只验证最小样例。Rust 对象走直接 C 调用，Clang 20 arm64e 对象的回调走 `braaz`。本机 LLD 链出的试验 dylib 标记为 `ARM64 ALL`，未通过最终架构验收。完整的 arm64e 链接与加载留待 macOS 工具链，见 `logs/wave2_local_authenticated_ffi.log`。

### 独立 GitHub Actions 实跑

- `96de430` 已快进推送至 Gitea 与 GitHub 的 `main`。[Run 53099409473](https://github.com/xiaojinya/tb375fc-macos27-ci/actions/runs/53099409473) 在 GitHub 托管 `macos-15` 完成，两项任务均失败。
- PanVK 的三项本机工具目标均已生成，Ninja 进入 672 项本机构建。链接 `mesa_clc` 时，Homebrew LLVM 23.1.7 的静态链接参数带入 `-lzstd`，Apple 链接器报找不到库。交叉构建尚未开始。见 `logs/gh_run_53099409473_164428766047.log:1390`。
- 最小 Rust/C FFI 在 Xcode 26.3 上成功编译并链接。`lipo -verify_arch` 将附在架构之后的文件名解析成架构参数，工作流在此退出。最终架构和 `braaz` 反汇编检查待验证。见 `logs/gh_run_53099409473_164428766257.log:114`。

- **最后更新**：2026-12-31（🎉 **历史性里程碑：`macOS 27.3 (26C5035r)` XNU 内核已在 12 GiB 联想小新 Pad Pro 12.7 (`TB375FC`) 裸机 0 Panic 跑通至 `bsd_init()` → `Waiting on boot-uuid-media`！**）
- **当前阶段**（2026-12-31）：M0–M6 与 XNU 实机首启全部通关！已实机验证 `091` 原厂 LK → Post-EndOfDxe UEFI（`uefi-boot-12gb-vboot-endofdxe.img`, `c911113d`）→ `Tb375fcRamDisk`（`0x66F00000`）→ `UniXNU` → `XnuLz.efi`（`-v serial=0 vc-text=1`）→ `DarwinBoot`（`SIZE_256MB`）→ `macOS 27.3` XNU（`vc_colors` Alpha 修补 `0x00RRGGBB→0xFFRRGGBB`, `vendor_boot-macos27-12gb.img` `5e862b4b`），0 Panic 完整输出 `AMFI`、`ACM`、`CoreAnalyticsHub`、`APFS v3288.60.7`、`ASP` 日志并进入 `rooting via boot-uuid` 等待 APFS 系统根卷。详见[四步排障手册](docs/17_TB375FC_UEFI启动回归与macOS内核加载排障.md)。下一阶段：**方案 B（全内置 256 GB UFS LUN2 安全尾部区间）** 准备 `macOS 27.3` APFS 系统根卷与 Mali-G615 PanVK 图形栈。
- **工作区路径**：`m:\jinxuemeng-fndrive\codex\pad2macos`

---

## 零、重大路线更正（2026-12-29 用户决策 + 源码复核）

- **用户决策**：**彻底放弃 iPadOS，唯一目标为原生 `macOS 27.3 (26C5035r)` 完整桌面**。
- **源码核实（`forks/UniXNU-tb375fc` `origin/feat/mali-panvk-m2v2 @ 200084e`，Boot 161/162 实机验证）**：
  1. **原生硬件 GPU 加速已闭环**：进程内 `arm64e` `NativeAdrenoMetal.bundle` + `metal2vulkan (87a869f)` + Mesa `PanVK v11` + 硬件 AFBC（6,453+ commits，223,456 render passes，0 MMU faults）+ GPU `1400 MHz` + LPDDR5X `8528 Mbps` + 8-bit `BGRA8` FB，桌面动画实测 **77–88 FPS**。
  2. **原生板载 Wi-Fi 6 已实机验证**：Clean-room 内核驱动 `drivers/wireless/Tb375fcConnSys.cpp`（`soc7_0` + `MT6637` → `en0`）+ `userspace/wireless/tb375fc-connsys-ctl.c`，已验证 5 GHz WPA2-PSK 联网、0 RX/TX 丢包、HTTPS 200 OK。
  3. **持久化存储、电池与触控均已就绪**：UFS 4.0 LUN2 APFS Data 持久化、`AppleSmartBattery` + MT6375 2500mA 充电 + `disp_pwm0` 背光 + NT36532 EINT9 触控 + Stage Manager。
  4. **12 GB RAM 单独核验项**：`feat/mali-panvk-m2v2` 实机基线为 8 GB RAM（`patches/xnu-start-s-ram8g.patch` 将 `bootstrap_pagetables` 钳位在 `0x1C000000` / 448 MiB）；用户平板预计为 **12 GB 版本**，连机后需单独核验物理内存布局、`HeadSize` 边界与 UEFI `MemoryMap.h`。

---

## 一、已完成工作总览

1. **本机环境体检与项目隔离工具链搭建（Task 01 & 07）**：
   - 完成 Windows 11 Pro (`Build 26300`)、ASUS ROG STRIX Z370-F GAMING (BIOS 3004)、i5-8600K、16 GB RAM、C:/M: 磁盘空间与 WSL2 诊断。
   - 在零污染全局环境的前提下，于 `.venv/` 与 `tools/` 安装并验证了 **Python 3.12.3**、**Zig 0.14.0 / Clang 19.1.7**、**CMake 3.31.6**、**DTC 1.8.1**、**Rust/Cargo 1.101.0（含 `aarch64-apple-ios` & `aarch64-apple-darwin` 目标）**。
2. **独立项目工作区与 Git 初始化（Task 02）**：
   - 建立标准目录树、`.gitignore`（隔离第三方仓、固件、镜像与构建产物）及本地主仓 `main` 分支。
3. **开源生态全景调研与 7 个核心仓库本地拉取（Task 03）**：
   - 核实 `unixnu.com` 与 GitHub 组织 `UniXNU`（55 公开仓），克隆 `upstream/UniXNU`（含 23 子模块）及 6 个 `TB375FC` 核心参考仓至 `forks/`，全部建立独立本地开发分支 `dev/lenovo-port-prep`。
   - 关键取证发现：`liimagination/UniXNU-tb375fc` 默认分支停在旧 `feat/display-120hz`，真实最新主线为 `feat/ipados27-nativemali-120hz` (`f9488f91`)；并补齐了 `yuannengliang` (BOE 面板) 与 `sdljwk` (完整 `uefi-tb375fc` + 5 套云端 CI)。
4. **技术架构、硬件兼容性矩阵、GPU 与恢复方案深度调研（Task 04, 05, 06, 09, 11）**：
   - 完成全部 **15 份技术文档（`docs/01_*.md` ~ `docs/15_*.md`）** 与 **9 个跨平台自动化脚本（`scripts/windows/`, `scripts/linux/`, `scripts/macos/`）**。
5. **真实多目标编译复现与单元测试（Task 08）**：
   - 成功编译 **13 项真实二进制产物**（`libfdt-aarch64.a`、`tb375fc-BootShim.bin`、4 份 `.dtb`、2 份 Apple `.adt`、iPadOS/macOS 两份 `libnative_metal_mali_ffi.a`、3 份 ARM64 Darwin Mach-O 内核驱动目标文件 `Mt6897Spi.macho.o`/`Nvt36532Protocol.macho.o`/`Tb375fcUfsTransport.macho.o`），全部记录 SHA-256 于 `docs/08_编译复现报告.md`。
   - 通过 **NativeMali Rust 工作区 44/44 单元测试**、**C++ `schema_layout_test`**、**`ArmDTPlatform`/`ArmCpu`/`stage0` 主机测试**及 **`UniXNU` `XnuPrelink`/`terminal` 测试**。
6. **硬件只读采集脚本验证（Task 10）**：
   - 完成 `scripts/windows/device_info.ps1` 编写与离线实测（默认脱敏、不要求 Root），输出 `logs/hardware_info.json` 与 `logs/hardware_info.md`（当前状态：`NO_DEVICE_CONNECTED`）。

---

## 二、当前已核实阻塞项

1. **🟢 已解除（主机 BIOS / WSL2）**：Intel VT-x 已开启，WSL2 `Ubuntu-24.04.5 LTS` 已完成 12 GiB 天马屏专属 `SILICIUM_UEFI-12gb.fd`（8.0 MiB，SHA-256 `7abc342c...`）与 `uefi-boot-12gb.img`（604 KiB，SHA-256 `670e62b5...`）全量编译。
2. **🟢 已解除（实机解锁、12 GiB 内存表、面板与闭源固件）**：
   - 已在办公室电脑通过 `SPFlashToolV6` 完成 8 个出厂唯一分区 ReadBack 只读备份（`proinfo`/`nvram`/`nvcfg`/`nvdata`/`persist`/`protect1`/`protect2`/`seccfg`）；
   - 已安全降级至 `ZUI 16.0.20.091`（未触碰 `preloader_a/b`），通过工程 `lk_a`（MD5 `2c01c2ecf1768555d75abf0e42cf7a78`）解锁 BL（`ro.boot.flash.locked=0`, `orange`）并刷回原厂 `lk.img`；
   - 通过 Magisk `init_boot_a` 提取完整 `iomem.txt`、`live-fdt.dtb`（612 KB，已反编译 `live-fdt.dts`）、`dmesg_full.txt` 与 12 个 `/vendor/firmware/` 闭源固件，实证锁定 **144Hz 天马屏（`nt36532_dsi_vdo_144hz_tianma_lcm_drv`）**、**Framebuffer `0xfc16f000`** 与 **12 GiB 完整内存范围 `0x40000000–0x33fffffff`**（含 `0x1bfffe000` `dramc-rk0` 与 `0x32c510000–0x33fffffff` 顶部保留区）。
3. **🟡 剩余待办（macOS 27.3 用户态 GPU 栈与 APFS 封装）**：137 MiB `macOS 27.3` 预链接内核已由 `macos-26` CI 编出并解密至 `artifacts/macos27-kernel/payload/`；`NativeAdrenoMetal.bundle`、`metal2vulkan`、`libvulkan_panfrost.dylib` 与 APFS 系统卷封装待通过 `macos-26` CI 或 M1 MacBook Air 完成。
