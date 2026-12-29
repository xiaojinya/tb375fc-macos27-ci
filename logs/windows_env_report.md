# Windows Host Environment Check Report

- **Generated (UTC)**: `2026-12-29T14:42:17Z`
- **OS**: Microsoft Windows 11 专业版 (10.0.26300, Build 26300, 64-bit)
- **Motherboard / BIOS**: ASUSTeK COMPUTER INC. ROG STRIX Z370-F GAMING / BIOS American Megatrends Inc. 3004
- **CPU**: Intel(R) Core(TM) i5-8600K CPU @ 3.60GHz (6C / 6T)
- **RAM**: 15.94 GiB Total (1.43 GiB Free)
- **BIOS Firmware Virtualization (VT-x)**: `False` | **Hypervisor Present**: `False`
- **WSL2 Operational**: `False`

## Disk Free Space
| Drive | Label | FS | Total (GiB) | Free (GiB) |
| :--- | :--- | :--- | ---: | ---: |
| C: | C | NTFS | 475.35 | 152.41 |
| M: | xuemeng | NTFS | 1862.99 | 1109.19 |

## Global CLI Tools
| Tool | Status | Version | Path |
| :--- | :--- | :--- | :--- |
| `git` | FOUND | git version 2.53.0.windows.2 | `C:\Program Files\Git\cmd\git.exe` |
| `git-lfs` | FOUND | git-lfs/3.7.1 (GitHub; windows amd64; go 1.25.1; git b84b3384) | `C:\Program Files\Git\cmd\git-lfs.exe` |
| `python` | FOUND | Python 3.9.7 | `M:\APP\Anaconda3\python.exe` |
| `py` | FOUND | Python 3.12.3 | `C:\Users\xiaoj\AppData\Local\Programs\Python\Launcher\py.exe` |
| `cmake` | MISSING | - | - |
| `ninja` | FOUND | 1.13.0.git.kitware.jobserver-pipe-1 | `C:\Users\xiaoj\AppData\Local\Programs\Python\Python39\Scripts\ninja.exe` |
| `clang` | MISSING | - | - |
| `clang++` | MISSING | - | - |
| `llc` | MISSING | - | - |
| `gcc` | MISSING | - | - |
| `rustc` | MISSING | - | - |
| `cargo` | MISSING | - | - |
| `make` | MISSING | - | - |
| `docker` | MISSING | - | - |
| `adb` | FOUND | Android Debug Bridge version 1.0.41 | `C:\Users\xiaoj\AppData\Local\Android\Sdk\platform-tools\adb.exe` |
| `fastboot` | FOUND | fastboot version 30.0.5-6877874 | `C:\Users\xiaoj\AppData\Local\Android\Sdk\platform-tools\fastboot.exe` |
| `ssh` | FOUND | OpenSSH_for_Windows_9.5p2, LibreSSL 3.8.2 | `C:\Windows\System32\OpenSSH\ssh.exe` |
| `winget` | FOUND | v1.30.320 | `C:\Users\xiaoj\AppData\Local\Microsoft\WindowsApps\winget.exe` |
| `scoop` | MISSING | - | - |
| `choco` | MISSING | - | - |
| `dtc` | MISSING | - | - |

## Project-Isolated Toolchains (`.venv` & `tools/`)
| Tool | Status | Version | Path |
| :--- | :--- | :--- | :--- |
| `venv-python` | READY | Python 3.12.3 | `M:\jinxuemeng-fndrive\codex\pad2macos\.venv\Scripts\python.exe` |
| `zig-cc` | READY | clang version 19.1.7 (https://github.com/ziglang/zig-bootstrap 1c3c59435891bc9caf8cd1d3783773369d191c5f) | `M:\jinxuemeng-fndrive\codex\pad2macos\tools\zig\zig.exe` |
| `zig` | READY | 0.14.0 | `M:\jinxuemeng-fndrive\codex\pad2macos\tools\zig\zig.exe` |
| `cmake-local` | READY | cmake version 3.31.6 | `M:\jinxuemeng-fndrive\codex\pad2macos\tools\cmake\bin\cmake.exe` |
| `dtc-local` | READY | Version: DTC 1.8.1 | `M:\jinxuemeng-fndrive\codex\pad2macos\tools\dtc\bin\dtc.exe` |
| `rustc-local` | READY | rustc 1.101.0 (4fe83d837 2026-12-22) | `M:\jinxuemeng-fndrive\codex\pad2macos\tools\rust\cargo\bin\rustc.exe` |
| `cargo-local` | READY | cargo 1.101.0 (6b5fa4792 2026-12-16) | `M:\jinxuemeng-fndrive\codex\pad2macos\tools\rust\cargo\bin\cargo.exe` |