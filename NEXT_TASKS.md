# NEXT_TASKS.md — 当前最高优先级待办清单

---

## 一、需要用户人工配合的前置操作（按优先级排序）

- [ ] **1. 连接联想平板执行只读硬件核验（零风险、不刷机、不 Root）**
  - 在平板打开「开发者选项 → USB 调试」，用数据线连接本机并允许 USB 调试授权，然后运行：
    ```powershell
    powershell -ExecutionPolicy Bypass -File scripts/windows/device_info.ps1
    ```
  - 核心确认：**设备型号**（`TB375FC` / `TB373FU` 或其他机型）、**面板型号**（天马 vs 京东方 BOE）、**存储容量**（128 GB vs 256 GB）与 **当前系统版本**（ZUI 16 vs ZUXOS 1.5）。
- [ ] **2. 重启主机进入 BIOS 开启 Intel VT-x（解锁本地 WSL2 Ubuntu 24.04）**
  - 进入 ASUS ROG STRIX Z370-F GAMING BIOS → `Advanced` → `CPU Configuration` → `Intel (VMX) Virtualization Technology` → **`Enabled`** → `F10` 保存重启。
  - 重启后验证 `wsl -d Ubuntu-24.04 -- uname -a` 正常输出即可通知 Agent 继续全量编译。
- [ ] **3. 决策是否启用 GitHub Actions `macos-26` 云端编译或借用 M1 MacBook Air**
  - 短期内（Phase 1–6）**暂不需要立即借用 M1**，可通过 WSL2 + GitHub Actions `macos-26` 跑通；进入 Phase 9（高频移植 `NativeMaliMetalV2` 到 macOS 27.3）时再按需借用 M1。

---

## 二、解锁上述前置条件后 Agent 可立即执行的任务

- [ ] **任务 A（WSL2 激活后立即执行）**：运行 `bash scripts/linux/setup_environment.sh --with-xnu-toolchain`，在 WSL2 原生 ext4 `$HOME/lenovo-appleos-work` 中编译 `SILICIUM_UEFI.fd`（`uefi-tb375fc`）、`UniXNU.efi`、`XnuLz.efi` 及 XNU `xnu-12377` 内核。
- [ ] **任务 B（平板核验后立即执行）**：根据 `logs/hardware_info.json` 锁定目标仓库组合（天马选 `liimagination`、BOE 选 `yuannengliang`、高通机型则切对应骁龙仓），并按本机 128 GB / 256 GB 实测 GPT 重新核定双系统 UFS 安全 LBA 边界。
- [ ] **任务 C（刷机前强制门禁）**：指导并协助用户准备对应型号/地区的官方 SP Flash Tool V6 救砖包（含签名 `DA_BR.bin` + `da.auth`），完成 Preloader VCOM 全分区只读备份（`backups/`）与 `/vendor/firmware/` 闭源固件提取。
- [ ] **任务 D（云端/M1 阶段）**：拉取与本机配置匹配的 Apple IPSW 必要组件，完成首次 `vendor_boot_a` 打包与 5 项离线完整性校验（`fsck.fat` + `verify_lzmadec` + `test-kernel-parser.py`）。
