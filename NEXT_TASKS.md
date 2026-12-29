# NEXT_TASKS.md — 当前最高优先级待办清单

---

## 一、需要用户人工配合的前置操作（按优先级排序）

- [ ] **1. 连接联想平板执行只读硬件核验（零风险、不刷机、不 Root）**
  - 在平板打开「开发者选项 → USB 调试」，用数据线连接本机并允许 USB 调试授权，然后运行：
    ```powershell
    powershell -ExecutionPolicy Bypass -File scripts/windows/device_info.ps1
    ```
  - 核心确认：**设备型号**（`TB375FC` 或其他机型）、**内存容量**（核验是否为 **12 GB RAM** 及物理 DRAM 分布，评估 `patches/xnu-start-s-ram8g.patch` 448 MiB 钳位与 UEFI `MemoryMap.h`）、**面板型号**（天马 vs 京东方 BOE）、**存储容量**（128 GB vs 256 GB）与 **当前系统版本**。
- [ ] **2. 重启主机进入 BIOS 开启 Intel VT-x（解锁本地 WSL2 Ubuntu 24.04）**
  - 进入 ASUS ROG STRIX Z370-F GAMING BIOS → `Advanced` → `CPU Configuration` → `Intel (VMX) Virtualization Technology` → **`Enabled`** → `F10` 保存重启。
  - 重启后验证 `wsl -d Ubuntu-24.04 -- uname -a` 正常输出即可通知 Agent 继续全量编译。
- [ ] **3. 决策是否启用 GitHub Actions `macos-26` 云端编译或借用 M1 MacBook Air**
  - 先在 Windows + WSL2 上复现 UEFI、XNU 与 `feat/mali-panvk-m2v2`（macOS 27.3）可本地编译的组件；进入 `NativeAdrenoMetal.bundle`（ObjC++）、`libvulkan_panfrost.dylib`（arm64e Darwin）、`metal2vulkan` 与 APFS/IPSW 打包阶段时再按需借用 M1 MacBook Air。

---

## 二、解锁上述前置条件后 Agent 可立即执行的任务（纯 macOS 27.3 路线）

- [ ] **任务 A（WSL2 激活后立即执行）**：运行 `bash scripts/linux/setup_environment.sh --with-xnu-toolchain`，基于 `forks/UniXNU-tb375fc` 的 `dev/macos-mali-panvk`（`feat/mali-panvk-m2v2 @ 200084e`），在 WSL2 原生 ext4 `$HOME/lenovo-appleos-work` 中复现 `uefi-tb375fc`、`UniXNU.efi`、`XnuLz.efi` 及 macOS 27.3 XNU 内核（含 `Tb375fcMaliDriver` + `Tb375fcConnSys` Wi-Fi 6 驱动）。
- [ ] **任务 B（平板核验后立即执行）**：根据 `logs/hardware_info.json` 核定 **12 GB RAM 物理内存布局**（审查 `xnu-start-s-ram8g.patch` 的 `0x1C000000` 448 MiB 引导页表钳位与 `darwinboot-memory-excluded`）、面板固件（天马 vs BOE）及 128 GB / 256 GB 安全 UFS LBA 边界。
- [ ] **任务 C（刷机前强制门禁）**：指导并协助用户准备对应型号/地区的官方 SP Flash Tool V6 救砖包（含签名 `DA_BR.bin` + `da.auth`），完成 Preloader VCOM 全分区只读备份（`backups/`）与 `/vendor/firmware/` 闭源固件提取（含 `mali_csffw.bin`、`WIFI_RAM_CODE_soc7_0_1_1.bin`、`soc7_0_ram_wmmcu_1_1_hdr.bin`、`novatek_ts_fw_*.bin`）。
- [ ] **任务 D（M1 介入阶段）**：在 M1 MacBook Air 上编译 `NativeAdrenoMetal.bundle`、`metal2vulkan (87a869f)`、`libvulkan_panfrost.dylib`（Mesa PanVK v11）并封装 macOS 27.3 (`26C5035r`) 系统镜像。
