# AGENTS.md — AI Agent 长期协作与工程规范

> **适用对象**：所有参与 **Lenovo Pad Apple OS Porting Project** 持续开发的 AI Agent（Antigravity / Gemini、OpenAI Codex 等）及人类工程师。

---

## 一、项目目标与核心技术路线

- **最终目标（用户已明确锁定）**：在已实机核验的联想安卓平板（**Lenovo Xiaoxin Pad Pro 12.7 2025 / `TB375FC`**, `P98300DA2`, MediaTek Dimensity 8300 `MT6897`/`MT8792`, ARM Mali-G615, **12 GiB RAM** `ro.boot.ddr_size=12884901888`, **256 GB UFS** `112b0000.ufshci`, 2944×1840 144Hz, 国行 `ZUXOS_1.5.10.103_260525_PRC` Android 16, BL 当前已锁定）上脱离 Android 环境，**直接裸机原生启动并运行 `macOS 27.3 (26C5035r)` 完整桌面**。**严禁再以 iPadOS 作为移植目标或前置路线**。
- **非目标方案（严禁偏离）**：iPadOS、远程桌面、云电脑、Android 仿桌面/主题、纯 QEMU 整机模拟（允许在研发调试中将 QEMU/模拟器作为辅助手段）。
- **核心技术栈**：`MediaTek LK → BootShim → Mu-Silicium UEFI (tb375fcPkg/MT6897Pkg) → UniXNU.efi / XnuLz.efi → DarwinBoot.efi → Patched Apple XNU (xnu-12377, arm64e, EL1) → IOKit 裸机驱动 + 进程内 arm64e NativeAdrenoMetal.bundle (metal2vulkan 87a869f → Mesa PanVK v11 → Mali-G615 CSF v11 + AFBC) + 原生 MT6897 ConnSys Wi-Fi 6 (soc7_0 + MT6637 → en0)`。

---

## 二、每次启动会话前的强制读取清单

每个新 Agent 在执行任何代码修改、构建或调研前，**必须按顺序先读取以下三个文件**：
1. `AGENTS.md`（本文件）
2. `PROJECT_STATUS.md`（当前进度、最新产物、已核实阻塞项）
3. `NEXT_TASKS.md`（当前最高优先级待办与待用户确认项）

每次完成有意义的工作后，必须同步更新 `PROJECT_STATUS.md`、`NEXT_TASKS.md` 与 `CHANGELOG.md`。

---

## 三、项目目录结构与上游源码来源

工作区根目录：`m:\jinxuemeng-fndrive\codex\pad2macos`

```text
m:\jinxuemeng-fndrive\codex\pad2macos\
├── AGENTS.md / README.md / PROJECT_STATUS.md / NEXT_TASKS.md / CHANGELOG.md
├── docs/                # 15 份核心技术文档（01_ ~ 15_）及专题子目录
├── scripts/
│   ├── windows/         # check_environment.ps1, device_info.ps1, remote_build.ps1
│   ├── linux/           # check_environment.sh, setup_environment.sh, build.sh
│   └── macos/           # check_environment.sh, setup_environment.sh, build.sh
├── upstream/
│   └── UniXNU/          # https://github.com/UniXNU/UniXNU (main @ 8d507ace, 含23子模块)
├── forks/
│   ├── UniXNU-tb375fc/                        # liimagination (**主路线**: feat/mali-panvk-m2v2 @ 200084e8, 本地 dev/macos-mali-panvk)
│   ├── xiaoxin-pad-pro-12.7-2025-ipados27/    # yuannengliang BOE 面板版 (main @ 722aff58)
│   ├── sdljwk-tb375fc-unixnu-ci/              # 完整 uefi-tb375fc + 5套 CI (main @ 35d97dcb)
│   ├── liimagination-tb375fc-ipados27-progress/ # uefi-tb375fc 源码 + 11组 JSON 证据 (9ec6f2bf)
│   ├── billyham07-UniXNU-tb375fc/             # Format 2 早期基线 (cc4da0ea)
│   └── billyham07-hakios-tb375fc/             # iPadOS 16.5 stage0 与全外设参考 (d8e9ec93)
├── patches/             # 本项目自研补丁（严禁直接修改上游原始分支）
├── .venv/ & tools/      # 隔离 Python 3.12、Zig/Clang 19.1.7、CMake 3.31.6、DTC 1.8.1、Rust 1.101.0
├── firmware/            # original/ 与 extracted/（全部被 .gitignore 忽略）
├── build/ & artifacts/  # 中间构建树与带 SHA-256 清单的编译产物
├── logs/ & tests/ & backups/
```

- **当前开发分支约定**：主项目仓使用 `main`；所有 `upstream/` 与 `forks/` 仓库均已建立独立本地分支 **`dev/lenovo-port-prep`**，保留上游原始分支只读不动。
- **WSL2 编译路径约定**：开启 BIOS Intel VT-x 后，WSL2 `Ubuntu-24.04` 高频编译工作树位于原生 ext4 路径 **`$HOME/lenovo-appleos-work`**（避免在 `/mnt/m` 上进行高频小文件编译）。

---

## 四、当前设备与编译环境摘要

- **主力开发机**：Windows 11 Pro (Build 26300, x64)，ASUS ROG STRIX Z370-F GAMING (BIOS 3004)，Intel Core i5-8600K (6C/6T)，16 GiB RAM，C: 152+ GiB / M: 1,109+ GiB 可用。
- **关键主机阻塞**：BIOS `Virtualization Enabled In Firmware: No`（Intel VT-x 关闭），导致已安装的 WSL2 `Ubuntu-24.04` 暂不可启动（`HCS_E_HYPERV_NOT_INSTALLED`）。
- **已就绪项目隔离工具链**：`.venv` (Python 3.12.3 + `pyserial 3.5` + `pytest 9.2.0`)、`tools/zig` (Zig 0.14.0 / Clang 19.1.7)、`tools/cmake` (CMake 3.31.6)、`tools/dtc` (DTC 1.8.1)、`tools/rust` (rustc/cargo 1.101.0 + `aarch64-apple-ios`/`aarch64-apple-darwin` 目标)。
- **目标平板（已通过办公室 ADB 只读核验，详见 `联想小新Pad-Pro-12.7-ADB硬件报告.md`）**：**`TB375FC`**（`P98300DA2`, `mt6897`/`mt8792`, **12 GiB RAM**, **256 GB 存储档**, `ZUXOS_1.5.10.103_260525_PRC` Android 16, `slot=_a`, `flash.locked=1`）；实装面板（天马 vs BOE）及 12 GiB 精确物理内存表（`/proc/iomem` + `fdt`）因非 Root 权限受限，待后续核实。
- **M1 MacBook Air**：尚未接入；远程脚本已预置。

---

## 五、关键构建与检测命令

```powershell
# 主机环境体检
powershell -ExecutionPolicy Bypass -File scripts/windows/check_environment.ps1

# 联想平板只读硬件信息采集（不要求 Root，默认脱敏）
powershell -ExecutionPolicy Bypass -File scripts/windows/device_info.ps1

# 交叉编译 NativeMali Rust ARM64 静态库（项目隔离 Rust）
$env:RUSTUP_HOME = "$PWD\tools\rust\rustup"; $env:CARGO_HOME = "$PWD\tools\rust\cargo"
.\tools\rust\cargo\bin\cargo.exe build --manifest-path forks\UniXNU-tb375fc\drivers\ipados27-nativemali\Cargo.toml --target-dir build\rust-nativemali --release --package native-metal-mali-ffi --target aarch64-apple-ios
```

```bash
# WSL2 Ubuntu-24.04（开启 BIOS VT-x 后）
bash scripts/linux/check_environment.sh
bash scripts/linux/setup_environment.sh --with-xnu-toolchain
bash scripts/linux/build.sh dtb
bash scripts/linux/build.sh kernel
```

---

## 六、严格禁止的操作（红线清单）

未经用户明确书面授权，**绝对禁止**：
1. **Git 破坏性操作**：`git reset --hard`、`git clean -fd`、强制覆盖用户修改、删除已有项目/产物/日志、强制推送远程仓库、将项目公开发布。
2. **宿主机高危操作**：格式化磁盘、修改 Windows 启动配置、修改 BIOS、重启主力电脑、卸载原有开发环境、修改其他无关项目。
3. **平板高危操作**：解锁 Bootloader、刷写任何分区（尤其是 `preloader_a/b` 严禁触碰！）、清除用户数据、Root 平板、修改启动槽位。
4. **隐私与版权红线**：严禁将个人文件、账号凭证、私钥、设备真实序列号、Apple IPSW/DMG/内核二进制或联发科/联咏闭源固件提交进 Git 或上传外部服务。
5. **硬件寄存器红线（TB375FC）**：严禁写 `disp_pwm0 + 0x08` (`0x14008008`)；严禁将 SLEEP CPU OPP 降至 `1000/1200/1400 MHz` 以下；严禁在 128 GB UFS 上套用 256 GB 硬编码 LBA 写区间。

---

## 七、开发、日志与 Git 提交规范

- **文档与代码语言**：文档全部使用简体中文；代码、目录、脚本、函数与变量名使用英文。
- **证据分级**：所有结论必须标明来源（Commit SHA / 日志路径 / 源码行号），严格区分“已实机验证 / 有完整源码未验证 / 仅有部分实现 / 尚未支持”，禁止虚报编译或测试通过。
- **日志规范**：构建、测试与采集日志统一保存于 `logs/`，含敏感原始信息的 `logs/hardware_raw.log` 由 `.gitignore` 忽略不入库。
- **Git 提交规范**：遵循 Conventional Commits（`feat:` / `docs:` / `chore:` / `fix:` / `scripts:`），本地仓库作者已隔离配置为 `agy-agent <agy@cola.com>`；涉及 Gitea 远端操作须遵守全局规则（`ssh://gitea-agy/...`，仅在用户明确要求时推送）。
