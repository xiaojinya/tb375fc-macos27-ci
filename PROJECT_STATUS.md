# PROJECT_STATUS.md — 项目当前进度状态

- **最后更新**：2026-12-30（🎉 **GitHub Actions `macos-26` 免费云端全绿编出 137 MiB `macOS 27.3 (26C5035r)` `arm64e` 预链接 `kernel.macho` 并已本机私钥解密验签！** 同时 WSL2 已编出 `SILICIUM_UEFI.fd`，实机已核验为 `TB375FC / 12 GiB / 256 GB / ZUXOS 1.5.10.103`）
- **当前阶段**：**`SILICIUM_UEFI.fd`（8.0 MiB）与 `macOS 27.3` `arm64e` 预链接 `kernel.macho`（137 MiB）均已在手！** 下一阶段两路并进：① 在云端 `macos-26` 扩展编出 `feat/mali-panvk-m2v2` 完整 GPU（`NativeAdrenoMetal.bundle` + Mesa PanVK v11）+ 原生 Wi-Fi 6 驱动；② 备齐原厂救砖包、完成 `ReadBack` 备份并提取本机 12 GiB 真实 FDT 以定制 12 GiB UEFI。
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

1. **🟢 已解除（主机 BIOS / WSL2）**：Intel VT-x 已开启，WSL2 `Ubuntu-24.04.5 LTS`（6C / 7.7 GiB RAM / 939 GB ext4）已就绪并完成 `SILICIUM_UEFI.fd`（8.0 MiB）与 `uefi-boot.img`（604 KiB）全量编译。
2. **🔴 阻塞项 1（实机未连接，平板在车上）**：用户平板尚未通过 USB 连接授权 ADB，12 GB 物理 DRAM 分布（`MemoryMapLib.c` 与 `xnu-start-s-ram8g.patch` 适配）、面板（天马 vs BOE）及存储容量（128 GB vs 256 GB）均待实机只读核验。
3. **🟡 阻塞项 2（macOS 专属用户态组件）**：`NativeAdrenoMetal.bundle`（ObjC++ `arm64e`）、Mesa PanVK v11 `libvulkan_panfrost.dylib`（`xcrun --sdk macosx`）及 `hdiutil` APFS 镜像封装需要 macOS 环境（后续按需借用 M1 MacBook Air）；XNU 内核本身已确认可通过 `UniXNU/scripts/linux/setup-toolchain.py` 在 WSL2 交叉编译。
