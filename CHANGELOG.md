# CHANGELOG.md — 项目变更日志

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
