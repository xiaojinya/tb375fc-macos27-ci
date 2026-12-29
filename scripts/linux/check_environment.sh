#!/usr/bin/env bash
# ==============================================================================
# scripts/linux/check_environment.sh
# Inspect WSL2 / Ubuntu Linux build environment for UniXNU & TB375FC porting.
# Safe, read-only, repeatable, logs to logs/linux_env_report.md.
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
LOG_DIR="${PROJECT_ROOT}/logs"
mkdir -p "${LOG_DIR}"

REPORT_MD="${LOG_DIR}/linux_env_report.md"
UNIXNU_TOOLCHAIN="${UNIXNU_TOOLCHAIN:-/opt/unixnu-linux}"
NATIVE_WORKTREE="${UNIXNU_WSL_WORKTREE:-$HOME/lenovo-appleos-work}"

echo "[*] Inspecting Linux / WSL2 Environment..."

OS_PRETTY="$(. /etc/os-release 2>/dev/null && echo "${PRETTY_NAME:-Linux}" || uname -s)"
KERNEL_REL="$(uname -r)"
ARCH_NAME="$(uname -m)"
CPU_CORES="$(nproc 2>/dev/null || echo 1)"
MEM_TOTAL="$(awk '/MemTotal/ {printf "%.2f GiB", $2/1024/1024}' /proc/meminfo 2>/dev/null || echo "unknown")"
ROOT_FREE="$(df -h / | awk 'NR==2 {print $4 " free of " $2 " (" $5 " used)"}')"

IS_WSL="no"
if grep -qiE "(microsoft|wsl)" /proc/version 2>/dev/null; then
    IS_WSL="yes"
fi

TOOLS=(
    git git-lfs python3 pip3 cmake ninja clang clang++ ld.lld llvm-config llvm-ar llvm-objcopy
    gcc g++ aarch64-linux-gnu-gcc rustc cargo make dtc fdtget fdtput mformat mcopy fsck.fat
    bison flex unifdef tcsh cpio rsync xz zstd curl wget jq
)

{
    echo "# Linux / WSL2 Build Environment Report"
    echo ""
    echo "- **Timestamp (UTC)**: \`$(date -u +"%Y-%m-%dT%H:%M:%SZ")\`"
    echo "- **Distribution**: ${OS_PRETTY}"
    echo "- **Kernel**: \`${KERNEL_REL}\` (\`${ARCH_NAME}\`, WSL2: \`${IS_WSL}\`)"
    echo "- **CPU / RAM**: ${CPU_CORES} cores / ${MEM_TOTAL}"
    echo "- **Native Linux Filesystem (\`/\`)**: ${ROOT_FREE}"
    echo "- **Recommended Native ext4 Worktree**: \`${NATIVE_WORKTREE}\`"
    echo "- **UniXNU Cross Toolchain Prefix**: \`${UNIXNU_TOOLCHAIN}\`"
    echo ""
    echo "## CLI Tools Matrix"
    echo ""
    echo "| Tool | Status | Path | Version |"
    echo "| :--- | :--- | :--- | :--- |"
} > "${REPORT_MD}"

MISSING_COUNT=0
for t in "${TOOLS[@]}"; do
    if command -v "$t" >/dev/null 2>&1; then
        p="$(command -v "$t")"
        v="$("$t" --version 2>&1 | head -n 1 | tr '|' '/' || true)"
        echo "| \`$t\` | FOUND | \`$p\` | ${v} |" >> "${REPORT_MD}"
    else
        echo "| \`$t\` | MISSING | - | - |" >> "${REPORT_MD}"
        MISSING_COUNT=$((MISSING_COUNT + 1))
    fi
done

{
    echo ""
    echo "## UniXNU XNU Linux Toolchain (\`${UNIXNU_TOOLCHAIN}\`)"
    echo ""
    for bin in \
        "${UNIXNU_TOOLCHAIN}/llvm/bin/clang" \
        "${UNIXNU_TOOLCHAIN}/CommandLineTools/usr/bin/ld" \
        "${UNIXNU_TOOLCHAIN}/CommandLineTools/usr/libexec/migcom" \
        "${UNIXNU_TOOLCHAIN}/XcodeDefault.xctoolchain/usr/bin/iig" \
        "${UNIXNU_TOOLCHAIN}/bin/lzfse"; do
        if [[ -x "${bin}" ]]; then
            echo "- [x] \`${bin}\` (READY)"
        else
            echo "- [ ] \`${bin}\` (NOT BUILT — run \`scripts/linux/setup_environment.sh --with-xnu-toolchain\`)"
        fi
    done
} >> "${REPORT_MD}"

echo "[+] Linux environment report written to: ${REPORT_MD}"
if [[ "${MISSING_COUNT}" -gt 0 ]]; then
    echo "[!] ${MISSING_COUNT} tool(s) missing. Run scripts/linux/setup_environment.sh to install packages."
fi
