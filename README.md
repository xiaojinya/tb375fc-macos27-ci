# Lenovo Pad Apple OS Porting Project

> 联想安卓平板（候选参考机型：**Lenovo Xiaoxin Pad Pro 12.7 2025 / `TB375FC`**，MediaTek Dimensity 8300 `MT6897` / ARM Mali-G615）原生运行 **macOS 27.3 / iPadOS 27.0.1**（基于 Apple XNU + UniXNU + NativeMali）移植工程工作区。

---

## 项目定位

- **目标**：脱离 Android 运行环境，通过 UEFI + `DarwinBoot` 直接在 ARM64 硬件上原生启动 Apple XNU 内核与原生系统用户空间（优先推进 **macOS 27.3**，以成熟度更高的 **iPadOS 27.0.1 `NativeMali`** 作为前期硬件验证路线）。
- **合规声明**：本仓库仅保存 clean-room 工程文档、自动化脚本、配置与补丁；**不包含**任何 Apple 专有系统镜像（IPSW/DMG）、厂商闭源固件、设备备份或私钥。

---

## 快速导航

### 核心状态与协作文档（新 Agent 必读）
- [AGENTS.md](AGENTS.md) — 多 Agent 协作规范、安全红线与构建约定
- [PROJECT_STATUS.md](PROJECT_STATUS.md) — 当前项目进度、已编译产物与阻塞项
- [NEXT_TASKS.md](NEXT_TASKS.md) — 下一阶段可执行任务与人工配合清单
- [CHANGELOG.md](CHANGELOG.md) — 项目里程碑与变更记录

### 技术文档目录（`docs/`）
- [01_项目可行性分析.md](docs/01_项目可行性分析.md)
- [02_开源项目调研.md](docs/02_开源项目调研.md)
- [03_上游分支差异分析.md](docs/03_上游分支差异分析.md)
- [04_系统启动架构.md](docs/04_系统启动架构.md)
- [05_硬件兼容性矩阵.md](docs/05_硬件兼容性矩阵.md)
- [06_GPU硬件加速分析.md](docs/06_GPU硬件加速分析.md)
- [07_本机开发环境报告.md](docs/07_本机开发环境报告.md)
- [08_编译复现报告.md](docs/08_编译复现报告.md)
- [09_M1依赖分析.md](docs/09_M1依赖分析.md)
- [10_Mac远程编译方案.md](docs/10_Mac远程编译方案.md)
- [11_原厂恢复方案.md](docs/11_原厂恢复方案.md)
- [12_项目研发路线图.md](docs/12_项目研发路线图.md)
- [13_已知问题和技术风险.md](docs/13_已知问题和技术风险.md)
- [14_参考资料与来源.md](docs/14_参考资料与来源.md)
- [15_Agent交接说明.md](docs/15_Agent交接说明.md)

### 自动化脚本（`scripts/`）
- Windows：`scripts/windows/check_environment.ps1`、`scripts/windows/device_info.ps1`、`scripts/windows/remote_build.ps1`
- Linux / WSL2：`scripts/linux/check_environment.sh`、`scripts/linux/setup_environment.sh`、`scripts/linux/build.sh`
- macOS (M1 远程节点)：`scripts/macos/check_environment.sh`、`scripts/macos/setup_environment.sh`、`scripts/macos/build.sh`
