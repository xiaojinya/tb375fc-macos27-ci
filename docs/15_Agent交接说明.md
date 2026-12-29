# 15. 多 AI Agent 长期协作交接说明

> 本项目将由 **Antigravity / Gemini**、**OpenAI Codex** 及其他工程 Agent 长期接力开发。本文件与根目录 `AGENTS.md`、`PROJECT_STATUS.md`、`NEXT_TASKS.md` 共同构成标准交接协议。

---

## 一、新 Agent 接手时的强制启动顺序（5 分钟上手）

1. **必读三件套**（每次新会话开始前优先读取，严禁跳过）：
   - `AGENTS.md`：项目红线、权限边界、目录约定与提交规范；
   - `PROJECT_STATUS.md`：当前最新进度、已验证编译产物与已知阻塞项；
   - `NEXT_TASKS.md`：按优先级排序的立即可执行任务与等待用户确认事项。
2. **快速自检环境**：
   - Windows 侧运行：`powershell -ExecutionPolicy Bypass -File scripts/windows/check_environment.ps1`
   - 若用户已连接联想平板，只读运行：`powershell -ExecutionPolicy Bypass -File scripts/windows/device_info.ps1`
   - 若用户已开启 BIOS Intel VT-x，在 WSL2 `Ubuntu-24.04` 中运行：`bash scripts/linux/check_environment.sh`
3. **核对独立工具链位置（勿重复安装到全局）**：
   - Python 3.12 虚拟环境：`.venv\Scripts\python.exe`
   - Clang 19.1.7 / LLD / `objcopy` / `ar`：`tools\zig\zig.exe`（`tools\bin\` 含封装脚本）
   - CMake 3.31.6：`tools\cmake\bin\cmake.exe`
   - Device Tree Compiler 1.8.1：`tools\dtc\bin\dtc.exe`
   - Rust 1.101.0 / Cargo：`tools\rust\cargo\bin\cargo.exe`（需设置 `RUSTUP_HOME=...\tools\rust\rustup`、`CARGO_HOME=...\tools\rust\cargo`）

---

## 二、上游代码与本地工作树管理规范

- **严禁直接修改上游原始分支**：
  - `upstream/UniXNU`（保留原始 `main`）、`forks/UniXNU-tb375fc`（保留原始 7 个分支）、`forks/xiaoxin-pad-pro-12.7-2025-ipados27`、`forks/sdljwk-tb375fc-unixnu-ci`、`forks/liimagination-tb375fc-ipados27-progress`、`forks/billyham07-*` 均已创建独立的本地开发分支 **`dev/lenovo-port-prep`**。
  - 所有自定义修改必须提交到 `dev/lenovo-port-prep` 或导出为统一补丁放入 `patches/`，不得破坏原始上游追踪分支。
- **WSL2 编译路径规范**：
  - 当 BIOS VT-x 开启后，高 I/O 编译任务（LLVM、XNU、EDK2、Mesa）**严禁**直接在 `/mnt/m/...` 上执行，必须通过 `scripts/linux/setup_environment.sh` 同步至 WSL2 原生 ext4 文件系统 `$HOME/lenovo-appleos-work`，编译完成后仅将产物与日志回拷至 `/mnt/m/jinxuemeng-fndrive/codex/pad2macos/artifacts/` 与 `logs/`。

---

## 三、交接前必须完成的收尾动作

每次完成阶段性工作并准备移交给下一位 Agent（或用户）前，必须完成：
1. 更新 `PROJECT_STATUS.md`（同步最新完成项、编译产物 SHA-256、阻塞项状态）；
2. 更新 `NEXT_TASKS.md`（勾选已完成项、补充新发现的前置任务）；
3. 追加 `CHANGELOG.md`（记录日期、变更摘要与对应 Commit）；
4. 检查 `git status`，确保未误将大型二进制镜像（`.ipsw`/`.dmg`/`.img`）、闭源固件（`mali_csffw.bin`/`novatek_ts_fw_*.bin`）、设备序列号、私钥或第三方源码仓提交进主项目仓库；
5. 在本地主仓库创建一个语义清晰的 Git Commit（仅本地提交，除非用户明确授权，严禁推送到任何公开远程仓库）。
