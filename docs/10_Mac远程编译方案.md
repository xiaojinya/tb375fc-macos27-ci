# 10. Apple Silicon Mac (M1) SSH 远程编译方案

> **当前状态**：本方案及配套脚本已预先生成完毕，**当前尚未连接真实 M1 MacBook Air，未在 macOS 上实测验证**。在未借用 M1 之前，可优先使用本机 WSL2（开启 VT-x 后）+ GitHub Actions `macos-26` 云端工作流推进。

---

## 一、协同架构设计（Windows 主控 + M1 算力节点）

Windows 主力机负责统一代码管理、文档维护、ADB/Fastboot/SP Flash Tool 刷机与串口调试；M1 MacBook Air 仅作为**无侵入、纯用户态的 SSH 远程编译节点**（不修改 M1 系统 SIP、不污染全局 Python 环境，所有工作目录严格隔离在 `~/Lenovo-AppleOS-Build`）。

```mermaid
flowchart LR
    WIN["Windows 主力机 (主控)<br/>m:/jinxuemeng-fndrive/codex/pad2macos"] -->|"1. SSH 推送脚本与洁净源码<br/>scripts/windows/remote_build.ps1"| MAC["M1 MacBook Air (编译节点)<br/>~/Lenovo-AppleOS-Build"]
    MAC -->|"2. Xcode 26 + Homebrew LLVM + Rust<br/>scripts/macos/build.sh"| OUT["产物: kernel.macho /<br/>NativeAdrenoMetal.bundle / data.dbr"]
    OUT -->|"3. SCP 拉回产物与 SHA256 日志"| WIN
    WIN -->|"4. WSL2/本地注入本机提取固件并打包<br/>pack_boe_linux.py"| IMG["64 MiB vendor_boot_a.img"]
    IMG -->|"5. Windows fastboot-noclear 刷写与串口调试"| PAD["联想平板 (TB375FC)"]
```

---

## 二、M1 侧一次性准备工作（借用接入时执行）

1. **开启 SSH 远程登录**：在 M1「系统设置 → 通用 → 共享 → 远程登录」开启 SSH，确认局域网 IP（例如 `192.168.100.50`）。
2. **配置免密公钥认证**（在 Windows PowerShell 执行，不上传密码）：
   ```powershell
   ssh-keygen -t ed25519 -f "$env:USERPROFILE\.ssh\m1_unixnu_ed25519"
   type "$env:USERPROFILE\.ssh\m1_unixnu_ed25519.pub" | ssh <mac_user>@<mac_ip> "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys"
   ```
3. **检查 M1 磁盘空间**：确保 `~` 或外接 SSD 至少有 **65–100 GiB** 可用空间，并安装 Xcode（建议 Xcode 26.x）与 Homebrew。

---

## 三、配套脚本说明与调用命令

| 脚本路径 | 运行端 | 职责 | 特性 |
| :--- | :---: | :--- | :--- |
| `scripts/windows/remote_build.ps1` | Windows | 一键通过 SSH/SCP 同步脚本、触发 M1 检查/配置/编译，并自动拉回产物与日志至 `artifacts/macos-remote/` 与 `logs/` | 支持 `-Action check\|setup\|kernel\|nativemali-bundle\|all`，全过程落盘日志 |
| `scripts/macos/check_environment.sh` | M1 macOS | 检查 macOS 版本、Xcode、iPhoneOS/MacOSX SDK、Homebrew LLVM/LLD/DTC/Rust/mtools 及磁盘空间 | 纯只读，输出 `logs/macos_env_report.md` |
| `scripts/macos/setup_environment.sh` | M1 macOS | 安装用户级 Homebrew 依赖、配置 Rust `aarch64-apple-darwin`/`aarch64-apple-ios` 目标并创建独立 `.venv-macos` | 可重复执行，不修改系统设置 |
| `scripts/macos/build.sh` | M1 macOS | 拉取/同步洁净源码，按 `--variant tianma-macos27\|tianma-ipados27\|boe-ipados27` 执行 XNU 内核或 NativeMali 编译并生成 `SHA256SUMS` | `set -euo pipefail` 严格错误检查 |

### 典型调用示例（未来接入 M1 时使用）
```powershell
# 1. 检查 M1 环境
.\scripts\windows\remote_build.ps1 -MacHost "<user>@<m1_ip>" -IdentityFile "$env:USERPROFILE\.ssh\m1_unixnu_ed25519" -Action check

# 2. 初始化用户态依赖
.\scripts\windows\remote_build.ps1 -MacHost "<user>@<m1_ip>" -IdentityFile "$env:USERPROFILE\.ssh\m1_unixnu_ed25519" -Action setup

# 3. 远程编译 NativeMali 静态库 / XNU 内核
.\scripts\windows\remote_build.ps1 -MacHost "<user>@<m1_ip>" -IdentityFile "$env:USERPROFILE\.ssh\m1_unixnu_ed25519" -Action nativemali-bundle -TargetVariant tianma-ipados27
```

---

## 四、无本地 Mac 时的云端替代方案（GitHub Actions `macos-26`）

在未借用 M1 之前，可直接参考本项目已克隆的 `forks/sdljwk-tb375fc-unixnu-ci/.github/workflows/`（已公开跑通 136 次构建）：
- `macos.yml`：在 GitHub 免费/托管 `macos-26` (Xcode 26.6) Runner 编译 XNU 内核；
- `gpu-addon.yml`：编译 `NativeAdrenoMetal.bundle`；
- `data-seed.yml`：生成 64 GiB APFS Data 卷种子；
- **安全与合规机制**：CI 输出全部通过操作者本地生成的 RSA 公钥（`ci/recipient.pem`）以 AES-256-GCM 加密，私钥绝不上传 GitHub，下载后仅在本地解密并回填专有固件。
